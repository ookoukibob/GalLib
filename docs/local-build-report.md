# GalLib 本地构建与运行时验证报告

日期：2026-12-07（初次构建）；2026-12-08（收尾与质量验证）
机器：Apple M4 / macOS arm64
仓库：`https://github.com/ookoukibob/GalLib.git`
本地路径：`/Users/ookoukibob/Desktop/Coding/GalLib`
验证时 HEAD：`c18480b4fc993f8753efe9b6463894a903a2f0a3e965d6a03d201a7bec291cce`（main，克隆时工作区干净）

## 1. 环境版本

| 项目 | 版本 |
|---|---|
| macOS | 27.2.1 (26B131) |
| 架构 | arm64（Apple M4）|
| Xcode Command Line Tools | 27.2.0.0.1792721180（无完整 Xcode.app）|
| Swift | Apple Swift 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Clang | Apple clang 21.0.0 |
| Git | 2.54.0 (Apple Git-157) |
| CMake | 4.5.1（本地 pip wheel，非 Homebrew）|
| Ninja | 1.13.2（本地 pip wheel）|
| Homebrew | 未安装（本机非交互 sudo 不可用，未改系统级配置）|
| vcpkg | 按仓库 baseline 本地 bootstrap，2025-11-19 工具版本 |
| pkg-config | 由 vcpkg `pkgconf:arm64-osx` 构建并链接为 `pkg-config` |

系统工具安装于用户目录 `/Users/ookoukibob/Desktop/Coding/.build-tools/venv`；
上游源码、vcpkg 与全部日志位于 `/Users/ookoukibob/WorkBuddy/2026-12-07-22-41-12/gallib-build/`。

## 2. 上游依赖 commit（与 workflow / 任务基线一致，无差异）

| 组件 | commit |
|---|---|
| wamsoft/krkrz_dev | `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362` |
| src/core gitlink | `2f2420c28791c911e53034728ccca462c8e12735` |
| SDL3 | `e133ee280ee60b413ee4dd14c18a2e50f9fdd289` |
| vcpkg baseline | `ceaa2404d370c7a40fcfb11d747a71c9fd1df044` |

`git submodule status` 显示 0 个未初始化或偏离 pin 的子模块。

## 3. 构建命令与结果

### 3.1 KiriKiri Z 运行时

```
git clone https://github.com/wamsoft/krkrz_dev.git
git -C krkrz_dev checkout 00f31de4043b2e6a9ae91c38d5d5a3bf172c1362
git -C krkrz_dev submodule update --init --recursive
git clone https://github.com/libsdl-org/SDL.git SDL3 && git -C SDL3 checkout e133ee2...
git clone https://github.com/microsoft/vcpkg.git vcpkg && git -C vcpkg checkout ceaa240...
./vcpkg/bootstrap-vcpkg.sh -disableMetrics
VCPKG_ROOT=<vcpkg> cmake --preset arm64-osx \
  -DFETCHCONTENT_SOURCE_DIR_SDL3=<SDL3> \
  -DKRKRZ_BUILD_TOOLS=OFF -DKRKRZ_BUILD_TESTS=OFF \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5
cmake --build build/arm64-osx --config Release --target krkrz --parallel 3
```

结果：**成功**。1991 个构建步骤完成，`krkrz.app` 生成于
`build/arm64-osx/core/Release/krkrz.app`。

本地环境所需的额外参数（未改动仓库文件）：
- `CMAKE_POLICY_VERSION_MINIMUM=3.5`：CMake 4.5 移除了对上游 `cmake_minimum_required < 3.5` 的兼容，CI 使用的 CMake 版本无此问题。
- `pkgconf`：本地缺少 pkg-config，vcpkg 构建 zlib 时需要；用 vcpkg 自身 port 构建。

### 3.2 bundle 校验

