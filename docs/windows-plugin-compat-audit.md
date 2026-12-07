# Windows 专属插件依赖审计（win32dialog 及其同类）

日期：2026-12-08
被测运行时：Wamsoft `krkrz_dev` SDL3 desktop variant
- umbrella commit `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362`
- core submodule `2f2420c28791c911e53034728ccca462c8e12735`
- SDL3 `e133ee280ee60b413ee4dd14c18a2e50f9fdd289`
- CMake 变体：`KRKRZ_VARIANT=SDL`（`build/arm64-osx/CMakeCache.txt`）

> 本文只做调查与设计，本轮未修改运行时源码、未修改 upstream workflow、
> 未创建兼容层实现。所有结论均标注证据来源；无法证实的部分明确标为未确认。

## 1. 结论摘要

1. `win32dialog.dll` 异常**不是插件内部崩溃**，而是**插件文件在 macOS 上不存在**导致的
   加载失败：加载器把 `xxx.dll` 映射为 `libxxx.dylib`，初始化时即抛
   `TVPCannotLoadPlugin`（`插件加载失败：win32dialog.dll`）。
2. 触发者是**游戏自带的 k2compat 兼容层脚本**（ATRI 把它打包在自己的 `data.xp3` 内），
   运行时的 `Contents/Resources` 里没有任何 k2compat；上游 `Krkr2Compat` 的
   `requireWIN32Dialog()` **无条件**加载该插件且 `raiseerror=true`。
3. 用户看到的弹窗**不是 win32dialog 的窗口**，而是引擎在未捕获脚本异常时弹出的
   致命错误对话框；随后 `TVPTerminateSync(1)` 结束进程，游戏启动失败。
4. 这是一个**系统性**问题：根 `CMakeLists.txt` 用一整块 `if (KRKRZ_VARIANT STREQUAL "WIN")`
   把 **21 个插件**排除在非 WIN 变体之外，注释原文为「WIN32固有機能をつかっていて
   現時点でWIN専用。要改修」。`win32dialog` 只是其中最先被游戏碰到的一个。
5. 但「插件缺失」不等于「能力缺失」：核心已内置部分等价能力
   （`Window.registerExEvent`、`System.inform/confirm/choice`、`PadManager`），
   `System.shellExecute` 在 SDL Application 层已有实现却**未注册 TJS 方法**。
   这些是可低成本补齐的真实缺口，需要与「不可移植」严格区分。

## 2. 根因分析

### 2.1 已确认的证据链

| 步骤 | 证据 |
|---|---|
| 游戏脚本请求加载插件 | `k2compat.tjs:63-78` `requireWIN32Dialog()` → `loadPlugin("win32dialog.dll")` |
| `loadPlugin` 默认把失败当致命 | `k2compat.tjs:98-106` `catch(e){ ...; if (raiseerror) throw e; }`，`raiseerror` 默认 `true` |
| 加载器把 `.dll` 映射为 `lib*.dylib` | `src/core/generic/base/PluginImpl.cpp:225-267` `TVPResolvePluginSoName()` |
| 文件不存在即抛异常 | `PluginImpl.cpp:294-306`：找不到本地文件 → `libpath` 为空 → `TVPThrowExceptionMessage(TVPCannotLoadPlugin, name)` |
| ATRI 实际发生 | `ATRI -My Dear Moments-…17-09-11Z.log:211-220`：`插件加载失败：win32dialog.dll` → `触发脚本异常` → trace 指向 `Initialize.tjs` |
| 未捕获异常 = 致命 + 退出 | `common/base/ScriptMgnIntf.cpp:967-991` → `OnUnhandledScriptException`；默认实现 `generic/environ/Application.h:409-412` 弹 `MessageDlg` 后返回 `true` → `TVPTerminateSync(1)` |
| 错误弹窗可能无法渲染 | 同一日志 `ElementsDialog: no DrawDevice registered`（`ElementsDialogManager.cpp:3747`）：启动早期尚无 DrawDevice，错误对话框缺少渲染宿主 |

ATRI 的 trace 原文（节选）：

```
k2compat.tjs loadPlugin <-- k2compat.tjs requireWIN32Dialog <-- k2compat_modeless.tjs top level
<-- k2compat.tjs include <-- require <-- k2compat_padcommon.tjs top level <-- include <-- require
<-- k2compat_console.tjs top level <-- include <-- require <-- anonymous <-- Initialize.tjs
```

