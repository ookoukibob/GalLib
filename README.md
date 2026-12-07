# GalLib

原生 macOS Galgame 客户端。当前优先验证 KiriKiri / XP3 游戏。

GalLib 是客户端，不是游戏引擎：

- 管理本地游戏库和启动配置
- 选择、启动和停止独立 KiriKiri 运行时
- 保存运行日志与兼容性记录
- 不重写 TJS2、KAG 或 XP3，不维护私有引擎 fork

## 当前状态

早期开发阶段。已经有基础 SwiftUI 界面、游戏目录导入、运行时路径配置和独立进程启动管理。

当前首选运行时是 Wamsoft 维护的跨平台 KiriKiri Z SDL3 构建（固定到公开 release commit）。它是 KiriKiri Z 的跨平台派生版，不是未经修改的原始上游。本机已完成 arm64 构建、上游 Gallery Demo 的 `-demotest` 验证，并将运行时内置进 `dist/GalLib.app`；GitHub Actions 的实际运行结果请以 Actions 页面为准，工作流定义本身不代表已通过。

尚未完成真实商业游戏的兼容性测试，因此目前不宣称任何具体游戏可运行。本地产物仅 ad-hoc 签名，未使用 Developer ID，也未公证，不具备正常 Gatekeeper 分发条件。

## 技术栈

- macOS UI：SwiftUI
- 客户端：Swift
- Runtime：KiriKiri Z SDL3 desktop build
- Integration：独立进程，通过命令行项目路径启动
- Build probe：`.github/workflows/runtime-probe.yml`

## 开发

需要 macOS 14+ 与 Swift 5.9+。

```sh
swift build
swift run
```

在装有完整 Xcode 的机器上这是标准路径。本机只有 Command Line Tools，macOS 27.2 SDK 将 SwiftUI `@State` 声明为需要 Xcode 宏插件 `SwiftUIMacros` 的 external macro，默认 SDK 下会编译失败；这只影响本机环境，不代表项目或 CI 的配置要求。本机临时构建使用（不作为长期标准）：

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  swift build --disable-sandbox
```

运行时构建步骤、固定依赖版本与验证结果见 `docs/local-build-report.md`。

Windows 专属插件（`win32dialog`、`windowEx`、`layerExDraw` 等）在当前 SDL 变体中
不参与构建，这是上游 umbrella 的既有门控，不是本机环境问题。缺口清单、`win32dialog`
的触发路径与可移植性评估见 `docs/windows-plugin-compat-audit.md`。

## 原则

1. 使用可追溯的公开发行快照，不跟随浮动开发分支。
2. 客户端与运行时分离，运行时可独立替换和诊断。
3. 兼容性结论必须来自真实游戏测试。
4. 不绕过 DRM，不分发未经授权的游戏内容。

## License

GalLib license 尚未决定。第三方运行时与插件的许可分别核对。