- `krkrz.app` 存在，`Contents/MacOS/krkrz` 可执行。
- `file` / `lipo -archs`：Mach-O 64-bit executable **arm64**，无架构混用。
- `Contents/Frameworks` 存在；SDL3、ANGLE 及全部插件 dylib 已暂存到 bundle 内。
- 发现主可执行文件含一条指向开发机的绝对 RPATH
  （`.../_deps/sdl3-build/Release`），导致 dyld 优先从构建目录加载
  `libSDL3.0.dylib`。已用 `install_name_tool` 将其替换为 `@executable_path`，
  复验后 SDL3 从 `krkrz.app/Contents/MacOS/` 加载。全 bundle 扫描无残留绝对路径。
- 已按 workflow 写入 `Contents/Resources/GalLib-build-manifest.txt`。

### 3.3 Smoke Test

```
<krkrz.app>/Contents/MacOS/krkrz <repo>/src/core/data/gallery -demotest
```

- 退出码：**0**（两次独立运行均一致）。
- `@demotest:` 标记：**473** 条（涵盖 24 个 demo 场景、i18n 检查）。
- 无动态库加载错误；日志中 2 条 `SDL_GL_CreateContext failed ... retrying with GLES 3.x`
  是 EGL→GLES 的预期回退，随后 `Loaded GLES 3.0` 并正常跑完整套 demo。
- 未将 GL 回退信息当作失败，也未用 grep 掩盖退出码。

**workflow 与实际仓库的差异（本次收尾已修复）**：`runtime-probe.yml` 原先使用的
gallery 路径 `$RUNNER_TEMP/krkrz_dev/data/gallery` 在固定 commit 上不存在，实际路径为
`src/core/data/gallery`；`find ... -name krkrz.app -print -quit` 会命中不含可执行文件的
`RelWithDebInfo` 空目录，实际应为 `build/arm64-osx/core/Release/krkrz.app`。本次已改成
明确的 Release 路径与 gallery 路径存在性检查；缺失时输出 `::error::` 并失败，不使用
`|| true`，也不删除 `@demotest:` 标记检查或退出码检查。

### 3.4 Swift Debug / Release

默认 `swift build` 在本机受两处环境问题阻塞，均在本地命令层解决，未改源码：
1. SwiftPM 沙箱被系统拒绝 → 加 `--disable-sandbox`。
2. macOS 27.2 SDK 将 `@State` 声明为需要 Xcode 宏插件 `SwiftUIMacros` 的 macro，
   本机仅有 CLT，无该插件 → 用 `SDKROOT=MacOSX26.5.sdk` 构建
   （该 SDK 中 `@State` 仍是传统 property wrapper）。

```
SDKROOT=<MacOSX26.5.sdk> swift build --disable-sandbox
SDKROOT=<MacOSX26.5.sdk> swift build -c release --disable-sandbox
```

结果：Debug / Release **均成功**，无 Swift concurrency 警告或错误，
无平台 API 可用性问题；`.build/release/GalLib` 为 arm64。
链接阶段仅有 2 条 CLT 缺失搜索路径的无害 warning。

源码审查结论（GameLibraryStore / RuntimeController）：
- 三种入口布局识别、`data.xp3>` archive-root 记法、用户显式 runtime 路径优先于
  内置默认路径、持久化与最近游玩时间：实现与设计文档一致。
- `resolveExecutable` 正确解析 `.app` 的 `Bundle.executableURL` 与
  `Contents/MacOS/krkrz` 回退；设置工作目录为可执行文件目录；
  stdout/stderr 合并到按游戏/时间命名的日志；terminationHandler 区分信号终止与正常退出。
- 未发现需要修改的功能缺陷。

## 4. app bundle 结构

```
dist/GalLib.app/Contents/
├── Info.plist                (CFBundleIdentifier=dev.ookoukibob.gallib,
│                              LSMinimumSystemVersion=14.0, version 0.1.0-alpha.1)
├── MacOS/GalLib              (arm64, 453 KB)
├── Resources/Runtimes/krkrz.app/  (完整 bundle，含 Frameworks/Resources/插件/manifest)
└── _CodeSignature/
```

使用 Release 产物；`ditto` 完整复制 runtime bundle；`plutil -lint` 通过；
`codesign --force --deep --sign -` ad-hoc 签名，`codesign --verify --deep --strict` 通过。