即：`Initialize.tjs` 读取了 `Debug.console`（k2compat 把它做成惰性属性），
惰性求值依次 include `console → padcommon → modeless`，在 `modeless` 首行
`requireWIN32Dialog()` 处炸掉。

### 2.2 结论性质

- 是**插件文件不存在**，不是格式不兼容、不是 ABI 不兼容、不是插件内部调用 Win32 API 崩溃。
- 插件初始化失败后**脚本不会继续**：`loadPlugin` 抛出，异常沿 include 链传播到
  未捕获点，引擎禁用系统事件并终止进程。
- 版本归属：`script/Krkr2Compat` 是上游子模块（`github.com/krkrz/Krkr2Compat`，
  本 checkout 为 `e0981111f319317bc29e5270673f7b05c6dd4f29`）。**强制加载逻辑属于上游**，
  Wamsoft 的 SDL 变体没有针对非 Windows 做适配。

### 2.3 仍未确定的部分

- ATRI 具体在 `Initialize.tjs` 的哪一行读取 `Debug.console`，以及用途（推测为隐藏调试
  控制台）。其脚本在商业 `data.xp3` 内，本轮未解包、未修改、未上传。
- 其它日志中出现 `win32dialog` 的 ATRI 记录（16:35、16:37、17:05）是否为同一路径触发：
  日志结构一致，**推断**同因，但未逐份比对 trace。
- 该游戏在补齐 console 之后是否还会撞上 `menu.dll` / `KAGParser.dll` 等后续缺口：
  **未验证**（见 §8）。

## 3. 插件能力矩阵

判定方式：源码构建门控（`CMakeLists.txt`）+ 产物实际存在的 dylib + 对产物做的 TJS 探针
（探针 P1–P8，日志见 §8），避免只靠源码推断。

| 插件/API | 是否在当前构建 | 是否依赖 Win32 | macOS 可用性 | 证据 |
|---|---|---|---|---|
| win32dialog | 否（WIN 块排除） | 是（4 个源文件中 3 个含 `windows.h`/`HWND`） | **不可用** | `CMakeLists.txt:61-88`；产物无 `libwin32dialog.dylib`；P1 `Plugins.link` 抛异常，`new WIN32Dialog` 抛 `未找到 Member` |
| windowEx | 否 | 是 | **部分可用** | 核心自带 `Window.registerExEvent`（`WindowIntf.cpp:1218`）；P5 该成员为 `Object`，但 `Window.menu` 缺失 |
| layerExDraw | 否 | 是（GDI+） | **不可用** | P5 `Layer.drawLine` 缺失；`Layer.fillRect/copyRect/doBoxBlur` 由核心提供（均为 `Object`） |
| win32ole | 否 | 是 | **不可用** | P5 `WIN32OLE` 缺失 |
| process | 否 | 是 | **不可用** | P5 `Process` 缺失 |
| shellExecute | 否 | 是（Win32 版实现） | **已暴露为 TJS（P0-A）** | `sdl3/environ/app.cpp:1024` `SDL3Application::ShellExecute`（`SDL_OpenURL`）；原 `generic/base/SystemImpl.cpp` 无该方法，现由 `patches/runtime/0001` 注册，见 §10.1 |
| systemEx | 否 | 是（注册表/DLL 目录/DPI） | **不可用**（部分可由核心替代） | P5 `System.getMemoryInfo` 缺失；`System.inform` 为 `Object` |
| gamepad | 否 | 是 | **受限可用** | 核心 `common/environ/PadManager.cpp`；但 TJS `Pad` 需 k2compat，而 `Pad → padcommon → modeless → requireWIN32Dialog` → P8 抛 win32dialog |
| httprequest | 否 | 是 | **不可用** | P5 `HTTPRequest` 缺失 |
| menu | 否 | 是 | **不可用** | P5 `MenuItem` 缺失；P2 `插件加载失败：menu.dll` |
| windowExProgress | 否 | 是 | **不可用** | 同上 WIN 块 |
| KAGParser | 未单独构建；`KAGParserEx` 已构建且注册 `KAGParser` 类 | 否（Ex 跨平台） | **已预链接（P0-B）** | `src/plugins/KAGParserEx/KAGParser.cpp:2551` `TJSCreateNativeClassForPlugin(TJS_W("KAGParser"), …)`；启动前预链接见 §10.2，P11/P12 验证 |

