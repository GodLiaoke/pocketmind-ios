import Foundation

struct ModelFile: Identifiable, Hashable {
    let fileName: String
    let downloadURLs: [URL]
    let sourceNames: [String]
    let sizeBytes: Int64
    var id: String { fileName }
    var downloadURL: URL { downloadURLs[0] }
    var primarySourceName: String { sourceNames.first ?? "国内镜像" }
}

struct ModelOption: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case latest = "最新"
        case recommended = "推荐"
        case vision = "多模态"
        case text = "文本"
        case reasoning = "推理"
        case code = "代码"
    }

    let id: String
    let name: String
    let detail: String
    let category: Category
    let files: [ModelFile]
    let vision: Bool
    let memoryNote: String
    let tags: [String]

    var totalSizeBytes: Int64 { files.reduce(0) { $0 + $1.sizeBytes } }
    var approximateSize: String { ByteCountFormatter.string(fromByteCount: totalSizeBytes, countStyle: .file) }
    var modelFile: ModelFile { files[0] }
    var mmprojFile: ModelFile? { files.count > 1 ? files[1] : nil }
    var sourceName: String { modelFile.primarySourceName }

    /// 魔搭 ModelScope（阿里云，中国大陆源）优先，HF Mirror 兜底。
    private static func ms(_ repo: String, _ file: String, _ size: Int64, localName: String? = nil) -> ModelFile {
        ModelFile(
            fileName: localName ?? file,
            downloadURLs: [
                URL(string: "https://modelscope.cn/models/\(repo)/resolve/master/\(file)")!,
                URL(string: "https://hf-mirror.com/\(repo)/resolve/main/\(file)")!
            ],
            sourceNames: ["魔搭 ModelScope", "HF Mirror"],
            sizeBytes: size
        )
    }

    /// HF Mirror（中国大陆镜像）优先，Hugging Face 官方兜底。
    private static func mirror(_ repo: String, _ file: String, _ size: Int64, localName: String? = nil) -> ModelFile {
        ModelFile(
            fileName: localName ?? file,
            downloadURLs: [
                URL(string: "https://hf-mirror.com/\(repo)/resolve/main/\(file)")!,
                URL(string: "https://huggingface.co/\(repo)/resolve/main/\(file)")!
            ],
            sourceNames: ["HF Mirror", "Hugging Face"],
            sizeBytes: size
        )
    }

        static let all: [ModelOption] = [
        // MARK: 最新模型（2026 年新发布）
        ModelOption(id: "minicpm5-2b-q4", name: "MiniCPM5 2B", detail: "2026.09 面壁新一代 · 中文/代码/工具调用强，端侧首选", category: .latest,
            files: [ms("openbmb/MiniCPM5-2B-GGUF", "MiniCPM5-2B-Q4_K_M.gguf", 1_561_318_368)],
            vision: false, memoryNote: "8GB 流畅", tags: ["最新", "推荐", "中文", "国内源"]),
        ModelOption(id: "minicpm-v47-1b-q4", name: "MiniCPM-V 4.7 1B", detail: "2026.10 最新多模态 · 图片/OCR/视频理解，体积小", category: .latest,
            files: [ms("openbmb/MiniCPM-V-4.7-1B-gguf", "MiniCPM-V-4_7-1B-Q4_K_M.gguf", 672_003_680),
                    ms("openbmb/MiniCPM-V-4.7-1B-gguf", "mmproj-model-f16.gguf", 1_110_117_984, localName: "mmproj-MiniCPM-V-4_7-1B-f16.gguf")],
            vision: true, memoryNote: "8GB 流畅", tags: ["最新", "推荐", "图片分析", "OCR", "国内源"]),
        ModelOption(id: "qwen35-4b-q4", name: "Qwen3.5 4B", detail: "2026 通义新一代多模态 · 中文/代码/图片全能，质量优先", category: .latest,
            files: [mirror("ggml-org/Qwen3.5-4B-GGUF", "Qwen3.5-4B-Q4_K_M.gguf", 3_032_091_584),
                    mirror("ggml-org/Qwen3.5-4B-GGUF", "mmproj-Qwen3.5-4B-Q8_0.gguf", 366_894_560)],
            vision: true, memoryNote: "8GB 可运行", tags: ["最新", "推荐", "图片分析", "中文", "国内镜像"]),
        ModelOption(id: "qwen35-2b-q4", name: "Qwen3.5 2B", detail: "2026 通义新一代多模态 · 速度与质量均衡", category: .latest,
            files: [mirror("unsloth/Qwen3.5-2B-GGUF", "Qwen3.5-2B-Q4_K_M.gguf", 1_280_835_840),
                    mirror("unsloth/Qwen3.5-2B-GGUF", "mmproj-F16.gguf", 668_227_264, localName: "mmproj-Qwen3.5-2B-F16.gguf")],
            vision: true, memoryNote: "8GB 流畅", tags: ["最新", "图片分析", "中文", "国内镜像"]),
        ModelOption(id: "qwen35-0.8b-q8", name: "Qwen3.5 0.8B", detail: "2026 超轻量多模态 · 下载快、耗电低还能看图", category: .latest,
            files: [mirror("ggml-org/Qwen3.5-0.8B-GGUF", "Qwen3.5-0.8B-Q8_0.gguf", 833_590_240),
                    mirror("ggml-org/Qwen3.5-0.8B-GGUF", "mmproj-Qwen3.5-0.8B-Q8_0.gguf", 115_923_616)],
            vision: true, memoryNote: "极速", tags: ["最新", "轻量", "图片分析", "国内镜像"]),
        ModelOption(id: "gemma4-e2b-q4", name: "Gemma 4 E2B", detail: "2026 Google 端侧新模型 · 多模态、多语言，手机优化", category: .latest,
            files: [mirror("ggml-org/gemma-4-E2B-it-GGUF", "gemma-4-E2B-it-Q4_0.gguf", 2_841_481_184),
                    mirror("ggml-org/gemma-4-E2B-it-GGUF", "mmproj-gemma-4-E2B-it-Q8_0.gguf", 557_368_096)],
            vision: true, memoryNote: "8GB 可运行", tags: ["最新", "图片分析", "多语言", "国内镜像"]),
        ModelOption(id: "gemma4-e4b-q4", name: "Gemma 4 E4B", detail: "2026 Google 端侧大杯 · 多模态质量更高，内存压力大", category: .latest,
            files: [mirror("ggml-org/gemma-4-E4B-it-GGUF", "gemma-4-E4B-it-Q4_0.gguf", 4_590_807_392),
                    mirror("ggml-org/gemma-4-E4B-it-GGUF", "mmproj-gemma-4-E4B-it-Q8_0.gguf", 559_874_848)],
            vision: true, memoryNote: "8GB 压力大", tags: ["最新", "图片分析", "实验", "国内镜像"]),
        ModelOption(id: "lfm3-1.7b-q4", name: "LFM3 1.7B", detail: "2026.10 Liquid AI · 极速端侧架构，低延迟低发热", category: .latest,
            files: [ms("LiquidAI/LFM3-1.7B-GGUF", "LFM3-1.7B-Q4_K_M.gguf", 1_099_627_808)],
            vision: false, memoryNote: "非常流畅", tags: ["最新", "快速", "国内源"]),
        ModelOption(id: "minicpm5-1b-q4", name: "MiniCPM5 1B", detail: "2026 面壁轻量版 · 小体积中文对话与摘要", category: .latest,
            files: [ms("openbmb/MiniCPM5-1B-GGUF", "MiniCPM5-1B-Q4_K_M.gguf", 688_065_920)],
            vision: false, memoryNote: "极速", tags: ["最新", "轻量", "中文", "国内源"]),
        ModelOption(id: "k2-horizon-3.7b-q4", name: "K2-Horizon 3.7B", detail: "2026.09 新架构 · 长上下文推理与代码", category: .latest,
            files: [mirror("IFM/K2-Horizon-3.7B-GGUF", "K2-Horizon-4B-Q4_K_M.gguf", 3_156_598_144)],
            vision: false, memoryNote: "8GB 可运行", tags: ["最新", "推理", "国内镜像"]),
        ModelOption(id: "ministral3-3b-q4", name: "Ministral 3 3B", detail: "Mistral 2512 多模态 · 图片理解与多语言", category: .latest,
            files: [mirror("mistralai/Ministral-3-3B-Instruct-2512-GGUF", "Ministral-3-3B-Instruct-2512-Q4_K_M.gguf", 2_147_023_008),
                    mirror("mistralai/Ministral-3-3B-Instruct-2512-GGUF", "Ministral-3-3B-Instruct-2512-BF16-mmproj.gguf", 841_501_856, localName: "mmproj-Ministral-3-3B-BF16.gguf")],
            vision: true, memoryNote: "8GB 可运行", tags: ["最新", "图片分析", "多语言", "国内镜像"]),
        // MARK: 开发 / 深度思考（魔改与蒸馏）
        ModelOption(id: "deepseek-v4-qwen35-4b-heretic", name: "DeepSeek V4 魔改 4B", detail: "2026.12 社区魔改版 · DeepSeek V4 蒸馏进 Qwen3.5-4B，去审查 Heretic 版，代码/推理强", category: .code,
            files: [mirror("mradermacher/DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic-GGUF", "DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic.Q4_K_M.gguf", 2_783_449_152)],
            vision: false, memoryNote: "8GB 可运行", tags: ["最新", "代码", "深度思考", "魔改", "国内镜像"]),
        ModelOption(id: "qwen3-4b-thinking-2507", name: "Qwen3 4B Thinking", detail: "通义深度思考版 · 先想后答，数学/代码/逻辑推理", category: .reasoning,
            files: [mirror("unsloth/Qwen3-4B-Thinking-2507-GGUF", "Qwen3-4B-Thinking-2507-Q4_K_M.gguf", 2_497_281_152)],
            vision: false, memoryNote: "8GB 可运行", tags: ["深度思考", "推理", "代码", "国内镜像"]),
        ModelOption(id: "deepseek-r1-distill-qwen-7b", name: "DeepSeek R1 蒸馏 7B", detail: "R1 深度思考蒸馏到 Qwen · 推理与代码，内存压力较大", category: .reasoning,
            files: [mirror("bartowski/DeepSeek-R1-Distill-Qwen-7B-GGUF", "DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf", 4_683_073_504)],
            vision: false, memoryNote: "8GB 压力大", tags: ["深度思考", "推理", "代码", "实验", "国内镜像"]),
        ModelOption(id: "deepseek-r1-distill-qwen-1.5b-q8", name: "DeepSeek R1 蒸馏 1.5B", detail: "轻量深度思考 · 速度快，适合日常推理练习", category: .reasoning,
            files: [mirror("bartowski/DeepSeek-R1-Distill-Qwen-1.5B-GGUF", "DeepSeek-R1-Distill-Qwen-1.5B-Q8_0.gguf", 1_894_532_192)],
            vision: false, memoryNote: "8GB 流畅", tags: ["深度思考", "推理", "轻量", "国内镜像"]),
        ModelOption(id: "qwen25-coder-1.5b", name: "Qwen2.5 Coder 1.5B", detail: "轻量代码模型 · 补全/改错/解释代码，极速", category: .code,
            files: [ms("Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF", "qwen2.5-coder-1.5b-instruct-q4_k_m.gguf", 1_117_320_736)],
            vision: false, memoryNote: "非常流畅", tags: ["代码", "轻量", "国内源"]),
        ModelOption(id: "qwen25-coder-7b-q3", name: "Qwen2.5 Coder 7B Q3", detail: "代码质量优先的低内存量化 · 复杂工程任务，速度较慢", category: .code,
            files: [ms("Qwen/Qwen2.5-Coder-7B-Instruct-GGUF", "qwen2.5-coder-7b-instruct-q3_k_m.gguf", 3_808_391_072)],
            vision: false, memoryNote: "8GB 压力大", tags: ["代码", "实验", "国内源"]),
        ModelOption(id: "yi-coder-1.5b", name: "Yi-Coder 1.5B", detail: "零一万物代码模型 · 长上下文，中文代码注释友好", category: .code,
            files: [mirror("bartowski/Yi-Coder-1.5B-Chat-GGUF", "Yi-Coder-1.5B-Chat-Q4_K_M.gguf", 963_674_304)],
            vision: false, memoryNote: "非常流畅", tags: ["代码", "中文", "国内镜像"]),
        ModelOption(id: "codegemma-2b", name: "CodeGemma 2B", detail: "Google 代码模型 · 补全与代码问答", category: .code,
            files: [mirror("bartowski/codegemma-2b-GGUF", "codegemma-2b-Q4_K_M.gguf", 1_630_262_400)],
            vision: false, memoryNote: "8GB 流畅", tags: ["代码", "轻量", "国内镜像"]),
        ModelOption(id: "starcoder2-3b", name: "StarCoder2 3B", detail: "BigCode 开源代码模型 · 多语言代码生成", category: .code,
            files: [mirror("second-state/StarCoder2-3B-GGUF", "starcoder2-3b-Q4_K_M.gguf", 1_848_976_448)],
            vision: false, memoryNote: "8GB 流畅", tags: ["代码", "国内镜像"]),
        ModelOption(id: "deepseek-coder-6.7b-q3", name: "DeepSeek Coder 6.7B Q3", detail: "DeepSeek 经典代码模型低内存版 · 工程代码生成", category: .code,
            files: [mirror("TheBloke/deepseek-coder-6.7B-instruct-GGUF", "deepseek-coder-6.7b-instruct.Q3_K_M.gguf", 3_299_877_088)],
            vision: false, memoryNote: "8GB 压力大", tags: ["代码", "实验", "国内镜像"]),
        // MARK: 扩充模型库（2.6.1）
        ModelOption(id: "smollm3-3b-q4", name: "SmolLM3 3B", detail: "HuggingFace 小钢炮 · 英文/推理/工具调用强", category: .reasoning,
            files: [mirror("bartowski/HuggingFaceTB_SmolLM3-3B-GGUF", "HuggingFaceTB_SmolLM3-3B-Q4_K_M.gguf", 1_915_305_792)],
            vision: false, memoryNote: "8GB 流畅", tags: ["推理", "深度思考", "国内镜像"]),
        ModelOption(id: "smollm2-1.7b-q4", name: "SmolLM2 1.7B", detail: "轻量快速 · 日常问答与摘要", category: .text,
            files: [mirror("bartowski/SmolLM2-1.7B-Instruct-GGUF", "SmolLM2-1.7B-Instruct-Q4_K_M.gguf", 1_055_609_824)],
            vision: false, memoryNote: "8GB 流畅", tags: ["轻量", "国内镜像"]),
        ModelOption(id: "llama32-1b-q4", name: "Llama 3.2 1B", detail: "Meta 超轻量 · 极速响应", category: .text,
            files: [mirror("bartowski/Llama-3.2-1B-Instruct-GGUF", "Llama-3.2-1B-Instruct-Q4_K_M.gguf", 807_694_464)],
            vision: false, memoryNote: "8GB 流畅", tags: ["轻量", "极速", "国内镜像"]),
        ModelOption(id: "gemma3-1b-q4", name: "Gemma 3 1B", detail: "Google 轻量多语言 · 128K 上下文", category: .text,
            files: [mirror("ggml-org/gemma-3-1b-it-GGUF", "gemma-3-1b-it-Q4_K_M.gguf", 806_058_240)],
            vision: false, memoryNote: "8GB 流畅", tags: ["轻量", "长上下文", "国内镜像"]),
        ModelOption(id: "qwen3-0.6b-q4", name: "Qwen3 0.6B Q4", detail: "最小体积版 · 老设备/极速模式", category: .text,
            files: [mirror("unsloth/Qwen3-0.6B-GGUF", "Qwen3-0.6B-Q4_K_M.gguf", 396_705_472)],
            vision: false, memoryNote: "8GB 流畅", tags: ["轻量", "极速", "国内源"]),
        ModelOption(id: "qwen3-1.7b-q4", name: "Qwen3 1.7B Q4", detail: "Q4 体积更小 · 速度优先", category: .text,
            files: [mirror("unsloth/Qwen3-1.7B-GGUF", "Qwen3-1.7B-Q4_K_M.gguf", 1_107_409_472)],
            vision: false, memoryNote: "8GB 流畅", tags: ["中文", "推荐", "国内源"]),
        ModelOption(id: "qwen3-4b-q3", name: "Qwen3 4B Q3", detail: "低内存版 4B · 给上下文留更多空间", category: .text,
            files: [mirror("unsloth/Qwen3-4B-GGUF", "Qwen3-4B-Q3_K_M.gguf", 2_075_618_592)],
            vision: false, memoryNote: "8GB 流畅", tags: ["中文", "长上下文", "国内源"]),
        ModelOption(id: "minicpm4-0.5b-q4", name: "MiniCPM4 0.5B", detail: "面壁超轻量 · 端侧极速", category: .text,
            files: [mirror("mradermacher/MiniCPM4-0.5B-GGUF", "MiniCPM4-0.5B.Q4_K_M.gguf", 278_689_216)],
            vision: false, memoryNote: "8GB 流畅", tags: ["轻量", "极速", "国内源"]),
        ModelOption(id: "deepseek-r1-distill-llama-8b-q3", name: "DeepSeek R1 蒸馏 Llama 8B Q3", detail: "R1 推理蒸馏大杯 · 深度思考强", category: .reasoning,
            files: [mirror("bartowski/DeepSeek-R1-Distill-Llama-8B-GGUF", "DeepSeek-R1-Distill-Llama-8B-Q3_K_M.gguf", 4_018_920_288)],
            vision: false, memoryNote: "8GB 压力大", tags: ["深度思考", "实验", "国内镜像"]),
        ModelOption(id: "yi-1.5-6b-q3", name: "Yi-1.5 6B Q3", detail: "零一万物中英双语 · 长文本", category: .text,
            files: [mirror("bartowski/Yi-1.5-6B-Chat-GGUF", "Yi-1.5-6B-Chat-Q3_K_M.gguf", 2_992_836_704)],
            vision: false, memoryNote: "8GB 可运行", tags: ["中文", "国内镜像"]),
        ModelOption(id: "internlm3-8b-q3", name: "InternLM3 8B Q3", detail: "书生浦语 · 中文推理与工具", category: .reasoning,
            files: [mirror("bartowski/internlm3-8b-instruct-GGUF", "internlm3-8b-instruct-Q3_K_M.gguf", 4_390_280_768)],
            vision: false, memoryNote: "8GB 压力大", tags: ["中文", "深度思考", "国内镜像"]),
        ModelOption(id: "qwen25-coder-0.5b", name: "Qwen2.5 Coder 0.5B", detail: "最小代码模型 · 补全/小函数极速", category: .code,
            files: [ms("Qwen/Qwen2.5-Coder-0.5B-Instruct-GGUF", "qwen2.5-coder-0.5b-instruct-q4_k_m.gguf", 491_400_032)],
            vision: false, memoryNote: "8GB 流畅", tags: ["代码", "极速", "国内源"]),
        ModelOption(id: "phi4-mini-q3", name: "Phi-4 Mini Q3", detail: "微软推理小模型低内存版", category: .reasoning,
            files: [mirror("unsloth/Phi-4-mini-instruct-GGUF", "Phi-4-mini-instruct-Q3_K_M.gguf", 2_117_532_640)],
            vision: false, memoryNote: "8GB 流畅", tags: ["推理", "国内镜像"]),
        ModelOption(id: "qwen25-7b-q2", name: "Qwen2.5 7B Q2", detail: "7B 极限压缩 · 大模型塞进口袋", category: .text,
            files: [ms("Qwen/Qwen2.5-7B-Instruct-GGUF", "qwen2.5-7b-instruct-q2_k.gguf", 3_015_940_000)],
            vision: false, memoryNote: "8GB 可运行", tags: ["中文", "实验", "国内源"]),
        // MARK: 多模态
        ModelOption(id: "qwen3-vl-2b-q4", name: "Qwen3-VL 2B", detail: "多模态新首选 · 图片/截图/文档理解，体积小速度快", category: .vision,
            files: [ms("Qwen/Qwen3-VL-2B-Instruct-GGUF", "Qwen3VL-2B-Instruct-Q4_K_M.gguf", 1_107_409_952),
                    ms("Qwen/Qwen3-VL-2B-Instruct-GGUF", "mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf", 445_053_216)],
            vision: true, memoryNote: "8GB 流畅", tags: ["图片分析", "中文", "推荐", "国内源"]),
        ModelOption(id: "qwen3-vl-4b-q4", name: "Qwen3-VL 4B", detail: "多模态质量优先 · 更强的图片与中文理解", category: .vision,
            files: [ms("Qwen/Qwen3-VL-4B-Instruct-GGUF", "Qwen3VL-4B-Instruct-Q4_K_M.gguf", 2_497_281_664),
                    ms("Qwen/Qwen3-VL-4B-Instruct-GGUF", "mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf", 453_974_304)],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "中文", "国内源"]),
        ModelOption(id: "qwen25-vl-3b-q4", name: "Qwen2.5-VL 3B", detail: "成熟多模态 · 分析图片、截图、文档照片", category: .vision,
            files: [mirror("ggml-org/Qwen2.5-VL-3B-Instruct-GGUF", "Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf", 1_929_901_056),
                    mirror("ggml-org/Qwen2.5-VL-3B-Instruct-GGUF", "mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf", 844_757_728)],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "中文", "国内镜像"]),
        ModelOption(id: "minicpm-v4-q4", name: "MiniCPM-V 4", detail: "面壁多模态 · OCR 与图片问答强，中文友好", category: .vision,
            files: [ms("openbmb/MiniCPM-V-4-gguf", "ggml-model-Q4_K_M.gguf", 2_189_861_216, localName: "MiniCPM-V-4-Q4_K_M.gguf"),
                    ms("openbmb/MiniCPM-V-4-gguf", "mmproj-model-f16.gguf", 958_777_792, localName: "mmproj-MiniCPM-V-4-f16.gguf")],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "OCR", "国内源"]),
        ModelOption(id: "gemma3-4b-vision-q4", name: "Gemma 3 4B Vision", detail: "多模态 · 图片理解与多语言对话", category: .vision,
            files: [mirror("ggml-org/gemma-3-4b-it-GGUF", "gemma-3-4b-it-Q4_K_M.gguf", 2_489_757_856),
                    mirror("ggml-org/gemma-3-4b-it-GGUF", "mmproj-model-f16.gguf", 851_251_104, localName: "mmproj-gemma-3-4b-it-f16.gguf")],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "多语言", "国内镜像"]),
        ModelOption(id: "minicpm-v45-q4", name: "MiniCPM-V 4.5", detail: "大体积多模态 · 质量高但内存压力大，实验性", category: .vision,
            files: [ms("openbmb/MiniCPM-V-4_5-gguf", "MiniCPM-V-4_5-Q4_K_M.gguf", 5_026_714_304),
                    ms("openbmb/MiniCPM-V-4_5-gguf", "mmproj-model-f16.gguf", 1_095_113_184, localName: "mmproj-MiniCPM-V-4_5-f16.gguf")],
            vision: true, memoryNote: "8GB 压力大", tags: ["图片分析", "实验", "国内源"]),
        // MARK: 文本 / 推荐
        ModelOption(id: "qwen3-4b-q4", name: "Qwen3 4B", detail: "文本质量优先 · 中文、代码与日常问答", category: .recommended,
            files: [ms("Qwen/Qwen3-4B-GGUF", "Qwen3-4B-Q4_K_M.gguf", 2_497_280_256)],
            vision: false, memoryNote: "8GB 推荐", tags: ["中文", "代码", "推荐", "国内源"]),
        ModelOption(id: "qwen25-3b-q4", name: "Qwen2.5 3B Instruct", detail: "成熟稳定 · 中文对话与指令遵循均衡", category: .recommended,
            files: [ms("Qwen/Qwen2.5-3B-Instruct-GGUF", "qwen2.5-3b-instruct-q4_k_m.gguf", 2_104_932_768)],
            vision: false, memoryNote: "8GB 流畅", tags: ["中文", "稳定", "国内源"]),
        ModelOption(id: "minicpm3-4b-q4", name: "MiniCPM3 4B", detail: "面壁小钢炮 · 中文与长文本表现好", category: .text,
            files: [ms("openbmb/MiniCPM3-4B-GGUF", "minicpm3-4b-q4_k_m.gguf", 2_469_791_584)],
            vision: false, memoryNote: "8GB 可运行", tags: ["中文", "国内源"]),
        ModelOption(id: "qwen3-1.7b-q8", name: "Qwen3 1.7B", detail: "速度优先 · 发热更低，适合快速聊天", category: .text,
            files: [ms("Qwen/Qwen3-1.7B-GGUF", "Qwen3-1.7B-Q8_0.gguf", 1_834_426_016)],
            vision: false, memoryNote: "非常流畅", tags: ["快速", "中文", "国内源"]),
        ModelOption(id: "qwen25-1.5b-q4", name: "Qwen2.5 1.5B Instruct", detail: "轻量快速 · 日常问答与摘要", category: .text,
            files: [ms("Qwen/Qwen2.5-1.5B-Instruct-GGUF", "qwen2.5-1.5b-instruct-q4_k_m.gguf", 1_117_320_736)],
            vision: false, memoryNote: "非常流畅", tags: ["快速", "中文", "国内源"]),
        ModelOption(id: "qwen3-0.6b-q8", name: "Qwen3 0.6B", detail: "超轻量 · 下载快、耗电低，适合简单问答", category: .text,
            files: [ms("Qwen/Qwen3-0.6B-GGUF", "Qwen3-0.6B-Q8_0.gguf", 639_446_688)],
            vision: false, memoryNote: "极速", tags: ["轻量", "省电", "国内源"]),
        ModelOption(id: "qwen25-0.5b-q4", name: "Qwen2.5 0.5B Instruct", detail: "最小体积 · 适合测试与极简任务", category: .text,
            files: [ms("Qwen/Qwen2.5-0.5B-Instruct-GGUF", "qwen2.5-0.5b-instruct-q4_k_m.gguf", 491_400_032)],
            vision: false, memoryNote: "极速", tags: ["轻量", "国内源"]),
        ModelOption(id: "llama32-3b-q4", name: "Llama 3.2 3B", detail: "英文与通用对话均衡，生态成熟", category: .text,
            files: [mirror("bartowski/Llama-3.2-3B-Instruct-GGUF", "Llama-3.2-3B-Instruct-Q4_K_M.gguf", 2_019_377_696)],
            vision: false, memoryNote: "8GB 可运行", tags: ["英文", "通用", "国内镜像"]),
        ModelOption(id: "qwen25-7b-q3", name: "Qwen2.5 7B Instruct Q3", detail: "大模型压缩版 · 质量更高，速度与内存压力更大", category: .text,
            files: [ms("Qwen/Qwen2.5-7B-Instruct-GGUF", "qwen2.5-7b-instruct-q3_k_m.gguf", 3_808_391_072)],
            vision: false, memoryNote: "8GB 压力较大", tags: ["中文", "大模型", "国内源"]),
        ModelOption(id: "qwen3-8b-q4", name: "Qwen3 8B", detail: "大模型 · 质量强但 8GB 内存可能闪退，实验性", category: .text,
            files: [ms("Qwen/Qwen3-8B-GGUF", "Qwen3-8B-Q4_K_M.gguf", 5_027_783_488)],
            vision: false, memoryNote: "8GB 压力大", tags: ["大模型", "实验", "国内源"]),
        ModelOption(id: "minicpm4-8b-q4", name: "MiniCPM4 8B", detail: "面壁 8B · 中文强，内存压力大，实验性", category: .text,
            files: [ms("openbmb/MiniCPM4-8B-GGUF", "MiniCPM4-8B-Q4_K_M.gguf", 4_965_526_048)],
            vision: false, memoryNote: "8GB 压力大", tags: ["中文", "实验", "国内源"]),
        // MARK: 推理 / 代码
        ModelOption(id: "deepseek-r1-1.5b-q4", name: "DeepSeek R1 Distill 1.5B", detail: "轻量推理 · 会先思考再回答，速度较慢", category: .reasoning,
            files: [mirror("bartowski/DeepSeek-R1-Distill-Qwen-1.5B-GGUF", "DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf", 1_117_320_800)],
            vision: false, memoryNote: "流畅", tags: ["推理", "DeepSeek", "国内镜像"]),
        ModelOption(id: "phi4-mini-q4", name: "Phi-4 Mini 3.8B", detail: "逻辑、数学与代码能力突出", category: .reasoning,
            files: [mirror("bartowski/microsoft_Phi-4-mini-instruct-GGUF", "microsoft_Phi-4-mini-instruct-Q4_K_M.gguf", 2_491_874_688)],
            vision: false, memoryNote: "8GB 可运行", tags: ["逻辑", "代码", "国内镜像"]),
        ModelOption(id: "qwen25-coder-3b-q4", name: "Qwen2.5 Coder 3B", detail: "代码专用 · 补全、解释与改 Bug", category: .code,
            files: [ms("Qwen/Qwen2.5-Coder-3B-Instruct-GGUF", "qwen2.5-coder-3b-instruct-q4_k_m.gguf", 2_104_932_800)],
            vision: false, memoryNote: "8GB 流畅", tags: ["代码", "国内源"]),
        ModelOption(id: "qwen25-coder-7b-q4", name: "Qwen2.5 Coder 7B", detail: "代码质量优先 · 内存压力较大", category: .code,
            files: [ms("Qwen/Qwen2.5-Coder-7B-Instruct-GGUF", "qwen2.5-coder-7b-instruct-q4_k_m.gguf", 4_683_073_536)],
            vision: false, memoryNote: "8GB 压力大", tags: ["代码", "大模型", "国内源"])
    ]
}

