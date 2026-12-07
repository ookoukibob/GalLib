# GalLib

原生 macOS Galgame 客户端。当前优先验证 KiriKiri / XP3 游戏。

GalLib 是客户端，不是游戏引擎：

- 管理本地游戏库和启动配置
- 选择、启动和停止独立 KiriKiri 运行时
- 保存运行日志与兼容性记录
- 不重写 TJS2、KAG 或 XP3，不维护私有引擎 fork

## 当前状态

早期开发阶段。已经有基础 SwiftUI 界面、游戏目录导入、运行时路径配置和独立进程启动管理。

当前首选运行时是 Wamsoft 维护的跨平台 KiriKiri Z SDL3 构建（固定到公开 release commit）。它是 KiriKiri Z 的跨平台派生版，不是未经修改的原始上游。其 macOS ARM64 构建正在通过 GitHub Actions 验证。

尚未完成真实商业游戏的兼容性测试，因此目前不宣称任何具体游戏可运行。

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

## 原则

1. 使用可追溯的公开发行快照，不跟随浮动开发分支。
2. 客户端与运行时分离，运行时可独立替换和诊断。
3. 兼容性结论必须来自真实游戏测试。
4. 不绕过 DRM，不分发未经授权的游戏内容。

## License

GalLib license 尚未决定。第三方运行时与插件的许可分别核对。