补充：产物内实际存在 26 个插件 dylib（`AlphaMovie, KAGParserEx, clipfile, csvParser,
expat, extNagano, extrans, getSample, json, krkr_richtext, krkreffekseer, krkrthreepp,
layerExAreaAverage, layerExBTOA, layerExImage, layerExLongExposure, layerExRaster,
layerExSave, layerExVector, lineParser, minizip, psdfile, saveStruct, scriptsEx,
shrinkCopy, sigcheck`），与 `CMakeLists.txt` 的非 WIN 列表一致。

被 WIN 块排除的 21 个：`addFont, binaryStream, fpslimit, memfile, varfile, fstat,
gamepad, layerExDraw, menu, msgreceiver, stdio, win32dialog, windowEx, httprequest,
shellExecute, systemEx, tftSave, process, messenger, windowExProgress, win32ole`。

## 4. Windows 专属能力风险分层

| 分层 | 内容 | 对游戏的影响 |
|---|---|---|
| 平台无关 | TJS2/KAG 解释执行、XP3 归档读写、`Layer.fillRect/copyRect/doBoxBlur`、FreeType/HarfBuzz 字体、miniaudio 音频、`AsyncTrigger` | 基础运行路径可用 |
| 跨平台实现 | SDL3 窗口/输入、OGL/Elements 绘制、`System.inform/confirm/choice/inputString`、`System.shellExecute`（C++ 层）、`Window.registerExEvent` | 可用；注意 `shellExecute` 未暴露到 TJS |
| Windows 专属 | `win32dialog`（对话框模板树）、`windowEx`（图标/热键/overlay/`TTVPConsoleForm`）、`layerExDraw`（GDI+ 绘图）、`win32ole`（ActiveX/OLE）、`process`、`systemEx`（注册表/环境变量/DLL 目录/DPI）、`menu`（原生菜单） | 触发即**启动失败或功能缺失**，多数为硬失败 |
| 已移除 | DirectShow/EVR 视频、DirectSound（已换 miniaudio）、SWF、JPEG XR、旧 krmovie 边界 | 视频类脚本必然失败，需单独标记 |
| 未确认 | 具体游戏是否执行到某个依赖；字体度量差异；IME；XInput vs SDL 手柄映射差异 | 只能按实际日志定性，不做静态结论 |

风险要点：**能启动 ≠ 能玩**。上表里 `win32dialog`、`menu` 这类属于「启动早期就会
炸」的硬依赖；`layerExDraw` 属于「运行到特定演出才炸」的软依赖，更难诊断。

## 5. WIN32Dialog 逐接口评估

`WIN32Dialog` 公开面为 50+ 成员（`doc/reference/WIN32Dialog.md`），其实现由
`src/plugins/win32dialog/main.cpp`（3135 行，23 处 Win32 对话框/控件 API 调用）
+ TJS 扩展层 `script/Krkr2Compat/data/k2compat/win32dialog.tjs`（802 行）共同构成。

| 接口 | 可行性 | 说明 |
|---|---|---|
| `messageBox` | **可行（TJS 层）** | 可用 `System.choice(caption,text,choices,def)` 返回索引再映射 Win32 返回 ID；图标/`MB_OWNER_CENTER` 只能近似 |
| `chooseColor` | 有限（需原生组件） | SDL/核心无颜色面板；需 AppKit `NSColorPanel` 封装，palette 语义可近似 |
| `open` / `close` / `show` | **不可移植** | 绑定 Win32 窗口生命周期与 `ShowWindow` |
| `loadResource` / `makeTemplate` / `Items.store` | **不可移植** | 依赖 `DLGTEMPLATE` 二进制模板与资源格式 |
| `getItem` / `setItemText` / `setItemInt` / `getItemXX` / `setItemSize` … | **不可移植** | `GetDlgItem`/`SendDlgItemMessage` 控件树，需自建整套控件模型 |
| `openPropertySheet` / `propSheetMessage` | **不可行** | Win32 属性表专有 |
| `openProgress` / `closeProgress` / `progressValue` | 有限 | 可用 Elements 进度面板近似，但不是同一个窗口对象 |
| `InitCommonControlsEx(ICC_*)` | 无意义 | Win32 控件类注册；做成 no-op 会**掩盖**真实缺失 |

结论：**`messageBox` 可单独兼容，但整个插件不可「顺带」兼容**。`k2compat` 在
include 阶段就 `extends WIN32DialogEX`，因此只要走 console/pad 链，就必须先有
基类与模板引擎，光有 `messageBox` 不解决问题。

