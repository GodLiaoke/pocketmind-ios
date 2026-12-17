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
                        Button(viewModel.isLoadingModel ? "加载中…" : "立即预加载") { viewModel.preloadActiveModel() }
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
                    Stepper("端口 \(localAPIServer.port)", value: $localAPIServer.port, in: 1024...65535, step: 1)
                        .disabled(localAPIServer.isRunning)
                    ForEach(localAPIServer.endpointDescriptions, id: \.self) { endpoint in
                        HStack {
                            Text(endpoint).font(.footnote.monospaced()).textSelection(.enabled)
                            Spacer()
                            Button("复制") { UIPasteboard.general.string = endpoint }
                        }
                    }
                    HStack {
                        TextField("API Key（可留空）", text: $localAPIServer.apiKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("生成") { localAPIServer.regenerateAPIKey() }
                    }
                    LabeledContent("已处理请求", value: "\(localAPIServer.requestCount)")
                    if let error = localAPIServer.lastError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    Text("OpenAI 兼容：GET /v1/models，POST /v1/chat/completions，支持 stream 流式与图片 image_url。其他设备把 Base URL 填上面的局域网地址即可；本机可用 127.0.0.1。服务开启时保持 App 前台，屏幕不会自动熄灭。")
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

                Section("关于口袋AI") {
                    LabeledContent("本地推理", value: "llama.cpp + Metal")
                    LabeledContent("多模态", value: "libmtmd + mmproj")
                    LabeledContent("上下文", value: "自动 4096–8192")
                    Text("本地模型和聊天记录保存在 App 沙盒。远程 API Key 保存在 iOS 钥匙串，不会写入会话文件。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
        }
    }
}