struct ModelDownloadState: Equatable {
    enum Status: Equatable {
        case idle
        case downloading
        case paused
        case completed
        case failed(String)
    }
    var status: Status = .idle
    var progress: Double = 0
    var downloadedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var currentFileName: String = ""
    var speedBytesPerSecond: Double = 0
    var sourceName: String = ""
    var etaSeconds: Double? {
        guard speedBytesPerSecond > 1024, totalBytes > downloadedBytes else { return nil }
        return Double(totalBytes - downloadedBytes) / speedBytesPerSecond
    }
}

@MainActor
final class ModelManager: NSObject, ObservableObject {
    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: "selectedModelID") }
    }
    @Published var importedModelName: String? {
        didSet { UserDefaults.standard.set(importedModelName, forKey: "importedModelName") }
    }
    @Published var downloadStates: [String: ModelDownloadState] = [:]
    @Published var statusText: String = ""
    @Published private(set) var refreshToken = 0

    private var session: URLSession?
    private var currentTask: URLSessionDownloadTask?
    private var currentOption: ModelOption?
    private var currentFileIndex = 0
    private var completedBytesBeforeCurrentFile: Int64 = 0
    private var lastProgressDate = Date()
    private var lastProgressBytes: Int64 = 0
    private var resumeDataByFile: [String: Data] = [:]
    private var currentSourceIndex = 0
    private var lastUIUpdate = Date.distantPast
    private var smoothedSpeed: Double = 0
    private var downloadContinuation: CheckedContinuation<Void, Error>?
    private var parallelTask: Task<Void, Error>?
    private var pauseRequested = false

    override init() {
        selectedModelID = UserDefaults.standard.string(forKey: "selectedModelID") ?? ModelOption.all[0].id
        importedModelName = UserDefaults.standard.string(forKey: "importedModelName")
        super.init()
        refreshStates()
    }

    var selectedOption: ModelOption {
        ModelOption.all.first(where: { $0.id == selectedModelID }) ?? ModelOption.all[0]
    }

    var modelsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func localURL(for file: ModelFile) -> URL {
        modelsDirectory.appendingPathComponent(file.fileName)
    }

    func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    func isFileDownloaded(_ file: ModelFile) -> Bool {
        fileSize(at: localURL(for: file)) >= Int64(Double(file.sizeBytes) * 0.92)
    }

    func isDownloaded(_ option: ModelOption) -> Bool {
        option.files.allSatisfy(isFileDownloaded)
    }

    func downloadedBytes(for option: ModelOption) -> Int64 {
        option.files.reduce(0) { sum, file in
            let done = min(fileSize(at: localURL(for: file)), file.sizeBytes)
            let parts = isFileDownloaded(file) ? 0 : ParallelDownloader.existingPartBytes(destination: localURL(for: file))
            return sum + min(done + parts, file.sizeBytes)
        }
    }

    var activeModelURL: URL? {
        if let importedModelName {
            let url = modelsDirectory.appendingPathComponent(importedModelName)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        let option = selectedOption
        return isFileDownloaded(option.modelFile) ? localURL(for: option.modelFile) : nil
    }

    var activeMMProjURL: URL? {
        guard importedModelName == nil, let file = selectedOption.mmprojFile,
              isFileDownloaded(file) else { return nil }
        return localURL(for: file)
    }

    var activeSupportsVision: Bool {
        selectedOption.vision && activeModelURL != nil && activeMMProjURL != nil && importedModelName == nil
    }

    var activeModelDisplayName: String {
        if let importedModelName, activeModelURL != nil { return importedModelName }
        return selectedOption.name
    }

    var downloadedOptions: [ModelOption] { ModelOption.all.filter(isDownloaded) }

    /// 可通过局域网 API 提供服务的模型 ID（供复制粘贴到其他客户端）。
    var serviceModelIDs: [String] {
        var ids = downloadedOptions.map(\.id)
        if let importedModelName, activeModelURL != nil { ids.append(importedModelName) }
        if ids.isEmpty, activeModelURL != nil { ids.append(selectedOption.id) }
        return ids
    }

    func option(forServiceModelID id: String) -> ModelOption? {
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return downloadedOptions.first {
            $0.id.lowercased() == key || $0.name.lowercased() == key || $0.modelFile.fileName.lowercased() == key
        }
    }

    func urls(for option: ModelOption) -> (model: URL, mmproj: URL?) {
        (localURL(for: option.modelFile), option.mmprojFile.map { localURL(for: $0) })
    }

    var totalDownloadedBytes: Int64 {
        ModelOption.all.reduce(0) { $0 + downloadedBytes(for: $1) }
    }

    func state(for option: ModelOption) -> ModelDownloadState {
        downloadStates[option.id] ?? ModelDownloadState(
            status: isDownloaded(option) ? .completed : .idle,
            progress: option.totalSizeBytes > 0 ? Double(downloadedBytes(for: option)) / Double(option.totalSizeBytes) : 0,
            downloadedBytes: downloadedBytes(for: option),
            totalBytes: option.totalSizeBytes
        )
    }

    func refreshStates() {
        for option in ModelOption.all where downloadStates[option.id]?.status != .downloading {
            let bytes = downloadedBytes(for: option)
            downloadStates[option.id] = ModelDownloadState(
                status: isDownloaded(option) ? .completed : .idle,
                progress: option.totalSizeBytes > 0 ? Double(bytes) / Double(option.totalSizeBytes) : 0,
                downloadedBytes: bytes,
                totalBytes: option.totalSizeBytes
            )
        }
        refreshToken += 1
    }

    func download(_ option: ModelOption) async throws {
        if isDownloaded(option) {
            selectedModelID = option.id
            useBuiltInModel()
            refreshStates()
            return
        }
        guard parallelTask == nil else {
            throw NSError(domain: "PocketMind", code: 1, userInfo: [NSLocalizedDescriptionKey: "已有模型正在下载，请先暂停或等待完成。"])
        }
        selectedModelID = option.id
        useBuiltInModel()
        currentOption = option
        pauseRequested = false
        let task = Task<Void, Error> { @MainActor in
            var completed: Int64 = 0
            for (index, file) in option.files.enumerated() {
                if self.isFileDownloaded(file) {
                    completed += file.sizeBytes
                    continue
                }
                self.currentFileIndex = index
                self.completedBytesBeforeCurrentFile = completed
                self.lastProgressDate = Date()
                self.lastProgressBytes = completed
                self.smoothedSpeed = 0
                self.statusText = "多线程下载中（\(ParallelDownloader.threadCount) 线程 · 支持断点续传）"
                let base = completed
                try await ParallelDownloader.download(
                    urls: file.downloadURLs,
                    destination: self.localURL(for: file),
                    totalSize: file.sizeBytes
                ) { fileBytes in
                    Task { @MainActor in
                        let downloaded = base + fileBytes
                        let now = Date()
                        guard now.timeIntervalSince(self.lastUIUpdate) >= 0.15 else { return }
                        self.lastUIUpdate = now
                        let elapsed = now.timeIntervalSince(self.lastProgressDate)
                        if elapsed >= 0.15 {
                            let instant = Double(max(0, downloaded - self.lastProgressBytes)) / elapsed
                            self.smoothedSpeed = self.smoothedSpeed == 0 ? instant : self.smoothedSpeed * 0.65 + instant * 0.35
                            self.lastProgressDate = now
                            self.lastProgressBytes = downloaded
                        }
                        self.updateState(option, status: .downloading, downloaded: downloaded, fileName: file.fileName, speed: self.smoothedSpeed)
                    }
                }
                completed += file.sizeBytes
            }
        }
        parallelTask = task
        do {
            try await task.value
        } catch {
            parallelTask = nil
            currentOption = nil
            if pauseRequested {
                var state = state(for: option)
                state.status = .paused
                state.speedBytesPerSecond = 0
                state.downloadedBytes = downloadedBytes(for: option)
                state.progress = option.totalSizeBytes > 0 ? Double(state.downloadedBytes) / Double(option.totalSizeBytes) : 0
                downloadStates[option.id] = state
                statusText = "已暂停，进度已保存，可断点续传"
            } else if !(error is CancellationError) {
                var state = state(for: option)
                state.status = .failed(error.localizedDescription)
                state.speedBytesPerSecond = 0
                downloadStates[option.id] = state
            }
            throw error
        }
        parallelTask = nil
        currentOption = nil
        updateState(option, status: .completed, downloaded: option.totalSizeBytes)
        refreshStates()
        statusText = "下载完成：\(option.name)"
    }

    func pauseDownload(_ option: ModelOption) {
        guard currentOption?.id == option.id else { return }
        pauseRequested = true
        var immediate = state(for: option); immediate.status = .paused; immediate.speedBytesPerSecond = 0
        downloadStates[option.id] = immediate
        parallelTask?.cancel()
    }

    func cancelDownload(_ option: ModelOption) {
        var immediate = state(for: option); immediate.status = .idle; immediate.speedBytesPerSecond = 0
        downloadStates[option.id] = immediate
        if currentOption?.id == option.id {
            pauseRequested = false
            parallelTask?.cancel()
            parallelTask = nil
            currentTask?.cancel()
            currentTask = nil
            currentOption = nil
            downloadContinuation?.resume(throwing: CancellationError())
            downloadContinuation = nil
        }
        for file in option.files {
            resumeDataByFile[file.fileName] = nil
            ParallelDownloader.removeParts(destination: localURL(for: file))
            if !isFileDownloaded(file) {
                try? FileManager.default.removeItem(at: localURL(for: file))
            }
        }
        refreshStates()
    }

    func delete(_ option: ModelOption) {
        if currentOption?.id == option.id { cancelDownload(option) }
        for file in option.files {
            try? FileManager.default.removeItem(at: localURL(for: file))
            ParallelDownloader.removeParts(destination: localURL(for: file))
            resumeDataByFile[file.fileName] = nil
        }
        statusText = "已删除 \(option.name)"
        refreshStates()
    }

    func importModel(from sourceURL: URL) throws {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }
        let destination = modelsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        importedModelName = destination.lastPathComponent
        statusText = "已导入模型：\(destination.lastPathComponent)"
        refreshStates()
    }

    func useBuiltInModel() {
        importedModelName = nil
    }

    private func startCurrentFile() {
        guard let option = currentOption else { return }
        guard currentFileIndex < option.files.count else {
            downloadContinuation?.resume()
            downloadContinuation = nil
            return
        }
        let file = option.files[currentFileIndex]
        if session == nil {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 6 * 60 * 60
            config.waitsForConnectivity = true
            session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        }
        let task: URLSessionDownloadTask
        if currentSourceIndex == 0, let resumeData = resumeDataByFile[file.fileName] {
            task = session!.downloadTask(withResumeData: resumeData)
        } else {
            var request = URLRequest(url: file.downloadURLs[min(currentSourceIndex, file.downloadURLs.count - 1)])
            request.timeoutInterval = 60
            request.setValue("PocketMind/2.1 iOS", forHTTPHeaderField: "User-Agent")
            task = session!.downloadTask(with: request)
        }
        currentTask = task
        lastUIUpdate = .distantPast
        updateState(option, status: .downloading, downloaded: completedBytesBeforeCurrentFile, fileName: file.fileName)
        task.resume()
    }

    private func updateState(
        _ option: ModelOption,
        status: ModelDownloadState.Status,
        downloaded: Int64,
        fileName: String = "",
        speed: Double = 0
    ) {
        downloadStates[option.id] = ModelDownloadState(
            status: status,
            progress: option.totalSizeBytes > 0 ? min(1, Double(downloaded) / Double(option.totalSizeBytes)) : 0,
            downloadedBytes: downloaded,
            totalBytes: option.totalSizeBytes,
            currentFileName: fileName,
            speedBytesPerSecond: speed,
            sourceName: option.files.indices.contains(currentFileIndex) ? option.files[currentFileIndex].sourceNames[min(currentSourceIndex, option.files[currentFileIndex].sourceNames.count - 1)] : option.sourceName
        )
    }
}

