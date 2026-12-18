import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var viewModel: ChatViewModel
    @State private var editingProfile: RemoteProfile?
    @State private var showingAddMenu = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("远程对话使用 OpenAI 兼容的 /chat/completions 接口，支持流式回复和图片附件。可连接 DeepSeek、OpenAI、OpenRouter、局域网 Ollama / llama-server，或提供 OpenAI 兼容网关的 DSH 服务。API Key 只保存在 iOS 钥匙串。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("远程服务") {
                    ForEach(viewModel.remoteProfiles) { profile in
                        Button {
                            viewModel.selectedRemoteProfileID = profile.id
                            if viewModel.currentMode == .remote {
                                viewModel.setCurrentMode(.remote)
                            }
                        } label: {
                            HStack(spacing: TW.space3) {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .foregroundStyle(TW.sky600)
                                    .frame(width: 38, height: 38)
                                    .background(TW.sky50, in: Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(profile.name)
                                        .font(.headline)
                                        .foregroundStyle(TW.zinc900)
                                    Text("\(profile.model) · \(profile.baseURL)")
                                        .font(.caption)
                                        .foregroundStyle(TW.zinc500)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if profile.id == viewModel.selectedRemoteProfileID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(TW.sky600)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.deleteProfile(profile)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                editingProfile = profile
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(TW.sky500)
                        }
                    }
                }

                Section {
                    Button {
                        viewModel.newSession(mode: .remote)
                    } label: {
                        Label("用当前远程服务新建对话", systemImage: "square.and.pencil")
                    }
                }
            }
            .navigationTitle("远程对话")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(RemoteProfile.presets) { preset in
                            Button(preset.name) {
                                viewModel.addPreset(preset)
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editingProfile) { profile in
                RemoteProfileEditor(viewModel: viewModel, profile: profile)
            }
        }
    }
}

private struct RemoteProfileEditor: View {
    @ObservedObject var viewModel: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var profile: RemoteProfile
    @State private var apiKey: String
    @State private var testMessage: String?
    @State private var isTesting = false
    @State private var availableModels: [String] = []
    @State private var modelSearch = ""
    @State private var isFetchingModels = false

