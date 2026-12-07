# Runtime patches

针对 Wamsoft KiriKiri Z SDL3 运行时的**最小兼容补丁**。补丁以可回退的 `git apply`
格式保存，不改变上游仓库结构，也不改变任何依赖 pin。

## 基线

| 组件 | commit |
|---|---|
| umbrella（`wamsoft/krkrz_dev`） | `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362` |
| core submodule（`krkrz`） | `2f2420c28791c911e53034728ccca462c8e12735` |
| SDL3 | `e133ee280ee60b413ee4dd14c18a2e50f9fdd289` |
| vcpkg baseline | `ceaa2404d370c7a40fcfb11d747a71c9fd1df044` |
| 变体 | `KRKRZ_VARIANT=SDL` |

**补丁全部作用于 `src/core` 子模块**（路径相对子模块根）。

## 补丁列表

### 0001-expose-shell-execute.patch

- 文件：`generic/base/SystemImpl.cpp`
- 作用：在 SDL 变体的 `System` 上注册 `shellExecute(target [, param])`。
- 语义：与 Windows 版一致 —— 参数不足抛 `BADPARAMCOUNT`，返回 `1/0`；
  `void` 与空串返回 `0`，不会向 `SDL_OpenURL` 传空指针。
- 未新增实现：委托已存在的 `Application->ShellExecute`（`SDL3Application` 用
  `SDL_OpenURL`）。
- Windows 影响：无（Windows 版 `System.shellExecute` 原本存在，未改动）。

### 0002-preload-kagparserex.patch

- 文件：`common/base/PluginIntf.h`、`common/base/ScriptMgnIntf.cpp`、
  `generic/base/PluginImpl.cpp`、`win32/base/PluginImpl.cpp`
- 作用：在 `startup.tjs` 执行前预链接 `KAGParserEx.dll`。`KAGParserEx` 注册的正是
  `KAGParser` 类，因此游戏同梱的 `k2compat` 在
  `if (typeof global.KAGParser == "undefined")` 处会短路，不再请求 Windows 专有的
  `KAGParser.dll`。
- 开关：`-kagparserex=no|off|false|0` 关闭预加载（用于对照与排查）。
- 幂等：`TVPLoadPlugin` 自带同名去重；实测重复 `Plugins.link("KAGParserEx.dll")`
  安全。
- 失败处理：预加载失败只记 important log，不抛出，不影响游戏自链接路径。
- Windows 影响：`win32/base/PluginImpl.cpp` 中为空实现（no-op），行为不变。

## 应用

```sh
# 在 core 子模块目录内
git apply /path/to/GalLib/patches/runtime/0001-expose-shell-execute.patch
git apply /path/to/GalLib/patches/runtime/0002-preload-kagparserex.patch
```

## 回退

```sh
git apply -R /path/to/GalLib/patches/runtime/0002-preload-kagparserex.patch
git apply -R /path/to/GalLib/patches/runtime/0001-expose-shell-execute.patch
```

## 验证状态

- 在 `2f2420c` 的干净 worktree 上 `git apply --check` 通过，实际应用后与开发树
  逐字节一致。
- 构建：`cmake --build build/arm64-osx --config Release --target krkrz` 通过。
- 功能：见 `docs/windows-plugin-compat-audit.md` 第 10 节（P10–P15、ATRI 回归）。

## 注意

- 这两个补丁**不**解决 `win32dialog`、`menu`、`textrender` 等缺失插件；它们只
  (1) 暴露已有能力、(2) 消除一处可替代的插件请求。
- 本地构建重新链接后会重新带入开发机绝对 RPATH，打包前需规范化
  （见 `docs/local-build-report.md`）。
