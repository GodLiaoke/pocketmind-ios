import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @State private var selectedTab = 0
    @State private var showSplash = true

    var body: some View {
        TabView(selection: $selectedTab) {
            ChatView(viewModel: viewModel, openModels: { selectedTab = 1 }, openRemote: { selectedTab = 2 })
                .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(0)

            ModelLibraryView(viewModel: viewModel)
                .tabItem { Label("模型", systemImage: "arrow.down.circle.fill") }
                .tag(1)

            RemoteView(viewModel: viewModel)
                .tabItem { Label("远程", systemImage: "antenna.radiowaves.left.and.right") }
                .tag(2)

            SettingsView(viewModel: viewModel)
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                .tag(3)
        }
        .tint(TW.sky600)
        .overlay {
            if showSplash {
                SplashView(viewModel: viewModel)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .task {
            // 开场动画期间预加载模型：至少展示 2.4 秒动画，
            // 模型加载中则等它就绪（最长等 10 秒，避免卡死在开屏）。
            let start = Date()
            while Date().timeIntervalSince(start) < 2.4
                    || (viewModel.isLoadingModel && Date().timeIntervalSince(start) < 10) {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            withAnimation(.easeInOut(duration: 0.5)) { showSplash = false }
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
}

private struct ChatView: View {
    @ObservedObject var viewModel: ChatViewModel
    let openModels: () -> Void
    let openRemote: () -> Void

    @State private var showingSessions = false
    @State private var showingPhotoPicker = false
    @State private var showingFileImporter = false
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                if viewModel.currentMode == .local && viewModel.modelManager.activeModelURL == nil {
                    setupBanner(
                        title: "还没有本地模型",
                        detail: "去模型页下载最新 MiniCPM5 / Qwen3.5，多模态可分析图片",
                        actionTitle: "下载模型",
                        action: openModels
                    )
                }
                messageList
                if let attachment = viewModel.pendingAttachment {
                    pendingAttachmentBar(attachment)
                }
                composer
            }
        }
        .overlay {
            if showingSessions {
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.easeInOut(duration: 0.28)) { showingSessions = false } }
                    SessionListView(viewModel: viewModel, onClose: {
                        withAnimation(.easeInOut(duration: 0.28)) { showingSessions = false }
                    })
                    .frame(width: min(330, UIScreen.main.bounds.width * 0.86))
                    .background(Color(red: 0.980, green: 0.976, blue: 0.961))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: Color.black.opacity(0.18), radius: 24, x: 8, y: 0)
                    .ignoresSafeArea(edges: .vertical)
                    .transition(.move(edge: .leading))
                }
                .zIndex(5)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.startLocation.x < 28 && value.translation.width > 70 {
                        withAnimation(.easeInOut(duration: 0.28)) { showingSessions = true }
                    } else if showingSessions && value.translation.width < -70 {
                        withAnimation(.easeInOut(duration: 0.28)) { showingSessions = false }
                    }
                }
        )
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    viewModel.setPendingImage(data: data)
                }
                photoItem = nil
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.image, .text, .json, .commaSeparatedText, .data],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                viewModel.setPendingFile(data: data, fileName: url.lastPathComponent)
            }
        }
    }

    private var background: some View {
        Color(red: 0.980, green: 0.976, blue: 0.961).ignoresSafeArea()
    }

    private var header: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: TW.space3) {
                Button {
                    withAnimation(.easeInOut(duration: 0.28)) { showingSessions = true }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .foregroundStyle(TW.zinc900)
                .accessibilityLabel("会话列表")

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.currentSession?.title ?? "口袋AI")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(TW.zinc900)
                        .lineLimit(1)
                    Text(statusLine)
                        .font(.caption)
                        .foregroundStyle(TW.zinc500)
                        .lineLimit(1)
                }

                Spacer()

                Menu {
                    Button {
                        viewModel.newSession(mode: .local)
                    } label: {
                        Label("新建本地对话", systemImage: "iphone")
                    }
                    Button {
                        viewModel.newSession(mode: .remote)
                    } label: {
                        Label("新建远程对话", systemImage: "antenna.radiowaves.left.and.right")
                    }
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .foregroundStyle(TW.zinc900)
                .accessibilityLabel("新建对话")
            }
            .padding(.horizontal, TW.space4)
            .padding(.top, TW.space3)
            .padding(.bottom, TW.space2)
        }
    }

    private var statusLine: String {
        if viewModel.isGenerating && viewModel.deepThinkEnabled { return "深度思考中…" }
        if viewModel.isSearchingWeb { return "正在联网搜索最新资料…" }
        if viewModel.isLoadingModel { return "正在加载模型到 Metal…" }
        if viewModel.isGenerating {
            return viewModel.currentMode == .local ? "本地推理中" : "远程生成中"
        }
        if viewModel.currentMode == .remote {
            return "远程 · \(viewModel.selectedRemoteProfile?.model ?? "未配置")"
        }
        if viewModel.modelManager.activeModelURL != nil {
            let vision = viewModel.modelManager.activeSupportsVision ? " · 支持图片" : ""
            return "离线可用 · \(viewModel.modelManager.activeModelDisplayName)\(vision)"
        }
        return "口袋AI · 尚未下载模型"
    }

    private var modeBar: some View {
        Picker("对话模式", selection: Binding(
            get: { viewModel.currentMode },
            set: { viewModel.setCurrentMode($0) }
        )) {
            ForEach(ChatMode.allCases, id: \.self) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, TW.space4)
        .padding(.vertical, TW.space2)
    }

    private func setupBanner(title: String, detail: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: TW.space3) {
            Image(systemName: viewModel.currentMode == .local ? "arrow.down.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(TW.sky600)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TW.zinc900)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(TW.zinc500)
                    .lineLimit(1)
            }
            Spacer()
            Button(actionTitle, action: action)
                .font(.caption.weight(.bold))
                .buttonStyle(.glassProminent)
                .tint(TW.sky600)
        }
        .padding(.horizontal, TW.space4)
        .padding(.vertical, 10)
        .twCard(radius: TW.radius2Xl)
        .padding(.horizontal, TW.space4)
        .padding(.bottom, TW.space2)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: TW.space4) {
                    if viewModel.messages.isEmpty {
                        emptyState
                    }
                    ForEach(viewModel.messages) { message in
                        MessageBubble(
                            message: message,
                            attachmentURL: message.attachment.map { viewModel.attachmentURL(for: $0) },
                            isStreaming: viewModel.isGenerating && message.id == viewModel.messages.last?.id
                        )
                        .id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, TW.space4)
                .padding(.vertical, TW.space4)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { inputFocused = false })
            .onChange(of: viewModel.messages) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.currentSessionID) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: TW.space5) {
            Image(systemName: "sparkles")
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(TW.sky600)
                .frame(width: 88, height: 88)
                .background(TW.sky50, in: Circle())

            VStack(spacing: TW.space2) {
                Text("你好，有什么可以帮你？")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(TW.zinc900)
                Text("本地模型离线运行，也可切换远程服务。开启深度思考，回答会先推理再作答。")
                    .font(.subheadline)
                    .foregroundStyle(TW.zinc500)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: TW.space3) {
                suggestion("分析我上传的图片，指出重要细节")
                suggestion("帮我制定一个今天的学习计划")
                suggestion("用简洁的话解释什么是液态玻璃设计")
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

    private func pendingAttachmentBar(_ attachment: PendingAttachment) -> some View {
        HStack(spacing: TW.space3) {
            if attachment.kind == .image, let image = UIImage(data: attachment.data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Image(systemName: attachment.kind == .text ? "doc.text.fill" : "paperclip")
                    .foregroundStyle(TW.sky600)
                    .frame(width: 40, height: 40)
                    .background(TW.sky50, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TW.zinc900)
                    .lineLimit(1)
                Text(attachment.kind == .image ? "将由多模态模型分析" : "附件将随消息发送")
                    .font(.caption)
                    .foregroundStyle(TW.zinc500)
            }
            Spacer()
            Button {
                viewModel.pendingAttachment = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(TW.zinc400)
            }
        }
        .padding(.horizontal, TW.space3)
        .padding(.vertical, 8)
        .twCard(radius: TW.radius2Xl)
        .padding(.horizontal, TW.space4)
        .padding(.bottom, TW.space2)
    }

    private var composer: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    viewModel.deepThinkEnabled.toggle()
                } label: {
                    Label(viewModel.deepThinkEnabled ? "深度思考开" : "深度思考", systemImage: "brain")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(viewModel.deepThinkEnabled ? TW.zinc900 : TW.white, in: Capsule())
                        .foregroundStyle(viewModel.deepThinkEnabled ? Color.white : TW.zinc500)
                        .overlay { Capsule().stroke(TW.zinc200, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                Button {
                    viewModel.setCurrentMode(viewModel.currentMode == .local ? .remote : .local)
                } label: {
                    Label(viewModel.currentMode == .local ? "本地" : "远程", systemImage: viewModel.currentMode == .local ? "iphone" : "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(TW.white, in: Capsule())
                        .foregroundStyle(TW.zinc500)
                        .overlay { Capsule().stroke(TW.zinc200, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                Button {
                    viewModel.webSearchEnabled.toggle()
                } label: {
                    Label(viewModel.webSearchEnabled ? "联网搜索开" : "联网搜索", systemImage: "globe")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(viewModel.webSearchEnabled ? TW.sky600 : TW.zinc100, in: Capsule())
                        .foregroundStyle(viewModel.webSearchEnabled ? Color.white : TW.zinc500)
                }
                .buttonStyle(.plain)
                if viewModel.isSearchingWeb {
                    ProgressView().controlSize(.small)
                    Text("搜索中…").font(.caption).foregroundStyle(TW.zinc500)
                }
                Spacer()
                if inputFocused {
                    Button {
                        inputFocused = false
                    } label: {
                        Label("收起键盘", systemImage: "keyboard.chevron.compact.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(TW.zinc100, in: Capsule())
                            .foregroundStyle(TW.zinc500)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, TW.space4)
            }
        GlassEffectContainer(spacing: 12) {
            HStack(alignment: .bottom, spacing: TW.space2) {
                Menu {
                    Button {
                        showingPhotoPicker = true
                    } label: {
                        Label("上传图片", systemImage: "photo")
                    }
                    Button {
                        showingFileImporter = true
                    } label: {
                        Label("上传文件", systemImage: "doc")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .bold))
                        .frame(width: 42, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("添加附件")

                TextField("问点什么，或上传附件分析…", text: $viewModel.input, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(TW.zinc900)
                    .lineLimit(1...5)
                    .focused($inputFocused)
                    .padding(.horizontal, TW.space4)
                    .padding(.vertical, 11)
                    .background(TW.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(TW.zinc200, lineWidth: 1) }
                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 3)

                if viewModel.isGenerating {
                    Button {
                        viewModel.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.rose500)
                    .accessibilityLabel("停止生成")
                } else {
                    Button {
                        inputFocused = false
                        viewModel.send()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 19, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.zinc900)
                    .disabled(!viewModel.canSend)
                    .accessibilityLabel("发送")
                }
            }
            .padding(.horizontal, TW.space4)
            .padding(.top, 2)
            .padding(.bottom, 2)
        }
            if viewModel.isGenerating || viewModel.generatedTokenCount > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                    Text("tok: \(String(format: "%.1f", viewModel.tokensPerSecond))/s")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text("· 已生成 \(viewModel.generatedTokenCount) tok")
                        .monospacedDigit()
                    if viewModel.isGenerating {
                        Circle().fill(TW.emerald500).frame(width: 6, height: 6)
                    }
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(TW.zinc500)
                .padding(.horizontal, TW.space4 + 4)
                .padding(.bottom, TW.space2)
            } else {
                Spacer().frame(height: TW.space2)
            }
        }
    }
}

private struct SessionListView: View {
    @ObservedObject var viewModel: ChatViewModel
    var onClose: () -> Void = {}
    @State private var searchText = ""
    @State private var renamingSession: ChatSession?
    @State private var renameText = ""

    private var filteredSessions: [ChatSession] {
        guard !searchText.isEmpty else { return viewModel.sessions }
        return viewModel.sessions.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || $0.preview.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        viewModel.newSession(mode: .local)
                        onClose()
                    } label: {
                        Label("新建本地对话", systemImage: "iphone")
                    }
                    Button {
                        viewModel.newSession(mode: .remote)
                        onClose()
                    } label: {
                        Label("新建远程对话", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }

                Section("会话") {
                    ForEach(filteredSessions) { session in
                        Button {
                            viewModel.selectSession(session)
                            onClose()
                        } label: {
                            HStack(spacing: TW.space3) {
                                Image(systemName: session.mode == .local ? "iphone" : "antenna.radiowaves.left.and.right")
                                    .foregroundStyle(TW.sky600)
                                    .frame(width: 36, height: 36)
                                    .background(TW.sky50, in: Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(session.title)
                                            .font(.headline)
                                            .foregroundStyle(TW.zinc900)
                                            .lineLimit(1)
                                        if session.isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.caption2)
                                                .foregroundStyle(TW.sky600)
                                        }
                                    }
                                    Text(session.preview)
                                        .font(.caption)
                                        .foregroundStyle(TW.zinc500)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(session.mode.rawValue)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(TW.sky600)
                                    Text(session.updatedAt, style: .time)
                                        .font(.caption2)
                                        .foregroundStyle(TW.zinc400)
                                }
                                if session.id == viewModel.currentSessionID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(TW.sky600)
                                }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                viewModel.togglePin(session)
                            } label: {
                                Label(session.isPinned ? "取消置顶" : "置顶", systemImage: "pin")
                            }
                            .tint(TW.sky500)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.deleteSession(session)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                renamingSession = session
                                renameText = session.title
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            .tint(TW.zinc500)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索会话")
            .navigationTitle("口袋AI")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onClose() }
                }
            }
            .alert("重命名会话", isPresented: Binding(
                get: { renamingSession != nil },
                set: { if !$0 { renamingSession = nil } }
            )) {
                TextField("会话名称", text: $renameText)
                Button("取消", role: .cancel) { renamingSession = nil }
                Button("保存") {
                    if let session = renamingSession {
                        viewModel.renameSession(session, title: renameText)
                    }
                    renamingSession = nil
                }
            }
        }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let attachmentURL: URL?
    let isStreaming: Bool

    private var toolResult: (title: String, body: String)? {
        guard message.content.hasPrefix("🔧"),
              let start = message.content.range(of: "```tool-result"),
              let end = message.content.range(of: "```", range: start.upperBound..<message.content.endIndex) else { return nil }
        let title = String(message.content[..<start.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let body = String(message.content[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (title, body)
    }

    private var thinkText: String? {
        guard message.role == .assistant, let start = message.content.range(of: "<think>") else { return nil }
        let rest = message.content[start.upperBound...]
        if let end = rest.range(of: "</think>") {
            let text = String(rest[..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        let text = String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "正在推理…" : text
    }

    private var answerText: String {
        if toolResult != nil { return "" }
        // 去掉工具调用代码块本身，只展示正文
        var content = message.content
        if let start = content.range(of: "```tool"), let end = content.range(of: "```", range: start.upperBound..<content.endIndex) {
            content.removeSubrange(start.lowerBound..<end.upperBound)
        }
        guard message.role == .assistant, content.contains("<think>") else { return content.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let end = content.range(of: "</think>") {
            return String(content[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    var body: some View {
        HStack(alignment: .top, spacing: TW.space3) {
            if message.role == .assistant {
                bubble
                Spacer(minLength: 12)
            } else {
                Spacer(minLength: 36)
                bubble
            }
        }
    }

    private var avatar: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(TW.sky600)
            .frame(width: 34, height: 34)
            .background(TW.sky50, in: Circle())
            .overlay { Circle().stroke(TW.zinc200, lineWidth: 1) }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: TW.space3) {
            if let attachment = message.attachment {
                if attachment.kind == .image,
                   let attachmentURL,
                   let image = UIImage(contentsOfFile: attachmentURL.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    Label(attachment.fileName, systemImage: "paperclip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TW.zinc500)
                }
            }

            if message.content.isEmpty && isStreaming {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("思考中…")
                        .font(.subheadline)
                        .foregroundStyle(TW.zinc500)
                }
            } else if message.role == .assistant {
                VStack(alignment: .leading, spacing: TW.space3) {
                    if let tool = toolResult {
                        DisclosureGroup {
                            Text(tool.body)
                                .font(.callout).foregroundStyle(TW.zinc500)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                        } label: {
                            Label(tool.title, systemImage: "wrench.and.screwdriver")
                                .font(.caption.weight(.semibold)).foregroundStyle(TW.sky600)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(TW.sky50, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if let think = thinkText {
                        DisclosureGroup {
                            Text(think)
                                .font(.callout)
                                .foregroundStyle(TW.zinc500)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                        } label: {
                            Label(isStreaming && !message.content.contains("</think>") ? "深度思考中…" : "深度思考过程", systemImage: "brain")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TW.zinc500)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(TW.zinc50, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(TW.zinc200, lineWidth: 1) }
                    }
                    ForEach(CodeBlockParser.parse(answerText)) { segment in
                        switch segment {
                        case .text(_, let text):
                            Text(text)
                                .font(.body)
                                .foregroundStyle(TW.zinc900)
                                .textSelection(.enabled)
                        case .code(let block):
                            CodeBlockView(block: block)
                        }
                    }
                    if !message.content.isEmpty && !isStreaming {
                        Button {
                            UIPasteboard.general.string = message.content
                        } label: {
                            Label("复制整条回复", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(TW.sky600)
                    }
                }
            } else {
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(TW.zinc900)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, message.role == .user ? TW.space4 : 2)
        .padding(.vertical, message.role == .user ? 11 : 2)
        .background(
            message.role == .user ? TW.zinc100 : Color.clear,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }
}