    init(viewModel: ChatViewModel, profile: RemoteProfile) {
        self.viewModel = viewModel
        _profile = State(initialValue: profile)
        _apiKey = State(initialValue: viewModel.apiKey(for: profile))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务") {
                    TextField("名称", text: $profile.name)
                    TextField("Base URL", text: $profile.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("模型名称", text: $profile.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key（本地服务可留空）", text: $apiKey)
                }


                Section("快速填入本地连接") {
                    Button("口袋AI 本机服务 127.0.0.1:8080") {
                        profile.baseURL = "http://127.0.0.1:8080/v1"
                        if profile.model.isEmpty { profile.model = "local" }
                    }
                    Button("Ollama 本机 127.0.0.1:11434") {
                        profile.baseURL = "http://127.0.0.1:11434/v1"
                    }
                    Text("只填主机:端口也会自动补 /v1；填完整 /chat/completions 地址会自动修正。连接本机口袋AI时，先到设置页开启局域网端口。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("远程模型选择") {
                    Button {
                        isFetchingModels = true
                        testMessage = nil
                        Task {
                            do {
                                availableModels = try await viewModel.fetchRemoteModels(profile, apiKey: apiKey)
                                testMessage = availableModels.isEmpty ? "连接成功，但服务未返回模型列表，可手动填写模型名。" : "已获取 \(availableModels.count) 个模型，点选即可。"
                                if !availableModels.contains(profile.model), let first = availableModels.first {
                                    profile.model = first
                                }
                            } catch {
                                testMessage = "获取模型失败：\(error.localizedDescription)"
                            }
                            isFetchingModels = false
                        }
                    } label: {
                        if isFetchingModels { HStack { ProgressView(); Text("正在获取模型…") } }
                        else { Label("从服务获取模型列表", systemImage: "list.bullet.rectangle") }
                    }
                    .disabled(isFetchingModels)
                    if !availableModels.isEmpty {
                        TextField("搜索模型", text: $modelSearch)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        ForEach(availableModels.filter { modelSearch.isEmpty || $0.localizedCaseInsensitiveContains(modelSearch) }, id: \.self) { model in
                            Button {
                                profile.model = model
                            } label: {
                                HStack {
                                    Text(model).font(.footnote.monospaced()).foregroundStyle(.primary).textSelection(.enabled)
                                    Spacer()
                                    if profile.model == model { Image(systemName: "checkmark.circle.fill").foregroundStyle(TW.sky600) }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        isTesting = true
                        testMessage = nil
                        Task {
                            do {
                                testMessage = try await viewModel.testRemote(profile, apiKey: apiKey)
                            } catch {
                                testMessage = "连接失败：\(error.localizedDescription)"
                            }
                            isTesting = false
                        }
                    } label: {
                        if isTesting {
                            HStack {
                                ProgressView()
                                Text("正在测试…")
                            }
                        } else {
                            Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                    .disabled(isTesting)

                    if let testMessage {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundStyle(testMessage.hasPrefix("连接成功") ? TW.emerald500 : TW.rose500)
                    }
                }

                Section {
                    Text("DSH / 自定义网关示例：Base URL 填网关的 OpenAI 兼容地址并以 /v1 结尾，模型填网关暴露的模型名。若 DSH 只提供网页配对而没有 OpenAI 兼容接口，需要先在电脑端开启对应网关插件。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑远程服务")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        viewModel.saveProfile(profile, apiKey: apiKey)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: ChatViewModel
    @ObservedObject var localAPIServer: LocalAPIServer

    init(viewModel: ChatViewModel) {
        self.viewModel = viewModel
        self.localAPIServer = viewModel.localAPIServer
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("本地模型常驻") {
                    Toggle("启动后预加载并常驻", isOn: $viewModel.keepModelResident)
                    LabeledContent("状态", value: viewModel.modelStatusText)
                    HStack {
                        Button(viewModel.isLoadingModel ? "加载中…" : "立即预加载") { viewModel.preloadActiveModel(force: true) }
                            .disabled(viewModel.isLoadingModel)
                        Spacer()
                        Button("卸载释放内存", role: .destructive) { viewModel.unloadResidentModel() }
                            .disabled(!viewModel.isModelResident || viewModel.isGenerating)
                    }
                    Text("常驻后首句不用重新加载模型，并会预热 Metal。切到后台后 iOS 仍可能回收内存，回到 App 会自动重新预加载。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("局域网本地 API 端口") {
                    Toggle("开放端口供局域网调用", isOn: Binding(
                        get: { localAPIServer.isRunning },
                        set: { enabled in
                            if enabled { viewModel.startLocalAPIServer() } else { localAPIServer.stop() }
                        }
                    ))
                    if let ip = localAPIServer.wifiIPAddress, let endpoint = localAPIServer.wifiEndpoint {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("局域网 IP：\(ip)", systemImage: "wifi")
                                .font(.headline)
                            Text("同一 Wi-Fi 下的电脑/平板/手机，把 Base URL 填为：")
                                .font(.footnote).foregroundStyle(.secondary)
                            HStack {
                                Text(endpoint).font(.body.monospaced().weight(.semibold)).textSelection(.enabled)
                                Spacer()
                                Button("复制地址") { UIPasteboard.general.string = endpoint }
                            }
                            Text(localAPIServer.isRunning ? "服务运行中，其他设备现在即可调用。" : "服务未开启，打开上方开关后即可调用。")
                                .font(.footnote).foregroundStyle(localAPIServer.isRunning ? TW.emerald500 : .secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Label("未检测到 Wi-Fi 局域网 IP，请先连接 Wi-Fi", systemImage: "wifi.slash")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Stepper("端口 \(localAPIServer.port)", value: $localAPIServer.port, in: 1024...65535, step: 1)
                        .disabled(localAPIServer.isRunning)
                    ForEach(localAPIServer.endpointDescriptions, id: \.self) { endpoint in
                        HStack {
                            Text(endpoint).font(.footnote.monospaced()).textSelection(.enabled)
                            Spacer()
                            Button("复制") { UIPasteboard.general.string = endpoint }
                        }
                    }
                    LabeledContent("已处理请求", value: "\(localAPIServer.requestCount)")
                    LabeledContent("累计 token（估算）", value: "\(localAPIServer.totalPromptTokens + localAPIServer.totalCompletionTokens)（输入 \(localAPIServer.totalPromptTokens) / 输出 \(localAPIServer.totalCompletionTokens)）")
                    if let error = localAPIServer.lastError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    Text("OpenAI 兼容：GET /v1/models，POST /v1/chat/completions，支持 stream 流式与图片 image_url。其他设备把 Base URL 填上面的局域网地址即可；本机可用 127.0.0.1。服务开启时保持 App 前台，屏幕不会自动熄灭。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("已下载、可提供服务的模型") {
                    if viewModel.modelManager.serviceModelIDs.isEmpty {
                        Text("暂无已下载模型。先到「模型」页下载，下载完成后会自动出现在这里。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(viewModel.modelManager.serviceModelIDs, id: \.self) { modelID in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(modelID).font(.footnote.monospaced()).textSelection(.enabled)
                                if let option = viewModel.modelManager.option(forServiceModelID: modelID) {
                                    Text("\(option.name) · \(option.approximateSize)\(option.vision ? " · 多模态" : "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("复制") { UIPasteboard.general.string = modelID }
                        }
                    }
                    if !viewModel.modelManager.serviceModelIDs.isEmpty {
                        Button("复制全部模型 ID") {
                            UIPasteboard.general.string = viewModel.modelManager.serviceModelIDs.joined(separator: "\n")
                        }
                    }
                    Text("其他客户端的 model 填上面的 ID 即可，服务会自动切换到对应已下载模型。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("API Key 与 token 额度") {
                    if localAPIServer.apiKeys.isEmpty {
                        Text("当前未设置 Key，局域网内任何设备都可调用。建议新增 Key 并设置额度。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(localAPIServer.apiKeys) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("名称", text: Binding(
                                    get: { entry.name },
                                    set: { var copy = entry; copy.name = $0; localAPIServer.updateAPIKey(copy) }
                                ))
                                Toggle("", isOn: Binding(
                                    get: { entry.isEnabled },
                                    set: { var copy = entry; copy.isEnabled = $0; localAPIServer.updateAPIKey(copy) }
                                )).labelsHidden()
                            }
                            HStack {
                                Text(entry.key).font(.caption2.monospaced()).lineLimit(1).textSelection(.enabled)
                                Spacer()
                                Button("复制") { UIPasteboard.general.string = entry.key }
                                Button("换新") { localAPIServer.regenerateAPIKey(for: entry) }
                            }
                            Stepper("额度 \(entry.quotaTokens == 0 ? "不限" : "\(entry.quotaTokens) tokens")", value: Binding(
                                get: { entry.quotaTokens },
                                set: { var copy = entry; copy.quotaTokens = max(0, $0); localAPIServer.updateAPIKey(copy) }
                            ), in: 0...10_000_000, step: 10_000)
                            HStack {
                                Text("已用 \(entry.usedTokens) tokens\(entry.remainingTokens.map { " · 剩余 \($0)" } ?? "")")
                                    .font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button("清零用量") { var copy = entry; copy.usedTokens = 0; localAPIServer.updateAPIKey(copy) }
                                Button("删除", role: .destructive) { localAPIServer.deleteAPIKey(entry) }
                            }
                        }
                    }
                    Button { localAPIServer.addAPIKey() } label: {
                        Label("新增 API Key", systemImage: "key.fill")
                    }
                    Text("额度单位是 token，按输入+输出估算扣除；0 表示不限额。额度不足时接口返回 429。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("API 请求日志") {
                    if localAPIServer.logs.isEmpty {
                        Text("暂无请求。开启端口并从其他设备调用后，这里会显示时间、接口、状态、模型、Key、token 与耗时。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(localAPIServer.logs.prefix(50)) { log in
                        Text(log.summary).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    if !localAPIServer.logs.isEmpty {
                        HStack {
                            Button("复制全部日志") {
                                UIPasteboard.general.string = localAPIServer.logs.map(\.summary).joined(separator: "\n")
                            }
                            Spacer()
                            Button("清空日志", role: .destructive) { localAPIServer.clearLogs() }
                        }
                    }
                }


                Section("深度思考") {
                    Toggle("深度思考模式", isOn: $viewModel.deepThinkEnabled)
                    Text("开启后模型先在 <think> 中拆解、比较方案并自查，再给最终答案；思考过程可折叠查看，回复长度自动加倍。配合 Qwen3 Thinking、DeepSeek R1 蒸馏、DeepSeek V4 魔改等模型效果最好。聊天页输入框上方也可快速开关。")
                        .font(.caption).foregroundStyle(TW.zinc500)
                }
                Section("联网搜索") {
                    Toggle("发送前联网搜索", isOn: $viewModel.webSearchEnabled)
                    Text("开启后，每条消息会先用 DuckDuckGo/Bing 搜索最新资料（免 Key），把结果和来源一起给模型，本地和远程对话都适用。聊天页输入框上方也可快速开关。")
                        .font(.caption).foregroundStyle(TW.zinc500)
                }
                Section("模型人设") {
                    ForEach(ModelPersona.all) { persona in
                        Button { viewModel.applyPersona(persona) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: persona.icon)
                                    .foregroundStyle(TW.sky600)
                                    .frame(width: 34, height: 34)
                                    .background(TW.sky50, in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(persona.name) · \(persona.category)").foregroundStyle(.primary)
                                    Text(persona.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if viewModel.selectedPersonaID == persona.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(TW.sky600)
                                }
                            }
                        }
                    }
                    Text("工程类人设会要求模型按 ```语言 filename=路径 格式输出代码，聊天里的代码块可直接复制或保存为文件。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("系统提示词") {
                    TextEditor(text: $viewModel.systemPrompt)
                        .frame(minHeight: 110)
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
                        Slider(value: $viewModel.maxTokens, in: 128...4096, step: 128)
                    }
                }

                Section("当前会话") {
                    Button(role: .destructive) {
                        viewModel.clearCurrentChat()
                    } label: {
                        Label("清空当前会话消息", systemImage: "trash")
                    }
                    .disabled(viewModel.messages.isEmpty || viewModel.isGenerating)
                }

                Section("工具与权限") {
                    ForEach(ToolRegistry.all) { tool in
                        Toggle(isOn: Binding(
                            get: { ToolRegistry.isEnabled(tool.id) },
                            set: { ToolRegistry.setEnabled(tool.id, $0); viewModel.objectWillChange.send() }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(tool.name, systemImage: tool.icon).foregroundStyle(.primary)
                                Text(tool.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("参考 DSH-GO 的工具架构：工具注册表统一管理、按工具授权开关、调用过程在对话里折叠展示、结果回喂模型继续推理（最多 3 轮）。模型输出 ```tool 代码块时自动执行已授权工具。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("关于我们") {
                    LabeledContent("应用", value: "口袋AI PocketMind")
                    LabeledContent("作者", value: "WhyJ1ng")
                    LabeledContent("AI 协作", value: "MuseAI")
                    HStack {
                        Text("QQ")
                        Spacer()
                        Text("1844222527").foregroundStyle(.secondary).textSelection(.enabled)
                        Button("复制") { UIPasteboard.general.string = "1844222527" }
                    }
                    LabeledContent("本地推理", value: "llama.cpp + Metal")
                    NavigationLink("隐私策略") { LegalTextView(title: "隐私策略", text: LegalText.privacy) }
                    NavigationLink("使用条款") { LegalTextView(title: "使用条款", text: LegalText.terms) }
                    Text("本地模型和聊天记录保存在 App 沙盒。远程 API Key 保存在 iOS 钥匙串，不会写入会话文件。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
        }
    }
}
