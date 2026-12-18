import SwiftUI
import UIKit

struct ParsedCodeBlock: Identifiable {
    var id: Int
    var language: String
    var fileName: String
    var code: String
}

enum MessageSegment: Identifiable {
    case text(Int, String)
    case code(ParsedCodeBlock)
    var id: Int {
        switch self {
        case .text(let id, _): return id
        case .code(let block): return block.id
        }
    }
}

enum CodeBlockParser {
    static func parse(_ content: String) -> [MessageSegment] {
        var segments: [MessageSegment] = []
        var nextID = 0
        var remaining = content[...]
        while let fence = remaining.range(of: "```") {
            let before = String(remaining[..<fence.lowerBound])
            if !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments.append(.text(nextID, before.trimmingCharacters(in: .whitespacesAndNewlines)))
                nextID += 1
            }
            let afterFence = remaining[fence.upperBound...]
            guard let lineEnd = afterFence.firstIndex(of: "\n") else {
                segments.append(.text(nextID, String(remaining[fence.lowerBound...])))
                return segments
            }
            let header = String(afterFence[..<lineEnd]).trimmingCharacters(in: .whitespaces)
            let bodyStart = afterFence.index(after: lineEnd)
            let body = afterFence[bodyStart...]
            let closing = body.range(of: "\n```")
            let code: String
            if let closing {
                code = String(body[..<closing.lowerBound])
                remaining = body[closing.upperBound...]
                if remaining.hasPrefix("\n") { remaining = remaining.dropFirst() }
            } else {
                // 流式输出未闭合时也先按代码块展示。
                code = String(body)
                remaining = ""
            }
            let (language, fileName) = parseHeader(header, code: code)
            segments.append(.code(ParsedCodeBlock(id: nextID, language: language, fileName: fileName, code: code)))
            nextID += 1
            if closing == nil { break }
        }
        let tail = String(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { segments.append(.text(nextID, tail)) }
        if segments.isEmpty && !content.isEmpty { segments.append(.text(0, content)) }
        return segments
    }

    private static func parseHeader(_ header: String, code: String) -> (String, String) {
        var language = "text"
        var fileName: String?
        for part in header.split(separator: " ") {
            let token = String(part)
            if token.hasPrefix("filename=") {
                fileName = String(token.dropFirst("filename=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            } else if token.contains(".") && !token.contains("=") {
                fileName = token
            } else if language == "text" {
                language = token.lowercased()
            }
        }
        if fileName == nil {
            // 兼容首行注释写文件名的输出，如 // App/ContentView.swift
            if let first = code.split(separator: "\n").first {
                let line = first.trimmingCharacters(in: .whitespaces)
                for prefix in ["//", "#", "<!--"] where line.hasPrefix(prefix) {
                    let candidate = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                    if candidate.contains("."), !candidate.contains(" ") {
                        fileName = candidate.replacingOccurrences(of: "-->", with: "")
                    }
                }
            }
        }
        let ext = extensionForLanguage(language)
        let safeName = (fileName?.split(separator: "/").last.map(String.init) ?? "code.\(ext)")
            .replacingOccurrences(of: "/", with: "-")
        return (language, safeName.isEmpty ? "code.\(ext)" : safeName)
    }

    private static func extensionForLanguage(_ language: String) -> String {
        switch language {
        case "swift": return "swift"
        case "python", "py": return "py"
        case "javascript", "js": return "js"
        case "typescript", "ts": return "ts"
        case "html": return "html"
        case "css": return "css"
        case "json": return "json"
        case "bash", "sh", "shell", "zsh": return "sh"
        case "kotlin", "kt": return "kt"
        case "java": return "java"
        case "go": return "go"
        case "rust", "rs": return "rs"
        case "c": return "c"
        case "cpp", "c++": return "cpp"
        case "sql": return "sql"
        case "yaml", "yml": return "yml"
        case "markdown", "md": return "md"
        default: return "txt"
        }
    }
}

struct CodeBlockView: View {
    let block: ParsedCodeBlock
    @State private var copied = false
    @State private var shareURL: URL?
    @State private var showingShare = false
    @State private var savedMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                VStack(alignment: .leading, spacing: 1) {
                    Text(block.fileName).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(block.language).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    UIPasteboard.general.string = block.code
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                Button {
                    saveAndShare()
                } label: {
                    Label("存文件", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(TW.zinc100)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(block.code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(TW.zinc900)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(red: 0.98, green: 0.98, blue: 0.99))

            if let savedMessage {
                Text(savedMessage)
                    .font(.caption2)
                    .foregroundStyle(TW.emerald500)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(TW.zinc200, lineWidth: 1) }
        .sheet(isPresented: $showingShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    private func saveAndShare() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("CodeExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(block.fileName)
        do {
            try block.code.write(to: url, atomically: true, encoding: .utf8)
            shareURL = url
            savedMessage = "已保存到 App 文件 CodeExports/\(block.fileName)"
            showingShare = true
        } catch {
            savedMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