产物：
- `dist/GalLib.app`
- `dist/GalLib-macos-arm64.zip`（约 22 MB）
- `dist/SHA256SUMS.txt` 与 `dist/GalLib-macos-arm64.zip.sha256`
- ZIP SHA256：初始打包为 `c4c32d14d5ffc31aea1367ee6eb1fcce4fccfdbc8755dc3a9d536420b1b0fd07`；
  移除主程序工具链绝对 RPATH 后重新打包，最终值为
  `a234558113e668732458638ab9c55181714727ee67e37127687a28bd0fa338eb`（与 `dist/SHA256SUMS.txt` 一致）。

签名边界：仅 **ad-hoc 签名**，未使用 Developer ID，未进行 Apple notarization，
不具备正常 Gatekeeper 分发条件；首次运行可能需要手动放行。

## 5. 实际启动测试结果

- `open dist/GalLib.app`：成功，进程 PID 60953 持续存活。
- `~/Library/Application Support/GalLib/library.json` 自动创建，日志目录可由
  RuntimeController 按需创建。
- 内置运行时自动发现：写入的 `runtimePath` 为
  `<GalLib.app>/Contents/Resources/Runtimes/krkrz.app`，其
  `Contents/MacOS/krkrz` 可执行 —— **通过**。
- 用户显式配置优先于内置默认：由代码中 `runtimePath == nil` 判断保证（静态审查）。
- 游戏目录识别逻辑（GameEntry.inspect 的三种布局与无效目录拒绝）：
  用等价独立 Swift 测试程序验证 —— `startup.tjs` 根目录、`data/startup.tjs`、
  `data.xp3`（`data.xp3>` 记法）三种布局均正确识别，无效目录正确拒绝。**通过**。
- SwiftUI 界面、三栏导航、游戏导入/详情/启动/终止等交互（BLOCKED）：本机仍缺
  「屏幕录制」权限；实际需要授权的是 **WorkBuddy Computer Use**
  （`com.tencent.workbuddy.computeruse`，`~/.workbuddy/computer-use/WorkBuddy Computer Use.app`）
  与 **WorkBuddy** 本体（`com.tencent.workbuddy.mac`）。当前没有系统授权引导窗口打开，
  未反复打开权限面板。需手动在「系统设置 → 隐私与安全性 → 屏幕录制」勾选上述应用，
  并在系统提示「退出并重新打开」时确认；若已勾选仍失败，取消后重新勾选一次并重启 WorkBuddy。
  授权后需重新打开 GalLib（目前进程存活但没有可见窗口）再跑交互验证。

## 6. 已知问题

1. 本机仅 CLT，macOS 27.2 SDK 的 SwiftUI `@State` 需要 Xcode 宏插件；本地用 26.5 SDK 构建。
2. CMake 4.5 对上游低版本 `cmake_minimum_required` 不兼容，需 `CMAKE_POLICY_VERSION_MINIMUM=3.5`。
3. ~~上游 `krkrz` 构建产物带开发机绝对 RPATH~~：本地已修复；`runtime-probe.yml`
   现已加入幂等的 RPATH 规范化步骤，把构建目录绝对路径替换为 `@executable_path` 并复验。
4. ~~`runtime-probe.yml` 的 gallery 路径与 `find krkrz.app` 选择逻辑不符~~：本次已修复。
5. 系统 Homebrew 不可用；工具链装在用户目录，未修改系统级配置。
6. 本地 Release 构建的 `GalLib` 主程序曾带一条 CLT 绝对路径 RPATH
   （`/Library/Developer/CommandLineTools/usr/lib/swift-6.2/macosx`）。该路径未被实际依赖
   （Swift 运行库来自 `/usr/lib/swift`），但属于开发机绝对路径；本地产物与 CI 打包步骤
   均已删除该 RPATH。
7. 仅 CLT 环境下默认 `swift build` 仍会因 27.2 SDK 的 `SwiftUIMacros` 插件缺失而失败；
   完整 Xcode 未安装。未擅自下载大型开发环境或改系统级配置。