extension ModelManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor in
            guard let option = self.currentOption else { return }
            let downloaded = self.completedBytesBeforeCurrentFile + totalBytesWritten
            let now = Date()
            // 0.15 秒刷新一次：进度条跟手，又不让 SwiftUI 被高频回调拖慢。
            guard now.timeIntervalSince(self.lastUIUpdate) >= 0.15 else { return }
            self.lastUIUpdate = now
            let elapsed = now.timeIntervalSince(self.lastProgressDate)
            if elapsed >= 0.15 {
                let instant = Double(max(0, downloaded - self.lastProgressBytes)) / elapsed
                self.smoothedSpeed = self.smoothedSpeed == 0 ? instant : self.smoothedSpeed * 0.65 + instant * 0.35
                self.lastProgressDate = now
                self.lastProgressBytes = downloaded
            }
            let speed = self.smoothedSpeed
            self.updateState(
                option,
                status: .downloading,
                downloaded: downloaded,
                fileName: option.files[self.currentFileIndex].fileName,
                speed: speed
            )
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            Task { @MainActor in
                if let option = self.currentOption,
                   self.currentSourceIndex + 1 < option.files[self.currentFileIndex].downloadURLs.count {
                    self.currentSourceIndex += 1
                    self.currentTask = nil
                    self.statusText = "当前源返回 \(http.statusCode)，正在切换备用源…"
                    self.startCurrentFile()
                } else if let option = self.currentOption {
                    var state = self.state(for: option)
                    state.status = .failed("下载源返回 HTTP \(http.statusCode)")
                    self.downloadStates[option.id] = state
                    self.downloadContinuation?.resume(throwing: NSError(domain: "PocketMind", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "下载源返回 HTTP \(http.statusCode)"]))
                    self.downloadContinuation = nil
                    self.currentTask = nil
                    self.currentOption = nil
                }
            }
            return
        }
        let temporaryCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketmind-\(UUID().uuidString).gguf")
        do {
            try FileManager.default.copyItem(at: location, to: temporaryCopy)
        } catch {
            Task { @MainActor in
                self.downloadContinuation?.resume(throwing: error)
                self.downloadContinuation = nil
            }
            return
        }

        Task { @MainActor in
            guard let option = self.currentOption else { return }
            let file = option.files[self.currentFileIndex]
            let destination = self.localURL(for: file)
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: temporaryCopy, to: destination)
            } catch {
                self.downloadContinuation?.resume(throwing: error)
                self.downloadContinuation = nil
                self.currentTask = nil
                self.currentOption = nil
                return
            }
            self.resumeDataByFile[file.fileName] = nil
            self.completedBytesBeforeCurrentFile += file.sizeBytes
            self.currentFileIndex += 1
            self.currentSourceIndex = 0
            self.currentTask = nil
            if self.currentFileIndex >= option.files.count {
                self.updateState(option, status: .completed, downloaded: option.totalSizeBytes)
                self.downloadContinuation?.resume()
                self.downloadContinuation = nil
            } else {
                self.startCurrentFile()
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in
            // 国内源失败自动切到下一个源重试当前文件。
            if let option = self.currentOption,
               self.currentSourceIndex + 1 < option.files[self.currentFileIndex].downloadURLs.count {
                self.currentSourceIndex += 1
                self.resumeDataByFile[option.files[self.currentFileIndex].fileName] = nil
                self.currentTask = nil
                self.statusText = "当前源失败，正在切换到 \(option.files[self.currentFileIndex].sourceNames[self.currentSourceIndex])…"
                self.startCurrentFile()
                return
            }
            if let option = self.currentOption {
                var state = self.state(for: option)
                state.status = .failed(error.localizedDescription)
                state.speedBytesPerSecond = 0
                self.downloadStates[option.id] = state
            }
            self.downloadContinuation?.resume(throwing: error)
            self.downloadContinuation = nil
            self.currentTask = nil
            self.currentOption = nil
        }
    }
}
