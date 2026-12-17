import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @State private var showingSettings = false
    @State private var showingModelPicker = false
    @State private var showingImporter = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                if viewModel.modelManager.activeModelURL == nil {
                    modelSetupCard
                        .padding(.horizontal, TW.space4)
                        .padding(.top, TW.space3)
                }
                messageList
                composer
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showingModelPicker) {
            ModelPickerView(
                viewModel: viewModel,
                onImport: {
                    showingModelPicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showingImporter = true
                    }
                }
            )
            .presentationDetents([.medium, .large])
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.importModel(from: url)
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Background (white Tailwind theme + soft sky wash)

    private var background: some View {
        ZStack {
            TW.zinc50.ignoresSafeArea()
            LinearGradient(
                colors: [TW.sky50, TW.white, TW.zinc50],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            Circle()
                .fill(TW.sky100.opacity(0.75))
                .frame(width: 320, height: 320)
                .blur(radius: 60)
                .offset(x: 150, y: -320)
            Circle()
                .fill(Color(red: 0.93, green: 0.90, blue: 1.0).opacity(0.65))
                .frame(width: 280, height: 280)
                .blur(radius: 70)
                .offset(x: -170, y: 330)
        }
    }

    // MARK: - Header with Liquid Glass controls

    private var header: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: TW.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(TW.sky600)
                        Text("PocketMind")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(TW.zinc900)
                    }
                    Text(statusLine)
                        .font(.caption)
                        .foregroundStyle(TW.zinc500)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    showingModelPicker = true
                } label: {
                    Image(systemName: "cpu")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("选择模型")

                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("设置")

                Button {
                    viewModel.clearChat()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .disabled(viewModel.messages.isEmpty || viewModel.isGenerating)
                .accessibilityLabel("清空对话")
            }
            .padding(.horizontal, TW.space4)
            .padding(.top, TW.space3)
            .padding(.bottom, TW.space2)
        }
    }

    private var statusLine: String {
        if viewModel.isLoadingModel { return "正在加载模型到 Metal…" }
        if viewModel.isGenerating { return "本地推理中 · \(viewModel.modelManager.activeModelDisplayName)" }
        if viewModel.modelManager.activeModelURL != nil {
            return "离线可用 · \(viewModel.modelManager.activeModelDisplayName)"
        }
        return "尚未下载模型"
    }

    // MARK: - Model setup

    private var modelSetupCard: some View {
        VStack(alignment: .leading, spacing: TW.space3) {
            HStack(spacing: TW.space3) {
                ZStack {
                    RoundedRectangle(cornerRadius: TW.radiusXl, style: .continuous)
                        .fill(TW.sky50)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title2)
                        .foregroundStyle(TW.sky600)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text("先下载一个本地模型")
                        .font(.headline)
                        .foregroundStyle(TW.zinc900)
                    Text("\(viewModel.modelManager.selectedOption.name) · \(viewModel.modelManager.selectedOption.approximateSize) · 下载后完全离线")
                        .font(.subheadline)
                        .foregroundStyle(TW.zinc500)
                }
                Spacer()
            }

            if let progress = viewModel.modelManager.downloadProgress {
                ProgressView(value: progress)
                    .tint(TW.sky500)
                HStack {
                    Text("下载中 \(Int(progress * 100))%")
                        .font(.caption)
                        .foregroundStyle(TW.zinc500)
                    Spacer()
                    Button("取消") { viewModel.modelManager.cancelDownload() }
                        .font(.caption.weight(.semibold))
                }
            } else {
                HStack(spacing: TW.space3) {
                    Button {
                        viewModel.downloadModel()
                    } label: {
                        Label("下载模型", systemImage: "arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, TW.space4)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.sky600)

                    Button {
                        showingImporter = true
                    } label: {
                        Text("导入 GGUF")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, TW.space4)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glass)
                }
            }

            if !viewModel.modelManager.statusText.isEmpty {
                Text(viewModel.modelManager.statusText)
                    .font(.caption)
                    .foregroundStyle(TW.zinc500)
            }
        }
        .padding(TW.space5)
        .twCard()
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: TW.space4) {
                    if viewModel.messages.isEmpty {
                        emptyState
                    }
                    ForEach(viewModel.messages) { message in
                        MessageBubble(message: message, isStreaming: viewModel.isGenerating && message.id == viewModel.messages.last?.id)
                            .id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, TW.space4)
                .padding(.vertical, TW.space4)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: TW.space5) {
            ZStack {
                Circle()
                    .fill(TW.sky50)
                    .frame(width: 88, height: 88)
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(TW.sky600)
            }

            VStack(spacing: TW.space2) {
                Text("你的口袋本地 AI")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(TW.zinc900)
                Text("模型在 iPhone 本机运行，聊天内容不离开设备。")
                    .font(.subheadline)
                    .foregroundStyle(TW.zinc500)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: TW.space3) {
                suggestion("用一句话解释什么是液态玻璃设计")
                suggestion("帮我写一个 SwiftUI 白色主题按钮")
                suggestion("给我一个今天的学习计划")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, TW.space8)
    }

    private func suggestion(_ text: String) -> some View {
        Button {
            viewModel.input = text
            inputFocused = true
        } label: {
            HStack {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(TW.zinc700)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(TW.zinc400)
            }
            .padding(.horizontal, TW.space4)
            .padding(.vertical, 14)
            .twCard(radius: TW.radius2Xl)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Composer (Liquid Glass)

    private var composer: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(alignment: .bottom, spacing: TW.space3) {
                TextField("问点什么…", text: $viewModel.input, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(TW.zinc900)
                    .lineLimit(1...5)
                    .focused($inputFocused)
                    .padding(.horizontal, TW.space4)
                    .padding(.vertical, 13)
                    .liquidGlass(cornerRadius: 26)

                if viewModel.isGenerating {
                    Button {
                        viewModel.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.rose500)
                    .accessibilityLabel("停止生成")
                } else {
                    Button {
                        viewModel.send()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 19, weight: .bold))
                            .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.sky600)
                    .disabled(!viewModel.canSend)
                    .accessibilityLabel("发送")
                }
            }
            .padding(.horizontal, TW.space4)
            .padding(.top, TW.space2)
            .padding(.bottom, TW.space3)
        }
    }
}