## 6. 兼容层设计建议

### 6.1 值得做（按性价比排序）

| 方案 | 内容 | 工作量 | 限制 |
|---|---|---|---|
| A. 诊断优先 | 不做兼容，先把「为什么不能跑」讲清楚（见 §7） | 小 | 不提升兼容率，但消除误判 |
| B. 暴露 `System.shellExecute` | 在 generic `SystemImpl` 注册方法，委托已有 `Application->ShellExecute` | 极小 | 参数化执行不支持（`SDL_OpenURL` 无 param） |
| C. KAGParser 预链接 | 启动时先 `Plugins.link("KAGParserEx.dll")`，使 `typeof global.KAGParser != "undefined"`，k2compat 便不再找 `KAGParser.dll` | 小 | 需验证 Ex 与 K2 语义差异；需在 `SysInitScript` 注入 |
| D. `-debugwin=no` | 受支持的启动参数，使 k2compat 把 `Debug.console` 设为惰性字典，不触发对话框链 | 极小 | 只解决「仅碰 console」的游戏；P7 显示 `Pad/MenuItem/KAGParser` 仍失败 |
| E. `WIN32Dialog.messageBox` TJS 兼容 | 基于 `System.choice` 实现按钮集与返回 ID | 小 | 仅覆盖 messageBox；类继承链仍需基类 |
| F. `WIN32Dialog` 全量移植 | 在 Elements/AppKit 上重建对话框模板引擎 + 控件树 | **大（数周–数月）** | 语义必然有偏差，且改动上游运行时需长期维护补丁 |

### 6.2 不值得做

- 空 `win32dialog.dll` / 空类：P3 已实证——预置最小类后插件加载被短路，但错误立刻
  前移为 `未找到 Member "modeless"`；P8 进一步显示失败后 `console` 报
  `未找到 Member "WIN32DialogEX"`（半初始化状态）。**空壳只会把故障推到下一处。**
- 捕获异常后忽略：`loadPlugin` 已是 `catch → throw`；在更外层吞掉会让游戏带着
  缺失的对话框继续跑，后续行为不可预测。
- 统一返回成功：会让游戏做出错误分支判断（例如认为已显示确认框）。

### 6.3 若将来落地兼容层，必须同时具备

1. 明确列出实现了哪些成员、哪些是 no-op，并在日志中标注。
2. 上游来源、commit、补丁文件与可复现的构建步骤。
3. 针对性测试（最小 TJS 项目），不能只靠单个商业游戏验证。

## 7. GalLib 产品层改进建议

GalLib 目前能拿到每次启动的完整 stdout/stderr（`~/Library/Application Support/GalLib/Logs/`），
这是最可靠的证据来源。建议引入**分层兼容性模型**，而不是评分：

1. **归因（运行时观察）**：解析日志中的固定模式
   - `插件加载失败：<name>` → `MissingPlugin(name)`
   - `未找到 Member "<x>"` → `MissingMember(x)`（注意：可能是首个失败的次生错误）
   - `ElementsDialog: no DrawDevice registered` → `DiagnosticDialogUnrenderable`
2. **定位首个失败**：k2compat 失败会留下半初始化状态，后续错误具有误导性（P8 已证）。
   诊断必须取**时间戳最早的**失败，并标注「后续错误可能为次生」。
3. **分级**：把插件名映射到影响级别（`win32dialog/menu` = 启动阻断；
   `layerExDraw` = 演出/绘制；`httprequest` = 联网功能），映射表需可维护、可审计。
4. **不确定性**：静态扫描脚本只能得出「引用了某插件」，不能得出「会执行」。
   若脚本在 XP3 内无法读取，则只报「运行时观察到 / 未观察到」，不做静态推断。
5. **呈现**：详情页显示「检测到的缺失依赖」与首个错误原文，并明确写出
   「这不代表游戏可运行/不可运行」。

不建议：百分制兼容评分、按插件数量估算兼容概率、把「能打开窗口」当作兼容。

## 8. 测试记录

环境：macOS 27.2.1 / Apple M4 / arm64；被测二进制为 `dist/GalLib.app` 内置的
`krkrz`（Release，`2.6.5.0`）。探针均为自建最小 TJS 项目，未使用任何商业游戏文件。

