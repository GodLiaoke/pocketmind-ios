import Foundation
import UIKit

/// 读取本机硬件信息，用于按运行内存推荐模型。
enum DeviceInfo {
    /// 物理运行内存（字节），如 iPhone 17 为 8GB。
    static var physicalMemoryBytes: UInt64 { ProcessInfo.processInfo.physicalMemory }
    static var physicalMemoryGB: Double { Double(physicalMemoryBytes) / 1_073_741_824 }
    static var physicalMemoryText: String {
        let gb = physicalMemoryGB
        return gb >= 1 ? String(format: "%.0f GB", gb.rounded()) : ByteCountFormatter.string(fromByteCount: Int64(physicalMemoryBytes), countStyle: .memory)
    }

    /// 设备型号标识，如 iPhone18,3。
    static var modelIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { result, element in
            if let value = element.value as? Int8, value != 0 {
                result.append(Character(UnicodeScalar(UInt8(value))))
            }
        }
    }

    static var deviceSummary: String {
        "\(UIDevice.current.model)（\(modelIdentifier)）· 运行内存 \(physicalMemoryText) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }

    /// iOS 单 App 可用内存大致为物理内存的 55%~65%，按 58% 估算模型+KV 缓存预算。
    static var modelBudgetBytes: Int64 { Int64(Double(physicalMemoryBytes) * 0.58) }

    enum Fit: String {
        case smooth = "流畅推荐"
        case ok = "可运行"
        case tight = "内存紧张"
        case tooBig = "超出内存"
    }

    static func fit(for option: ModelOption) -> Fit {
        let ratio = Double(option.totalSizeBytes) / Double(modelBudgetBytes)
        if ratio <= 0.55 { return .smooth }
        if ratio <= 0.85 { return .ok }
        if ratio <= 1.05 { return .tight }
        return .tooBig
    }

    /// 按本机内存挑最合适的几个：优先最新/代码/推荐标签且流畅可运行的。
    static var recommended: [ModelOption] {
        ModelOption.all
            .filter { fit(for: $0) == .smooth || fit(for: $0) == .ok }
            .sorted { score($0) > score($1) }
            .prefix(4)
            .map { $0 }
    }

    private static func score(_ option: ModelOption) -> Int {
        var value = 0
        if option.category == .latest { value += 40 }
        if option.category == .code { value += 25 }
        if option.tags.contains("推荐") { value += 20 }
        if option.tags.contains("深度思考") { value += 15 }
        if fit(for: option) == .smooth { value += 10 }
        value += min(15, Int(option.totalSizeBytes / 300_000_000))
        return value
    }
}