## 7. 未验证的兼容性范围

- **未进行真实商业游戏运行验证**。本机虽有游戏目录，但均为商业作品，未用于测试。
  已验证的是上游 gallery demo 的引擎执行，不等于任何商业游戏兼容。
- 兼容性边界（必须保留，不得夸大）：
  - 运行时是 Wamsoft 维护的 KiriKiri Z 跨平台派生版，非未经修改的 canonical upstream。
  - DirectSound 已替换为 miniaudio；DirectShow / EVR 视频播放实现已移除。
  - Windows 视频路径不能证明 macOS 视频兼容；旧 krmovie 插件边界已移除。
  - Flash/SWF 已移除；JPEG XR `.jxr` 已移除。
  - 部分 TJS API 通过兼容脚本或插件提供；KAGParser/Menu 等组件需关注插件支持。
  - 商业游戏可能依赖特定 Windows API、插件、视频编码、加密方案或定制引擎行为。
  - XP3 文件能识别不代表游戏能运行。
- 后续兼容性验证应分层进行：① XP3 archive 识别 ② TJS/KAG 脚本执行 ③ 资源读取与解密
  ④ 图形渲染 ⑤ 音频播放 ⑥ 视频播放 ⑦ 输入与窗口行为 ⑧ 插件及外部 API ⑨ 游戏完整流程。
  当前仅完成 ②~⑤ 的上游 demo 子集（gallery demotest），其余待验证。

## 8. Git 状态

本次收尾修改了两个 workflow、`.gitignore`、README 与三份 docs（含本报告）；
`dist/` 已加入 `.gitignore`，不提交任何构建缓存、依赖目录或大型二进制。
提交与推送状态见第 10 节。未创建正式 Release，未向 GitHub Release 上传二进制。

## 9. 阶段结果总表

| 项目 | 结果 |
|---|---|
| 环境检查 | PASS |
| KiriKiri Z 构建 | PASS |
| Runtime Smoke Test | PASS |
| Swift Debug 构建 | PASS |
| Swift Release 构建 | PASS |
| GalLib.app 组装 | PASS |
| 应用实际启动 | PASS（进程存活；GUI 交互 BLOCKED，待屏幕录制授权）|
| 运行时自动发现 | PASS |
| 游戏实际运行 | NOT TESTED（仅有合法 demo 的引擎执行，非商业游戏）|
| ZIP 与 SHA256 | PASS |

## 10. 2026-12-08 收尾与质量验证

### 10.1 实际修复

1. `.github/workflows/runtime-probe.yml`
   - Gallery 路径改为 `src/core/data/gallery`，并显式检查 `startup.tjs`；
     app 路径改为 `build/arm64-osx/core/Release/krkrz.app`，显式检查可执行文件。
   - 新增幂等的 RPATH 规范化步骤：删除构建目录绝对路径、补 `@executable_path`、
     复查无残留绝对路径。已在临时副本上验证两次运行均成功且幂等。
   - 缺失 gallery / 缺失可执行文件时输出 `::error::` 并退出 1（已实测失败路径）。
   - `concurrency.cancel-in-progress` 由 `true` 改为 `false`，避免新提交取消耗时较长的运行时构建。
2. `.github/workflows/package-release.yml`
   - checkout 由 `ref: main` 改为 `github.event.workflow_run.head_sha`，与被测提交一致。
   - 打包前同样删除主程序的 CLT / Xcode 工具链绝对路径 RPATH 并复验。
   - 发布步骤改为显式 opt-in：只有仓库变量 `GALLIB_ALLOW_RELEASE=true` 才上传 prerelease；
     打包仍会在每次成功的 runtime probe 后执行用于验证。未设置该变量，不会创建 Release。