| 编号 | 目的 | 结果 | 关键输出 |
|---|---|---|---|
| P1 | 缺失插件行为、`typeof` 语义 | PASS | `Plugins.link` → `EXCEPTION: 插件加载失败：win32dialog.dll`；之后 `typeof WIN32Dialog = undefined`；`new WIN32Dialog` → `未找到 Member`；`typeof 本地 class = Object` |
| P2 | 复现 k2compat 链路（仓库自带副本） | PASS | `Debug.console` → win32dialog 失败；`MenuItem` → menu.dll 失败；`KAGParser` → KAGParser.dll 失败；`Window.registerExEvent = Object` |
| P3 | 预置最小类能否短路插件加载 | PASS（结论为负面） | 不再报插件加载失败，但错误前移为 `未找到 Member "modeless"` |
| P4 | 用 `eval` 批量探测 | FAIL（工具方法问题） | TJS 无全局 `eval`，改为逐项 try/catch（P5） |
| P5 | 产物 TJS 能力实证 | PASS | `System.inform/Window.registerExEvent/Layer.copyRect/doBoxBlur/fillRect` = `Object`；`System.shellExecute/getMemoryInfo/exec`、`Pad/MenuItem/KAGParser/KAGParserEx/WIN32Dialog/WIN32OLE/Process/HTTPRequest/Gamepad/Layer.drawLine/Debug.console` 均缺失 |
| P6 | `messageBox` 标志→按钮→ID 映射逻辑 | PASS（8/8） | `MB_OK/MB_OKCANCEL/MB_YESNO/MB_YESNOCANCEL/MB_RETRYCANCEL` 映射与越界回退全部符合预期 |
| P7 | `-debugwin=no` 是否绕过 console 失败 | PASS（部分） | `Debug.console = Object`；但 `Pad` → win32dialog，`MenuItem` → menu.dll，`KAGParser` → KAGParser.dll |
| P8 | 访问顺序影响 | PASS | 先 `Pad` 得原始错误；后 `console` 得次生错误 `未找到 Member "WIN32DialogEX"` |

未执行项：

- 未用 ATRI 或其它商业游戏验证 `-debugwin=no` 后的实际启动结果：**NOT TESTED**。
- 未验证 `KAGParserEx` 作为 `KAGParser` 替代的语义差异：**NOT TESTED**。
- 未测试 IME、字体度量、视频、音频等运行时行为差异：**NOT TESTED**。

探针日志归档：`/Users/ookoukibob/WorkBuddy/2026-12-07-22-41-12/gallib-build/logs/k2probe/`
（`p1.log` … `p8.log`）。

## 9. 修改与 Git 状态

本轮仅新增本文档，未修改运行时源码、未修改 workflow、未新增兼容层实现。
未提交 `dist/` 产物或任何商业游戏文件。

## 10. P0 实施与 ATRI 回归（2026-12-08）

本轮开始把审计结论落成实现。运行时改动以补丁形式保存在
`patches/runtime/`（基线：umbrella `00f31de`、core `2f2420c`、`KRKRZ_VARIANT=SDL`），
并在 `2f2420c` 的干净 worktree 上验证 `git apply --check` 通过、应用后与开发树
逐字节一致。

### 10.1 P0-A：暴露 `System.shellExecute`

- 修改：`generic/base/SystemImpl.cpp`（仅 SDL/generic 变体），补丁
  `0001-expose-shell-execute.patch`。
- 注册方式：沿用该文件既有的 `TJS_BEGIN_NATIVE_METHOD_DECL` /
  `TJS_END_NATIVE_STATIC_METHOD_DECL_OUTER` 宏（宏自身完成注册，无需改表）。
- 语义：`System.shellExecute(target [, param]) -> 1/0`；参数不足抛
  `BADPARAMCOUNT`（与 win32 版一致）；`void` 与空串返回 `0`，不把空指针传下去。
- 未新增实现：委托 `Application->ShellExecute`（`SDL3Application` 内部为
  `SDL_OpenURL`）。Windows 版原有实现未改动。

测试（P10，直接对构建产物）：

| 用例 | 结果 |
|---|---|
| `typeof System.shellExecute` | `Object` |
| `shellExecute(void)` | `0` |
| `shellExecute("")` | `0` |
| `shellExecute()`（无参） | 抛 `参数个数有误`（BADPARAMCOUNT，与 win32 一致） |
| `shellExecute("", "param")` | `0` |

