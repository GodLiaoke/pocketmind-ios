import Foundation
import llama

public struct LlamaChatMessage: Sendable {
    public let role: String
    public let content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

public struct LlamaGenerationOptions: Sendable {
    public var maxTokens: Int
    public var temperature: Float
    public var topP: Float
    public var topK: Int32

    public init(maxTokens: Int = 1024, temperature: Float = 0.7, topP: Float = 0.9, topK: Int32 = 40) {
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.topP = topP
        self.topK = topK
    }
}

public enum LlamaEngineError: LocalizedError {
    case modelLoadFailed
    case contextCreateFailed
    case promptTooLong(tokens: Int, limit: Int)
    case decodeFailed
    case visionLoadFailed
    case imageLoadFailed
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .modelLoadFailed:
            return "模型加载失败。文件可能不完整，或不是 llama.cpp 支持的 GGUF。"
        case .contextCreateFailed:
            return "模型上下文创建失败，可能是内存不足。"
        case .promptTooLong(let tokens, let limit):
            return "上下文太长（\(tokens) tokens，上限约 \(limit)）。请清空对话后重试。"
        case .decodeFailed:
            return "推理失败，可能是内存不足或模型文件损坏。"
        case .visionLoadFailed:
            return "多模态投影模型加载失败，请确认模型与 mmproj 文件匹配且下载完整。"
        case .imageLoadFailed:
            return "图片读取失败，请换一张 JPG/PNG 图片重试。"
        case .cancelled:
            return "已停止生成。"
        }
    }
}

/// Owns llama.cpp pointers and frees them exactly once.
private final class LlamaHandle {
    let model: OpaquePointer
    let context: OpaquePointer
    let vocab: OpaquePointer
    var mtmd: OpaquePointer?

    init(model: OpaquePointer, context: OpaquePointer) {
        self.model = model
        self.context = context
        self.vocab = llama_model_get_vocab(model)
    }

    deinit {
        if let mtmd { mtmd_free(mtmd) }
        llama_free(context)
        llama_model_free(model)
    }
}

/// A small, serial llama.cpp wrapper for on-device chat.
///
/// Generation runs on a dedicated queue so the UI stays responsive and
/// `cancel()` can interrupt the token loop from another thread.
public final class LlamaEngine: @unchecked Sendable {
    public let modelURL: URL
    public let mmprojURL: URL?
    public let contextLength: Int32

    private let queue = DispatchQueue(label: "com.jing.pocketmind.llama", qos: .userInitiated)
    private let stateLock = NSLock()
    private var handle: LlamaHandle?
    private var chatTemplate: String?
    private var cancelRequested = false
    private var loadedFlag = false
    public var isLoaded: Bool { stateLock.lock(); defer { stateLock.unlock() }; return loadedFlag }

    public init(modelURL: URL, mmprojURL: URL? = nil, contextLength: Int32 = 4096) {
        self.modelURL = modelURL
        self.mmprojURL = mmprojURL
        self.contextLength = contextLength
    }

    public func load() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.loadSynchronously()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func unload() {
        queue.async {
            self.handle = nil
            self.chatTemplate = nil
            self.stateLock.lock(); self.loadedFlag = false; self.stateLock.unlock()
        }
    }

    public func cancel() {
        stateLock.lock()
        cancelRequested = true
        stateLock.unlock()
    }