3. `.gitignore` 加入 `dist/`，避免大型二进制被意外提交。
4. 本地 `dist/GalLib.app` 主程序删除 CLT 绝对路径 RPATH，重新 ad-hoc 签名、
   重新打包并更新 SHA256；旧产物已备份至
   `/Users/ookoukibob/WorkBuddy/2026-12-07-22-41-12/gallib-build/dist-backup-pre-rpath/`。
   新 ZIP SHA256：`a234558113e668732458638ab9c55181714727ee67e37127687a28bd0fa338eb`。

### 10.2 验证结果

- **GUI 权限**：BLOCKED。屏幕录制未授予；宿主为 WorkBuddy Computer Use 与 WorkBuddy。
  当前没有授权引导窗口，未重复打开面板。详见第 5 节。
- **游戏目录识别**：三种布局与无效目录拒绝均通过（等价独立 Swift 测试重跑）。
- **用户运行时优先级**：把 `library.json` 的 `runtimePath` 改为 `/tmp/custom-runtime-krkrz.app`
  后重启应用，值保持不变；恢复后重启，自动发现的内置运行时路径恢复。PASS。
- **持久化**：写入一条使用合法 gallery 路径的测试游戏记录，重启后仍为 1 条且字段正确；
  随后恢复原始数据。PASS（持久化层；UI 导入/移除仍 BLOCKED）。
- **打包**：新 ZIP `unzip -t` 无错误；解压后主程序与内置运行时均为 arm64、
  ad-hoc 签名校验通过；`@rpath/libSDL3.0.dylib` 从 app bundle 内加载；
  全 bundle 无开发机 / 工具链绝对路径 RPATH；解压后的 app 实际启动成功（PID 68327，
  验证后已终止测试实例）。
- **Swift 工具链**：`xcode-select -p` 指向 CLT，`xcodebuild` 不可用，无 `/Applications/Xcode.app`；
  SwiftPM 默认 SDK 为 macOS 27.2。最小复现显示 27.2 SDK 的 `@State` 是
  `SwiftUIMacros.StateMacro` external macro，CLT 不含该插件；26.5 SDK 同一代码可直接通过。
  结论：环境缺少完整 Xcode + SDK/工具链不匹配 + SwiftPM sandbox，项目 `Package.swift`
  （macOS 14 / tools 5.9）与 SwiftUI 代码无需修改。未安装 Xcode、未降低最低系统版本。
- **文档**：README、architecture、runtime-research 已同步为当前事实：
  本地构建与 demo 通过、运行时已内置、CI 结果需看 Actions、未测试商业游戏、仅 ad-hoc 签名。

### 10.3 收尾阶段结果总表

| 项目 | 结果 |
|---|---|
| GUI 权限 | BLOCKED |
| 主界面验证 | BLOCKED |
| 游戏库导入 | BLOCKED（持久化层 PASS）|
| 游戏详情与持久化 | BLOCKED（持久化层 PASS）|
| 运行时启动 | BLOCKED（引擎 demotest PASS，客户端集成未验证）|
| 进程终止 | BLOCKED（静态审查通过）|
| 日志验证 | BLOCKED（日志目录未触发创建）|
| Runtime Probe 路径修复 | PASS |
| Swift 工具链问题 | PASS（已定位并本地适配；未改项目）|
| App Bundle 验证 | PASS |
| ZIP / SHA256 | PASS |
| Swift CI | NOT TESTED（本次提交未触碰其路径过滤项；上次可见 run 在 checkout 失败）|
| Runtime Probe CI | BLOCKED（run 47865339209 已触发但仍 queued，无 runner 接单）|
| Package Workflow | PASS（静态检查；发布已 opt-in，probe 未成功故未触发）|
| Commit | PASS（`1e819e7`，另有 docs-only 修正提交）|
| Push | PASS（main 已同步）|

### 10.4 提交与 CI

- 主变更 commit：`1e819e7496fe52a096b9484a4018767b50870d8b54433c8bdf325ff4e49c3c49`
  （`Fix runtime probe paths and harden packaging workflow`），已推送到 `main`。
- Runtime Probe：推送后触发 run
  https://github.com/ookoukibob/GalLib/actions/runs/47865339209 ，
  状态随后变为 `in_progress`，最终在 “Configure native Apple Silicon runtime” 步骤 **failure**
  （详见第 11 节）；因此**不能据此声称 CI 构建通过**。