真实打开 URL/文件需要外部交互，未纳入自动化：**手动测试**（避免测试去启动浏览器）。

### 10.2 P0-B：预链接 `KAGParserEx`

- 修改：`common/base/PluginIntf.h`（声明）、`common/base/ScriptMgnIntf.cpp`
  （在 `TVPExecuteStartupScript()` 内、`startup.tjs` 之前调用）、
  `generic/base/PluginImpl.cpp`（实现）、`win32/base/PluginImpl.cpp`（no-op），
  补丁 `0002-preload-kagparserex.patch`。
- 关键前提：`KAGParserEx` 注册的类名就是 `KAGParser`（`KAGParser.cpp:2551`），
  因此只需让 `typeof global.KAGParser != "undefined"`，k2compat 的惰性加载即短路。
- 开关：`-kagparserex=no` 关闭（用于对照实验）。
- 幂等与安全：`TVPLoadPlugin` 按名去重；实测同名重复 link 安全（P9）。
  实测无扩展名写法 `Plugins.link("KAGParserEx")` 会**直接失败**而不是二次加载，
  所以不存在「同一类重复注册」路径。
- Windows 影响：`win32/base/PluginImpl.cpp` 中为空实现，行为不变。

测试：

| 编号 | 用例 | 结果 |
|---|---|---|
| P9 | 首次 link / 同名重复 link / 无扩展名 link | 首次成功、重复 no-op、无扩展名失败（不二次加载） |
| P11 | 默认启动 `typeof KAGParser` | `Object`，日志 `compat preload: KAGParserEx linked` |
| P11 | k2compat 加载后是否还请求 `KAGParser.dll` | 不请求 |
| P11 | `-kagparserex=no` | 精确复现修复前行为（`插件加载失败：KAGParser.dll`） |
| P12 | 预链接后显式重复 link ×2 + `new KAGParser()` | 均成功，无重复注册错误 |
| demotest | gallery `-demotest` | 退出码 0、473 条 `@demotest:`、无错误 |

### 10.3 `WIN32Dialog.messageBox` 原型

已确认的原生语义（`src/plugins/win32dialog/main.cpp:1148-1166`）：

- `messageBox` 是 `::MessageBoxW(owner, text, caption, type & ~MB_OWNER_CENTER)` 的包装，
  返回 Win32 按钮 ID（`IDOK=1 … IDCONTINUE=11`）。
- `MB_OWNER_CENTER = 0x40000000` 只通过 `WH_CBT` 钩子调整位置，不改变返回值。
- 调用方（`testscript.tjs:218`）用 `== .IDOK` 之类比较返回值，即**返回值语义是关键**。

原型：`tools/prototypes/k2_messagebox_compat.tjs`。用
`System.choice(caption, text, [标签...], 默认索引)` 取回索引，再映射回 Win32 ID；
按钮集合取 `type & 0x0F`，默认按钮取 `type & 0x0300`。

端到端测试（`tools/tests/run_messagebox_probe.sh`）通过 `-replfile` 模态通道自动应答，
**不弹任何 UI、不打开浏览器**：

| 用例 | 结果 |
|---|---|
| `MB_OK` / 应答 0 | 返回 `IDOK` |
| `MB_YESNO` / 应答 1 | 返回 `IDNO` |
| `MB_YESNO` / 应答 `Yes` | 返回 `IDYES` |
| `MB_OKCANCEL` / 应答 1 | 返回 `IDCANCEL` |
| `MB_YESNO\|MB_DEFBUTTON2` / 空应答 | 返回 `IDNO`（默认按钮生效） |
| `MB_RETRYCANCEL` / 应答 0 | 返回 `IDRETRY` |
| `MB_YESNO\|MB_OWNER_CENTER\|MB_ICONQUESTION` | 返回 `IDNO`（自定义/图标位被忽略） |
| 越界应答 9 | 回落到默认按钮 `IDYES` |

8/8 通过。**这不是完整 WIN32Dialog 兼容**：
`loadResource`/`makeTemplate`/`Items.store`（DLGTEMPLATE）、`getItem*` 控件树、
`openPropertySheet`、`openProgress`、`modeless`、`chooseColor` 均未实现。
且 **k2compat 完全不使用 `messageBox`**（全仓 grep 无命中），所以本原型对 ATRI
这类游戏没有帮助，只在「直接调用 messageBox」的游戏上有意义。

### 10.4 诊断原型