    /// Streams decoded text chunks. The callback is invoked on the engine queue;
    /// hop to the main actor in the callback before touching UI state.
    public func generate(
        messages: [LlamaChatMessage],
        imagePaths: [String] = [],
        options: LlamaGenerationOptions = LlamaGenerationOptions(),
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        resetCancel()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let text = try self.generateSynchronously(
                        messages: messages,
                        imagePaths: imagePaths,
                        options: options,
                        onChunk: onChunk
                    )
                    continuation.resume(returning: text)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Internals (engine queue only)

    private func loadSynchronously() throws {
        if handle != nil { return }

        llama_backend_init()

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = 99 // Offload all layers to Metal.
        // 当前 llama.cpp 版本默认使用 mmap 加载模型。

        guard let model = llama_model_load_from_file(modelURL.path, modelParams) else {
            throw LlamaEngineError.modelLoadFailed
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(contextLength)
        contextParams.n_batch = UInt32(min(Int(contextLength), 2048))
        contextParams.n_ubatch = 1024
        let threads = Int32(max(2, ProcessInfo.processInfo.activeProcessorCount - 2))
        contextParams.n_threads = threads
        contextParams.n_threads_batch = Int32(ProcessInfo.processInfo.activeProcessorCount)
        // 邪修性能包：KV Cache 量化到 Q8_0（内存减半，上下文翻倍）+
        // Flash Attention + KQV/算子全卸载 Metal + 关闭性能统计开销。
        contextParams.type_k = GGML_TYPE_Q8_0
        contextParams.type_v = GGML_TYPE_Q8_0
        contextParams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED
        contextParams.offload_kqv = true
        contextParams.op_offload = true
        contextParams.no_perf = true

        guard let context = llama_init_from_model(model, contextParams) else {
            llama_model_free(model)
            throw LlamaEngineError.contextCreateFailed
        }

        let newHandle = LlamaHandle(model: model, context: context)
        if let mmprojURL {
            var mtmdParams = mtmd_context_params_default()
            mtmdParams.use_gpu = true
            mtmdParams.print_timings = false
            mtmdParams.n_threads = threads
            mtmdParams.warmup = false
            mtmdParams.image_max_tokens = 1024
            guard let mtmd = mtmd_init_from_file(mmprojURL.path, model, mtmdParams) else {
                throw LlamaEngineError.visionLoadFailed
            }
            newHandle.mtmd = mtmd
        }
        handle = newHandle
        chatTemplate = llama_model_chat_template(model, nil).map { String(cString: $0) }
        stateLock.lock(); loadedFlag = true; stateLock.unlock()
        // 预热 Metal 管线：常驻加载后首句不用再等 shader 编译。
        var bos = llama_vocab_bos(newHandle.vocab)
        if bos >= 0 {
            _ = withUnsafeMutablePointer(to: &bos) { pointer in
                llama_decode(context, llama_batch_get_one(pointer, 1))
            }
            llama_memory_clear(llama_get_memory(context), true)
        }
    }

    private func generateSynchronously(
        messages: [LlamaChatMessage],
        imagePaths: [String],
        options: LlamaGenerationOptions,
        onChunk: @escaping @Sendable (String) -> Void
    ) throws -> String {
        try loadSynchronously()
        guard let handle else { throw LlamaEngineError.modelLoadFailed }

        let context = handle.context
        let vocab = handle.vocab

        llama_memory_clear(llama_get_memory(context), true)

        var promptMessages = messages
        if !imagePaths.isEmpty {
            guard handle.mtmd != nil else { throw LlamaEngineError.visionLoadFailed }
            let marker = String(cString: mtmd_default_marker())
            if let index = promptMessages.lastIndex(where: { $0.role == "user" }) {
                let original = promptMessages[index]
                promptMessages[index] = LlamaChatMessage(
                    role: original.role,
                    content: marker + "\n" + original.content
                )
            }
        }
        // 关键修复：回复上限不能把上下文扣成 0。先保证提示词能进上下文，
        // 再用剩余空间动态决定实际生成长度；历史太长时自动丢弃最旧消息。
        let hardPromptLimit = max(256, Int(contextLength) - 128)
        var prompt = makePrompt(messages: promptMessages)
        var promptTokenCount = 0
        if imagePaths.isEmpty {
            var tokens = tokenize(prompt, vocab: vocab)
            while tokens.count > hardPromptLimit, promptMessages.count > 2 {
                let removeIndex = promptMessages.first?.role == "system" ? 1 : 0
                promptMessages.remove(at: removeIndex)
                prompt = makePrompt(messages: promptMessages)
                tokens = tokenize(prompt, vocab: vocab)
            }
            promptTokenCount = tokens.count
            guard tokens.count <= hardPromptLimit else {
                throw LlamaEngineError.promptTooLong(tokens: tokens.count, limit: hardPromptLimit)
            }
            guard !tokens.isEmpty else { throw LlamaEngineError.decodeFailed }
            // 硬盘 KV 前缀缓存：命中上次落盘的 KV 状态时，只解码新增部分，
            // 多轮对话的提示词处理从 O(全历史) 降到 O(新消息)。
            let reused = restoreDiskKVCache(context: context, promptTokens: tokens)
            let remaining = Array(tokens.dropFirst(reused))
            if !remaining.isEmpty {
                let promptOK = remaining.withUnsafeBufferPointer { buffer in
                    llama_decode(context, llama_batch_get_one(UnsafeMutablePointer(mutating: buffer.baseAddress), Int32(buffer.count))) == 0
                }
                guard promptOK else { throw LlamaEngineError.decodeFailed }
            }
            promptTokensForCache = tokens
        } else {
            promptTokenCount = try evaluateMultimodalPrompt(prompt, imagePaths: imagePaths, handle: handle, limit: hardPromptLimit)
        }

        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            throw LlamaEngineError.decodeFailed
        }
        defer { llama_sampler_free(sampler) }

        if options.temperature <= 0.01 {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(options.topK))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(options.topP, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(options.temperature))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 1...UInt32.max)))
        }

        var allBytes: [UInt8] = []
        var emittedByteCount = 0
        var decodedGeneratedTokens: [llama_token] = []

        func emitCompleteUTF8Prefix(flush: Bool = false) {
            guard emittedByteCount < allBytes.count else { return }
            let pending = Array(allBytes[emittedByteCount...])
            if flush {
                let text = String(decoding: pending, as: UTF8.self)
                emittedByteCount = allBytes.count
                if !text.isEmpty { onChunk(text) }
                return
            }
            // Hold back a possibly incomplete multi-byte UTF-8 sequence.
            for trim in 0...min(3, pending.count) {
                let candidate = Array(pending.dropLast(trim))
                if candidate.isEmpty { return }
                if let text = String(bytes: candidate, encoding: .utf8) {
                    emittedByteCount += candidate.count
                    if !text.isEmpty { onChunk(text) }
                    return
                }
            }
        }

        let effectiveMaxTokens = max(1, min(options.maxTokens, Int(contextLength) - promptTokenCount - 8))
        for _ in 0..<effectiveMaxTokens {
            if isCancelRequested() {
                emitCompleteUTF8Prefix(flush: true)
                throw LlamaEngineError.cancelled
            }

            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) {
                break
            }

            allBytes += piece(for: token, vocab: vocab)
            emitCompleteUTF8Prefix()

            let status = withUnsafeMutablePointer(to: &token) { pointer in
                llama_decode(context, llama_batch_get_one(pointer, 1))
            }
            if status != 0 {
                break
            }
            decodedGeneratedTokens.append(token)
        }

        emitCompleteUTF8Prefix(flush: true)
        if imagePaths.isEmpty, !promptTokensForCache.isEmpty {
            saveDiskKVCache(context: context, tokens: promptTokensForCache + decodedGeneratedTokens)
        }
        return String(decoding: allBytes, as: UTF8.self)
            .replacingOccurrences(of: "<|im_end|>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var promptTokensForCache: [llama_token] = []

    private var diskKVCacheURLs: (state: URL, tokens: URL) {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KVCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let key = "\(modelURL.deletingPathExtension().lastPathComponent)-\(contextLength)"
        return (dir.appendingPathComponent(key + ".bin"), dir.appendingPathComponent(key + ".json"))
    }

    /// 返回已复用的前缀 token 数；失败返回 0 并清空 KV 走全量解码。
    private func restoreDiskKVCache(context: OpaquePointer, promptTokens: [llama_token]) -> Int {
        let urls = diskKVCacheURLs
        guard let data = try? Data(contentsOf: urls.tokens),
              let saved = try? JSONDecoder().decode([Int32].self, from: data),
              saved.count >= 128 else { return 0 }
        var prefix = 0
        while prefix < min(saved.count, promptTokens.count), saved[prefix] == promptTokens[prefix] {
            prefix += 1
        }
        guard prefix >= 128, prefix < promptTokens.count else { return 0 }
        var loaded = [llama_token](repeating: 0, count: saved.count)
        var loadedCount = 0
        let ok = loaded.withUnsafeMutableBufferPointer { buffer in
            llama_state_seq_load_file(context, urls.state.path, 0, buffer.baseAddress, buffer.count, &loadedCount)
        }
        guard ok != 0, loadedCount == saved.count else {
            llama_memory_clear(llama_get_memory(context), true)
            return 0
        }
        // 截断到共同前缀，丢弃上次回复之后的部分。
        _ = llama_memory_seq_rm(llama_get_memory(context), 0, llama_pos(prefix), -1)
        return prefix
    }

    private func saveDiskKVCache(context: OpaquePointer, tokens: [llama_token]) {
        guard tokens.count >= 128 else { return }
        let urls = diskKVCacheURLs
        let ok = tokens.withUnsafeBufferPointer { buffer in
            llama_state_seq_save_file(context, urls.state.path, 0, buffer.baseAddress, buffer.count)
        }
        if ok != 0, let data = try? JSONEncoder().encode(tokens) {
            try? data.write(to: urls.tokens, options: .atomic)
        }
    }

    private func evaluateMultimodalPrompt(
        _ prompt: String,
        imagePaths: [String],
        handle: LlamaHandle,
        limit: Int
    ) throws -> Int {
        guard let mtmd = handle.mtmd else { throw LlamaEngineError.visionLoadFailed }
        var bitmaps: [OpaquePointer] = []
        defer { bitmaps.forEach { mtmd_bitmap_free($0) } }
        for path in imagePaths {
            let wrapper = mtmd_helper_bitmap_init_from_file(
                mtmd,
                path,
                false,
                mtmd_helper_init_opt_default()
            )
            guard let bitmap = wrapper.bitmap else { throw LlamaEngineError.imageLoadFailed }
            bitmaps.append(bitmap)
        }
        guard let chunks = mtmd_input_chunks_init() else { throw LlamaEngineError.decodeFailed }
        defer { mtmd_input_chunks_free(chunks) }

        let result: Int32 = prompt.withCString { promptPointer in
            var text = mtmd_input_text(
                text: promptPointer,
                text_len: prompt.utf8.count,
                add_special: false,
                parse_special: true
            )
            let bitmapPointers: [OpaquePointer?] = bitmaps.map { Optional($0) }
            return bitmapPointers.withUnsafeBufferPointer { buffer in
                mtmd_tokenize(
                    mtmd,
                    chunks,
                    &text,
                    buffer.baseAddress,
                    bitmaps.count
                )
            }
        }
        guard result == 0 else { throw LlamaEngineError.imageLoadFailed }
        let tokenCount = Int(mtmd_helper_get_n_tokens(chunks))
        guard tokenCount <= limit else {
            throw LlamaEngineError.promptTooLong(tokens: tokenCount, limit: max(limit, 0))
        }
        var newPast: llama_pos = 0
        let evalResult = mtmd_helper_eval_chunks(
            mtmd,
            handle.context,
            chunks,
            0,
            0,
            512,
            true,
            &newPast
        )
        guard evalResult == 0 else { throw LlamaEngineError.decodeFailed }
        return tokenCount
    }

    private func makePrompt(messages: [LlamaChatMessage]) -> String {
        let roles = messages.map { strdup($0.role)! }
        let contents = messages.map { strdup($0.content)! }
        defer { (roles + contents).forEach { free($0) } }

        var chat = zip(roles, contents).map { llama_chat_message(role: $0, content: $1) }
        var buffer = [CChar](repeating: 0, count: 16_384)
        var count = llama_chat_apply_template(
            chatTemplate,
            &chat,
            chat.count,
            true,
            &buffer,
            Int32(buffer.count)
        )

        if count > buffer.count {
            buffer = [CChar](repeating: 0, count: Int(count) + 1)
            count = llama_chat_apply_template(
                chatTemplate,
                &chat,
                chat.count,
                true,
                &buffer,
                Int32(buffer.count)
            )
        }

        if count > 0 {
            return String(
                decoding: buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) },
                as: UTF8.self
            )
        }

        // ChatML fallback (Qwen and many other instruct models).
        return messages
            .map { "<|im_start|>\($0.role)\n\($0.content)<|im_end|>\n" }
            .joined() + "<|im_start|>assistant\n"
    }

    private func tokenize(_ text: String, vocab: OpaquePointer) -> [llama_token] {
        let length = Int32(text.utf8.count)
        let needed = -llama_tokenize(vocab, text, length, nil, 0, false, true)
        guard needed > 0 else { return [] }

        var tokens = [llama_token](repeating: 0, count: Int(needed))
        let count = llama_tokenize(vocab, text, length, &tokens, needed, false, true)
        return count > 0 ? Array(tokens.prefix(Int(count))) : []
    }

    private func piece(for token: llama_token, vocab: OpaquePointer) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if count < 0 {
            buffer = [CChar](repeating: 0, count: Int(-count))
            count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        guard count > 0 else { return [] }
        return buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }
    }

    private func resetCancel() {
        stateLock.lock()
        cancelRequested = false
        stateLock.unlock()
    }

    private func isCancelRequested() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cancelRequested
    }
}
