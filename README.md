# PocketMind — iPhone 本地 AI 聊天 App

一个原生 SwiftUI iOS App：白色 Tailwind 风格主题 + Apple iOS 26 Liquid Glass 原生组件，模型通过 llama.cpp + Metal 在 iPhone 本机离线推理。

## 功能

- 白色主题 UI：Tailwind zinc / sky 配色、圆角卡片、柔和阴影（`App/DesignSystem.swift` 中的设计令牌）。
- 原生液态玻璃：`GlassEffectContainer`、`.glassEffect`、`.buttonStyle(.glass)` / `.glassProminent`（需要 iOS 26）。
- 本地推理：llama.cpp 官方 XCFramework（b11887），Metal 全层卸载，上下文 4096。
- 模型下载：内置 Qwen3 4B Instruct Q4_K_M（约 2.5GB，推荐 iPhone 17 8GB）与 Qwen3 1.7B Q8_0（约 1.8GB，速度优先），也可导入自己的 GGUF。
- 流式输出、停止生成、对话历史本地保存、系统提示词与温度设置。

## GitHub 编译（无需 Mac）

仓库已包含 `.github/workflows/ios.yml`：推送到 `main` 或手动运行 workflow 后，GitHub 的 macOS runner 会：

1. 安装 XcodeGen 并由 `project.yml` 生成 Xcode 工程；
2. 用 `xcodebuild` 编译 Release 版（关闭签名）；
3. 打包为未签名 `PocketMind-unsigned.ipa` 并上传为 Actions artifact（保留 30 天）。

在仓库的 **Actions → Build iOS IPA → 最新一次运行 → Artifacts** 下载 IPA。

## 安装到 iPhone

未签名 IPA 不能直接安装，需要用自己的 Apple ID 签名后侧载，例如 AltStore / SideStore / Sideloadly。免费 Apple ID 签名通常 7 天过期，需要定期刷新；付费开发者账号可走 TestFlight。

Bundle ID 默认为 `com.jing.pocketmind`，如与已有 App 冲突，改 `project.yml` 里的 `PRODUCT_BUNDLE_IDENTIFIER` 后重新编译。

## 本地开发（有 Mac 时）

```bash
brew install xcodegen
xcodegen generate
open PocketMind.xcodeproj
```

注意：llama.cpp 官方 XCFramework 没有 iOS 模拟器切片，请用真机运行；GitHub 编译目标也是真机（generic/platform=iOS）。

## 首次使用

1. 打开 App，点「下载模型」（建议 Wi-Fi + 充电，约 2.5GB）。
2. 下载完成后直接聊天；之后可开飞行模式验证完全离线。
3. 顶部 CPU 图标可切换模型或导入 GGUF；滑杆图标可改系统提示词和温度。

## 说明

- 模型文件不打包进 App，首次启动按需下载到 App 沙盒 `Documents/Models`。
- 已申请 increased-memory-limit entitlement；侧载签名时部分工具可能剥离 entitlement，若 4B 模型闪退，请换 1.7B 模型。
- Qwen3 模型遵循 Apache-2.0；llama.cpp 为 MIT 许可。