// MARK: - Bubble

private struct MessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool

    var body: some View {
        HStack(alignment: .top, spacing: TW.space3) {
            if message.role == .assistant {
                avatar
                bubble
                Spacer(minLength: 36)
            } else {
                Spacer(minLength: 36)
                bubble
            }
        }
    }

    private var avatar: some View {
        ZStack {
            Circle().fill(TW.sky50)
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(TW.sky600)
        }
        .frame(width: 34, height: 34)
        .overlay {
            Circle().stroke(TW.zinc200, lineWidth: 1)
        }
    }

    private var bubble: some View {
        Group {
            if message.content.isEmpty && isStreaming {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("思考中…")
                        .font(.subheadline)
                        .foregroundStyle(TW.zinc500)
                }
            } else {
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(message.role == .user ? Color.white : TW.zinc900)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, TW.space4)
        .padding(.vertical, 13)
        .background(
            message.role == .user ? TW.sky600 : TW.white,
            in: RoundedRectangle(cornerRadius: TW.radius2Xl, style: .continuous)
        )
        .overlay {
            if message.role == .assistant {
                RoundedRectangle(cornerRadius: TW.radius2Xl, style: .continuous)
                    .stroke(TW.zinc200, lineWidth: 1)
            }
        }
        .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 3)
    }
}

// MARK: - Settings

private struct SettingsView: View {
    @ObservedObject var viewModel: ChatViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("系统提示词") {
                    TextEditor(text: $viewModel.systemPrompt)
                        .frame(minHeight: 96)
                }
                Section("生成参数") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("温度")
                            Spacer()
                            Text(viewModel.temperature, format: .number.precision(.fractionLength(2)))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.temperature, in: 0...1.2, step: 0.05)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("最大回复 tokens")
                            Spacer()
                            Text("\(Int(viewModel.maxTokens))")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.maxTokens, in: 128...2048, step: 128)
                    }
                }
                Section {
                    Text("上下文长度固定为 4096，这是 8GB 内存 iPhone 上较稳妥的设置。模型通过 llama.cpp + Metal 在本机推理。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Model picker

private struct ModelPickerView: View {
    @ObservedObject var viewModel: ChatViewModel
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("内置模型") {
                    ForEach(ModelOption.all) { option in
                        Button {
                            viewModel.selectBuiltInModel(option)
                        } label: {
                            HStack(spacing: TW.space3) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.name)
                                        .font(.headline)
                                        .foregroundStyle(TW.zinc900)
                                    Text(option.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(TW.zinc500)
                                    Text(viewModel.modelManager.isDownloaded(option) ? "已下载" : option.approximateSize)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(viewModel.modelManager.isDownloaded(option) ? TW.emerald500 : TW.zinc400)
                                }
                                Spacer()
                                if viewModel.modelManager.selectedModelID == option.id
                                    && viewModel.modelManager.importedModelName == nil {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(TW.sky600)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("自定义模型") {
                    Button {
                        onImport()
                    } label: {
                        Label("从文件导入 GGUF", systemImage: "folder")
                    }
                    if let imported = viewModel.modelManager.importedModelName {
                        HStack {
                            Text(imported)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(TW.sky600)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        viewModel.modelManager.deleteSelectedModel()
                    } label: {
                        Label("删除当前内置模型文件", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("模型")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
