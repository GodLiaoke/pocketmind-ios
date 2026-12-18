import Foundation

/// 工具架构（参考 DSH-GO）：注册表统一管理工具定义与授权，
/// 模型以 ```tool {"name":"...","arguments":{...}}``` 发起调用，
/// 执行结果以工具卡片折叠展示并回喂模型继续推理。
struct AgentTool: Identifiable {
let id: String
let name: String
let icon: String
let detail: String
let usage: String
}

enum ToolRegistry {
static let all: [AgentTool] = [
AgentTool(id: "web_search", name: "联网搜索", icon: "globe",
detail: "搜索最新资料并返回来源摘要",
usage: "{\"name\":\"web_search\",\"arguments\":{\"query\":\"搜索词\"}}"),
AgentTool(id: "calculator", name: "计算器", icon: "function",
detail: "精确计算数学表达式，避免模型算错",
usage: "{\"name\":\"calculator\",\"arguments\":{\"expression\":\"(12+8)*3.5\"}}"),
AgentTool(id: "datetime", name: "当前时间", icon: "clock",
detail: "获取本机当前日期与时间",
usage: "{\"name\":\"datetime\",\"arguments\":{}}"),
AgentTool(id: "device_info", name: "设备信息", icon: "iphone",
detail: "读取设备型号、运行内存与系统版本",
usage: "{\"name\":\"device_info\",\"arguments\":{}}")
]

static func isEnabled(_ id: String) -> Bool {
UserDefaults.standard.object(forKey: "tool.\(id)") as? Bool ?? true
}
static func setEnabled(_ id: String, _ enabled: Bool) {
UserDefaults.standard.set(enabled, forKey: "tool.\(id)")
}
static var enabledTools: [AgentTool] { all.filter { isEnabled($0.id)}}

static var promptDescription: String {
        guard !enabledTools.isEmpty else { return "" }
        let list = enabledTools.map { "- \($0.id)（\($0.name)）：\($0.detail)。调用格式 \($0.usage)" }.joined(separator: "\n")
        return "\n\n【可用工具】需要时输出一个 tool 代码块发起调用，格式：\n```tool\n{\"name\":\"工具名\",\"arguments\":{...}}\n```\n可用工具：\n" + list + "\n规则：一次只调用一个工具；调用后等待工具结果再继续；不需要工具时直接回答，不要输出 tool 代码块。"
    }

    struct ToolCall {
let name: String
let arguments: [String: Any]
}

static func parseCall(from text: String) -> ToolCall? {
guard let start = text.range(of: "```tool") else { return nil}
let rest = text[start.upperBound...]
guard let end = rest.range(of: "```") else { return nil}
let jsonText = String(rest[..<end.lowerBound]).trimmingCharacters(in:.whitespacesAndNewlines)
guard let data = jsonText.data(using:.utf8),
let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
let name = object["name"] as? String else { return nil}
return ToolCall(name: name, arguments: object["arguments"] as? [String: Any] ?? [:])
}

static func execute(_ call: ToolCall) async -> String {
guard isEnabled(call.name) else { return "工具 \(call.name) 未授权，已跳过。"}
switch call.name {
case "web_search":
let query = call.arguments["query"] as? String ?? ""
guard !query.isEmpty else { return "搜索词为空。"}
let results = await WebSearch.search(query)
if results.isEmpty { return "没有搜到相关结果。"}
return results.enumerated().map { "[\($0.offset + 1)] \($0.element.title)\n\($0.element.snippet)\n来源：\($0.element.url)"}.joined(separator: "\n\n")
case "calculator":
let expression = (call.arguments["expression"] as? String ?? "")
.replacingOccurrences(of: "×", with: "*")
.replacingOccurrences(of: "÷", with: "/")
guard !expression.isEmpty,
expression.allSatisfy({ "0123456789.+-*/()% ".contains($0)}) else {
return "表达式不合法。"
}
let result = NSExpression(format: expression).expressionValue(with: nil, context: nil)
return "\(expression) = \(result ?? "无法计算")"
case "datetime":
let formatter = DateFormatter()
formatter.locale = Locale(identifier: "zh_CN")
formatter.dateFormat = "yyyy年M月d日 EEEE HH:mm:ss"
return formatter.string(from: Date())
case "device_info":
return DeviceInfo.deviceSummary + "，模型预算约 \(ByteCountFormatter.string(fromByteCount: DeviceInfo.modelBudgetBytes, countStyle:.file))"
default:
return "未知工具：\(call.name)"
}
}
}