- Package and Release：因 Runtime Probe 失败而被正确跳过（run `47870667169`）；
  仓库当前无 Release。发布步骤为显式 opt-in，
  需设置仓库变量 `GALLIB_ALLOW_RELEASE=true` 才会上传 prerelease。
- macOS CI：本次提交的改动不匹配其 `paths` 过滤（`Package.swift` / `Sources/**` /
  `macos.yml` 均未改动），因此未触发；最近一次可见 run `47842073666` 在
  `Run actions/checkout@v4` 步骤失败，非源码编译失败。要验证需后续修改 Swift 源文件
  或在 workflow 中增加手工触发入口。

## 11. 2026-12-08 GUI 集成验收

### 11.1 环境与被测版本

- macOS 27.2.1 (26B131) / Apple M4 / arm64；Swift 6.4.2，本地构建仍使用
  `SDKROOT=MacOSX26.5.sdk` + `--disable-sandbox`。
- 仓库 HEAD / origin/main：`f6c9ff3bb7e2934a8c2d0b4bd3fdb6a4fa98e745ca241e432f7a95d6682cd314`，工作区干净。
- 实际测试的是 `dist/GalLib.app`；其主程序 SHA256
  `65ec4b477979cbd54644610fa1291537ddcf01cf3203a9ff79b6554dea7c2feb`，
  与 ZIP 解压出的二进制一致；`Sources/` 与 `Package.swift` 均早于该二进制，故对应当前源码。
- GUI 权限：本轮开始时屏幕录制仍缺失；经系统授权引导后 `screen_recording=true`、
  `all_granted=true`，随后关闭旧实例并以最新构建重新启动后再验收。

### 11.2 GUI 验收结果

| 测试项 | 结果 | 证据 |
|---|---|---|
| 应用启动 | PASS | 重新启动 PID 74418，窗口标题“游戏库”，900×652，持续存活 |
| 主界面 | PASS | AX 树显示侧边栏三项（游戏库/运行时/设置）、工具栏“导入游戏”、详情区与空状态文案 |
| 游戏导入 | BLOCKED | NSOpenPanel 位于 CGWindow layer 8，GUI 工具只能截取 layer 0 主窗口，无法看到/点击文件选择器；后台键盘投递未确认生效。未用模拟数据冒充 GUI 导入 |
| 游戏识别 | PASS（非 GUI 导入） | 用真实上游 gallery 目录预置一条 `startup.tjs` 记录后，GUI 详情显示路径与“识别入口 startup.tjs” |
| 游戏详情 | PASS | 点击 gallery 后显示标题、绝对路径、入口类型、导入时间、上次游玩，以及“启动游戏/移除”按钮 |
| 运行时启动 | PASS | GUI 点击“启动游戏”后产生子进程 `krkrz <gallery 绝对路径>`；运行时窗口标题“krkrz core demo gallery”；`library.json` 的 `lastPlayedAt` 更新 |
| 日志显示 | PASS | GUI 点击“打开最近日志”打开控制台并显示对应 `gallery-2026-12-07T16-44-04Z.log`；日志含真实运行时 stdout/stderr（startup.tjs 读取、23 scenes、ANGLE/GLES 初始化），终止后追加清理信息且文件保留 |
| 结束进程 | PASS | GUI 点击“终止进程”后 `krkrz` 进程消失；“终止进程”按钮禁用。UI 显示“正常退出（代码 0）”——这是 krkrz 收到 SIGTERM 后自行清理并以 0 退出，Process 观察到的退出原因，不代表游戏内部逻辑的优雅退出 |
| 状态恢复 | PASS | 终止后“启动游戏”重新可用，状态变为“未运行”；第二次启动产生新 PID 74056 与新日志文件，再次终止后进程消失 |
| 数据持久化 | PASS | 关闭并重开应用后，游戏列表仍有 gallery，详情路径/入口/导入时间/上次游玩 0:53 均保留；运行时页仍显示内置 krkrz.app 路径，状态“未运行” |

