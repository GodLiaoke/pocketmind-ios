import SwiftUI

struct ModelLibraryView: View {
    @ObservedObject var viewModel: ChatViewModel
    @ObservedObject var modelManager: ModelManager

    init(viewModel: ChatViewModel) {
        self.viewModel = viewModel
        self.modelManager = viewModel.modelManager
    }
    @State private var selectedCategory: ModelOption.Category = .latest
    @State private var searchText = ""
    @State private var showingImporter = false

    private var filteredModels: [ModelOption] {
        ModelOption.all.filter { option in
            let categoryMatches: Bool
            switch selectedCategory {
            case .latest:
                categoryMatches = option.category == .latest
            case .recommended:
                categoryMatches = option.tags.contains("推荐") || option.category == .recommended
            case .vision:
                categoryMatches = option.vision
            case .text:
                categoryMatches = !option.vision
            case .reasoning:
                categoryMatches = option.category == .reasoning || option.tags.contains("深度思考")
            case .code:
                categoryMatches = option.category == .code
            }
            let searchMatches = searchText.isEmpty
                || option.name.localizedCaseInsensitiveContains(searchText)
                || option.detail.localizedCaseInsensitiveContains(searchText)
                || option.tags.contains(where: { $0.localizedCaseInsensitiveContains(searchText) })
            return categoryMatches && searchMatches
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TW.space4) {
                    deviceCard
                    storageCard
                    categoryPicker
                    ForEach(filteredModels) { option in
                        modelCard(option)
                    }
                    importCard
                }
                .padding(TW.space4)
            }
            .background(TW.zinc50)
            .navigationTitle("模型下载")
            .searchable(text: $searchText, prompt: "搜索模型")
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    viewModel.importModel(from: url)
                }
            }
        }
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: TW.space3) {
            HStack(spacing: TW.space3) {
                Image(systemName: "memorychip.fill")
                    .font(.title2).foregroundStyle(TW.sky600)
                    .frame(width: 52, height: 52)
                    .background(TW.sky50, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("本机运行内存 \(DeviceInfo.physicalMemoryText)")
                        .font(.headline).foregroundStyle(TW.zinc900)
                    Text(DeviceInfo.deviceSummary)
                        .font(.caption).foregroundStyle(TW.zinc500)
                    Text("按 iOS 单 App 可用内存估算，模型预算约 \(ByteCountFormatter.string(fromByteCount: DeviceInfo.modelBudgetBytes, countStyle: .file))（含上下文缓存）")
                        .font(.caption).foregroundStyle(TW.zinc500)
                }
                Spacer()
            }
            Text("为你推荐").font(.subheadline.weight(.bold)).foregroundStyle(TW.zinc900)
            ForEach(DeviceInfo.recommended) { option in
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(TW.sky600).font(.caption)
                    Text(option.name).font(.subheadline.weight(.semibold)).foregroundStyle(TW.zinc900)
                    Text(option.approximateSize).font(.caption).foregroundStyle(TW.zinc500)
                    Spacer()
                    Text(DeviceInfo.fit(for: option).rawValue)
                        .font(.caption2.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(TW.emerald500, in: Capsule())
                }
            }
        }
        .padding(TW.space4)
        .twCard()
    }

    private var storageCard: some View {
        HStack(spacing: TW.space4) {
            Image(systemName: "internaldrive.fill")
                .font(.title2)
                .foregroundStyle(TW.sky600)
                .frame(width: 52, height: 52)
                .background(TW.sky50, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("本地模型库")
                    .font(.headline)
                    .foregroundStyle(TW.zinc900)
                Text("已下载 \(ByteCountFormatter.string(fromByteCount: modelManager.totalDownloadedBytes, countStyle: .file)) · 当前：\(modelManager.activeModelDisplayName)")
                    .font(.caption)
                    .foregroundStyle(TW.zinc500)
            }
            Spacer()
        }
        .padding(TW.space4)
        .twCard()
    }

    private var categoryPicker: some View {
        Picker("分类", selection: $selectedCategory) {
            ForEach(ModelOption.Category.allCases, id: \.self) { category in
                Text(category.rawValue).tag(category)
            }
        }
        .pickerStyle(.segmented)
    }

    private func modelCard(_ option: ModelOption) -> some View {
        let manager = modelManager
        let state = manager.state(for: option)
        let downloaded = manager.isDownloaded(option)
        let selected = manager.selectedModelID == option.id && manager.importedModelName == nil

        return VStack(alignment: .leading, spacing: TW.space3) {
            HStack(alignment: .top, spacing: TW.space3) {
                Image(systemName: option.vision ? "photo.on.rectangle.angled" : "cpu")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(TW.sky600)
                    .frame(width: 50, height: 50)
                    .background(TW.sky50, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(option.name)
                            .font(.headline)
                            .foregroundStyle(TW.zinc900)
                        if selected {
                            Text("使用中")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(TW.sky600, in: Capsule())
                        }
                    }
                    Text(option.detail)
                        .font(.subheadline)
                        .foregroundStyle(TW.zinc500)
                    HStack(spacing: 6) {
                        Text(DeviceInfo.fit(for: option).rawValue)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(DeviceInfo.fit(for: option) == .smooth ? TW.emerald500 : (DeviceInfo.fit(for: option) == .ok ? TW.sky600 : TW.rose500), in: Capsule())
                        ForEach(option.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TW.sky600)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(TW.sky50, in: Capsule())
                        }
                    }
                }
                Spacer()
            }

            HStack {
                Label(option.approximateSize, systemImage: "arrow.down.circle")
                Spacer()
                Label(option.sourceName, systemImage: "network")
                Spacer()
                Label(option.memoryNote, systemImage: "memorychip")
                if option.vision {
                    Spacer()
                    Label("含 mmproj", systemImage: "photo")
                }
            }
            .font(.caption)
            .foregroundStyle(TW.zinc500)

            if state.status == .downloading || state.status == .paused || state.progress > 0 && !downloaded {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: state.progress)
                        .tint(TW.sky500)
                        .animation(.linear(duration: 0.15), value: state.progress)
                    HStack {
                        Text("\(Int(state.progress * 100))% · \(ByteCountFormatter.string(fromByteCount: state.downloadedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: state.totalBytes, countStyle: .file))")
                        Spacer()
                        if state.speedBytesPerSecond > 0 {
                            Text("\(ByteCountFormatter.string(fromByteCount: Int64(state.speedBytesPerSecond), countStyle: .file))/s")
                        }
                        if let eta = state.etaSeconds {
                            Text("剩余约 \(eta < 60 ? "\(Int(eta))秒" : "\(Int(eta / 60))分钟")")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(TW.zinc500)
                    if !state.currentFileName.isEmpty {
                        Text((state.sourceName.isEmpty ? "" : state.sourceName + " · ") + state.currentFileName)
                            .font(.caption2)
                            .foregroundStyle(TW.zinc400)
                            .lineLimit(1)
                    }
                }
            }

            if case .failed(let message) = state.status {
                Text("下载失败：\(message)")
                    .font(.caption)
                    .foregroundStyle(TW.rose500)
            }

            HStack(spacing: TW.space3) {
                if downloaded {
                    Button {
                        viewModel.selectModel(option)
                    } label: {
                        Label(selected ? "正在使用" : "使用此模型", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.sky600)
                    .disabled(selected)

                    Button(role: .destructive) {
                        manager.delete(option)
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 42)
                    }
                    .buttonStyle(.glass)
                } else if state.status == .downloading {
                    Button {
                        manager.pauseDownload(option)
                    } label: {
                        Label("暂停", systemImage: "pause.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.sky600)

                    Button(role: .destructive) {
                        manager.cancelDownload(option)
                    } label: {
                        Label("取消", systemImage: "xmark")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glass)
                } else {
                    Button {
                        viewModel.downloadModel(option)
                    } label: {
                        Label(state.status == .paused ? "继续下载" : "下载", systemImage: "arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TW.sky600)

                    if state.progress > 0 {
                        Button(role: .destructive) {
                            manager.delete(option)
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 44, height: 42)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
        }
        .padding(TW.space4)
        .twCard()
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: TW.space3) {
            Label("导入自定义 GGUF", systemImage: "folder.fill")
                .font(.headline)
                .foregroundStyle(TW.zinc900)
            Text("可导入自己下载的文本 GGUF。视觉模型需要匹配的 mmproj，建议直接使用上方多模态模型一键下载。")
                .font(.subheadline)
                .foregroundStyle(TW.zinc500)
            if let imported = modelManager.importedModelName {
                Text("当前导入：\(imported)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TW.emerald500)
                    .lineLimit(1)
            }
            Button {
                showingImporter = true
            } label: {
                Label("从文件导入", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.glass)
        }
        .padding(TW.space4)
        .twCard()
    }
}