`tools/diagnose/krkr_log_diagnose.py`（只读日志，不改写原文件）：

- 事件按行序保留，分为 fatal / error / warning / info。
- 只有**最早的 fatal** 作为根因候选；其后的 error/fatal 标为 secondary。
- 普通 warning（含 `! ` 重要日志）永不作为根因。
- 识别 `插件加载失败：<name>`、`Cannot load plugin`、`未找到 Member`、
  `触发脚本异常`、`script exception`、`ElementsDialog: no DrawDevice registered`。
- 插件名归一化（`win32dialog.dll` / `libwin32dialog.dylib` → `win32dialog`）后
  关联 §3 的能力矩阵，输出影响级别；无法判定时输出 `uncertain`。

测试：`tools/tests/test_krkr_log_diagnose.py`，8 项全部通过（含「次生错误不被当根因」、
「warning-only 日志无根因」、「非零退出但无 fatal 记为 uncertain」）。

在真实日志上的表现：ATRI 日志 → 根因 `missing_plugin(win32dialog)`（high 置信），
并把其后的 `触发脚本异常`/重复失败标为 secondary；gallery 日志 → `none`，
不误报。

### 10.5 ATRI 回归

方式：直接调用构建产物（不经 GalLib），参数为 `data.xp3>`；每次独立日志；
测试前后对游戏目录做「是否有文件在测试期间被修改」的检查，结果为 **0 个文件**，
存档 `savedata/` mtime 保持 2024-11-15，未修改、未删除。

| 运行 | 参数 | 首个失败点 | 后续行为 | 结果 |
|---|---|---|---|---|
| A（默认，含 P0） | — | `win32dialog.dll`（k2compat console 链） | 无 REPL 时进入「无法渲染的模态」→ 进程挂起 | FAIL（阻断） |
| B | `-debugwin=no` | `textrender.dll`（游戏自定义 `TextRender`） | 游戏自身 catch 后 inform 并退出，rc=0 | FAIL（更深的阻断） |
| A0（对照） | `-debugwin=no -kagparserex=no` | `未找到 Member "KAGParser"` | 同上 | 证明 P0-B 有效 |

补充观察：

1. **默认运行时下进程会挂起**：脚本异常 → `ElementsDialog: no DrawDevice registered`
   → 模态无法渲染。实测 8s 后仍存活，`SIGTERM` 后仍存活，需 `SIGKILL` 才退出。
   这直接影响 GalLib 的「终止进程」（当前只发 SIGTERM）。
2. 游戏自带 `plugin/` 下有 24 个 **PE32 Windows DLL**（含 `win32dialog.dll`、
   `menu.dll`、`textrender.dll`）。运行时 `pluginPath` 只指向自身 `Contents/MacOS`，
   且加载器把 `x.dll` 映射为 `libx.dylib`，所以这些 PE 文件从未被打开 ——
   它们「存在」但根本不可用。
3. 在 `-debugwin=no` 下，ATRI 的失败推进到 `textrender.dll`，其调用栈为
   `startup.tjs → Initialize.tjs → KAGLoadScript → textrender.tjs → Plugins.link`，
   属于**游戏自带第三方插件**，不是上游 umbrella 的裁剪项。

### 10.6 兼容性变化（本轮）

- 从「不可用」→「可用」：`System.shellExecute`（TJS 层，SDL 变体）。
- 消除的不必要失败：`KAGParser.dll` 请求（改由已构建的 `KAGParserEx` 提供同名类）。
- 仍不可用：`win32dialog`、`menu`、`layerExDraw`、`win32ole`、`process`、
  `httprequest`、`systemEx`，以及游戏自带 `textrender`。
- 仅理论可行、未实施：`WIN32Dialog` 的模板/控件体系移植。

### 10.7 下一阶段建议

1. **`textrender` 是 ATRI 当前的真实阻断点**。它没有开源实现、也没有替代品，
   需要游戏插件源码（或授权）才能评估移植；在拿到之前，不建议围绕 ATRI 继续堆
   兼容层。
2. **GalLib 终止逻辑**应增加宽限期后升级 `SIGKILL`，并区分「未响应」状态，
   否则遇到 §10.5 的模态挂起会表现为「点了终止没反应」。
3. 若要继续做 `WIN32Dialog`，先只做 `messageBox` 之外**确实被调用**的子集，
   并以「首个失败点是否前移」作为唯一验收标准。