补充观察：验收期间用户似乎在手动操作同一应用，先后导入并启动了 `Documents/galgame`
下的商业游戏，出现 `win32dialog.dll` 插件异常弹窗。这些记录已从 `library.json` 清除，
且未用于本轮任何通过判定；相关日志仅作为诊断，不作为兼容性证据。
“设置”页显示硬编码应用版本 `0.1.0-dev`，而 Info.plist 为 `0.1.0-alpha.1`，属轻微不一致，未在本轮改动。

### 11.3 分层兼容性状态

| 层级 | 结果 | 说明 |
|---|---|---|
| XP3 文件/目录结构识别 | PASS（有限） | GUI 详情识别 `startup.tjs` 布局；`data.xp3>` 布局此前由独立测试验证 |
| 运行时进程启动 | PASS | 独立进程、参数、工作目录、日志均由 GUI 启动实测 |
| XP3 资源读取 | NOT TESTED | 本轮使用 gallery `startup.tjs` demo，未读取商业 XP3 资源 |
| TJS/KAG 脚本执行 | PASS（仅 demo） | 日志显示读取 `startup.tjs`、23 个 demo 场景执行 |
| 图像渲染 | PASS（仅 demo） | gallery demo 窗口实际显示（标题“krkrz core demo gallery”） |
| 音频播放 | NOT TESTED | 未验证 |
| 视频播放 | NOT TESTED | 未验证，Wamsoft 派生版相关路径已移除/替换 |
| 输入交互 | NOT TESTED | 未对 demo 做键鼠交互验证 |
| 完整游戏流程 | NOT TESTED | 未运行任何完整商业游戏 |

### 11.4 CI 实际状态

| Workflow | 状态 | Run ID / 证据 |
|---|---|---|
| macOS CI | NOT TESTED | 当前代码未触发（未改 `Package.swift`/`Sources/**`/`macos.yml`）；最近可见 run `47842073666` 为 checkout 步骤失败 |
| Upstream KiriKiri Runtime Probe | FAIL | `47865339209`：completed/failure，失败步骤 6 “Configure native Apple Silicon runtime”，commit `1e819e7` |
| Package and Release | SKIPPED（正确门控） | `47870667169`：因 probe 失败而 skipped；未创建 Release、未上传二进制，发布开关仍关闭 |

### 11.5 本轮修复与 Git

本轮未发现需要修改源码/workflow 的确定性缺陷，未做代码修复；仅更新本报告。
提交与推送状态见最终回复；`dist/` 仍被 `.gitignore` 排除，未提交任何二进制或临时日志。

## 12. 运行时兼容补丁（2026-12-08）

本轮给 SDL 运行时打了两个最小补丁，均以 `git apply` 形式保存在
`patches/runtime/`，基线为 umbrella `00f31de` / core `2f2420c`：

1. `0001-expose-shell-execute.patch` —— 在 SDL 变体注册 `System.shellExecute`
   （委托已有的 `Application->ShellExecute` → `SDL_OpenURL`）。
2. `0002-preload-kagparserex.patch` —— 在 `startup.tjs` 前预链接 `KAGParserEx`，
   使游戏同梱 k2compat 不再请求 Windows 专有的 `KAGParser.dll`；
   可用 `-kagparserex=no` 关闭。

构建与打包：`cmake --build build/arm64-osx --config Release --target krkrz` 通过，
重新组装 `dist/GalLib.app` 并重签（仍为 ad-hoc）。注意重新链接会重新带入
`_deps/sdl3-build/Release` 绝对 RPATH，打包前已再次规范化；产物内无开发机绝对
RPATH，SDL3 从 bundle 内加载。

功能与回归结果见 `docs/windows-plugin-compat-audit.md` 第 10 节。要点：
`System.shellExecute` 可用、k2compat 的 `KAGParser.dll` 请求消失；ATRI 的首个
阻断点从 `win32dialog.dll` 前移到 `textrender.dll`（游戏自带第三方插件）。
