import Foundation

struct WebSearchResult {
    let title: String
    let url: String
    let snippet: String
}

enum WebSearch {
    /// 免 Key 联网搜索：DuckDuckGo HTML 优先，失败自动切 Bing。
    static func search(_ query: String, limit: Int = 5) async -> [WebSearchResult] {
        let ddg = await fetchDuckDuckGo(query, limit: limit)
        if !ddg.isEmpty { return ddg }
        return await fetchBing(query, limit: limit)
    }

    static func contextText(query: String, results: [WebSearchResult]) -> String {
        guard !results.isEmpty else { return "" }
        var lines = ["以下是刚刚联网搜索「\(query)」得到的最新资料，请优先依据这些资料回答，并在相关结论后标注来源编号如 [1]。资料不足时明确说明，不要编造。"]
        for (index, result) in results.enumerated() {
            lines.append("[\(index + 1)] \(result.title)\n\(result.snippet)\n来源：\(result.url)")
        }
        return lines.joined(separator: "\n\n")
    }

    private static func fetchDuckDuckGo(_ query: String, limit: Int) async -> [WebSearchResult] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://html.duckduckgo.com/html/?q=\(encoded)") else { return [] }
        guard let html = await fetchHTML(url) else { return [] }
        let titles = matches(in: html, pattern: #"class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#)
        let snippets = matches(in: html, pattern: #"class="result__snippet"[^>]*>(.*?)</a>"#)
        var results: [WebSearchResult] = []
        for (index, match) in titles.enumerated() where results.count < limit {
            let snippet = index < snippets.count ? clean(snippets[index][1]) : ""
            results.append(WebSearchResult(title: clean(match[2]), url: decodeDDGURL(match[1]), snippet: snippet))
        }
        return results.filter { !$0.title.isEmpty }
    }

    private static func fetchBing(_ query: String, limit: Int) async -> [WebSearchResult] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.bing.com/search?q=\(encoded)&count=8") else { return [] }
        guard let html = await fetchHTML(url) else { return [] }
        let items = matches(in: html, pattern: #"<li class="b_algo"[^>]*>(.*?)</li>"#)
        var results: [WebSearchResult] = []
        for item in items where results.count < limit {
            let block = item[1]
            guard let link = matches(in: block, pattern: #"<h2[^>]*>\s*<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#).first else { continue }
            let snippet = matches(in: block, pattern: #"<p[^>]*>(.*?)</p>"#).first.map { clean($0[1]) } ?? ""
            results.append(WebSearchResult(title: clean(link[2]), url: link[1], snippet: snippet))
        }
        return results.filter { !$0.title.isEmpty }
    }

    private static func fetchHTML(_ url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func matches(in text: String, pattern: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { match in
            (0..<match.numberOfRanges).map { index in
                guard let r = Range(match.range(at: index), in: text) else { return "" }
                return String(text[r])
            }
        }
    }

    private static func clean(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "]
        for (key, value) in entities { text = text.replacingOccurrences(of: key, with: value) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeDDGURL(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "&amp;", with: "&")
        if let components = URLComponents(string: cleaned.hasPrefix("//") ? "https:" + cleaned : cleaned),
           let uddg = components.queryItems?.first(where: { $0.name == "uddg" })?.value {
            return uddg
        }
        return cleaned
    }
}
