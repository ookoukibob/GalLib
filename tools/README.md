# tools

与运行时兼容性相关的**独立验证工具**。它们不参与 GalLib 的 Swift 构建，也不会在
CI 中自动运行（避免打开浏览器或弹窗）。

| 路径 | 作用 |
|---|---|
| `prototypes/k2_messagebox_compat.tjs` | `WIN32Dialog.messageBox` 的最小语义原型（仅 messageBox，不是完整插件） |
| `tests/messagebox/startup.tjs` | 原型用例（配合 `-replfile` 自动应答） |
| `tests/repl_modal_responder.py` | 应答 KiriKiriZ 文件模态通道（`modal` → `modalresp`） |
| `tests/run_messagebox_probe.sh` | 端到端跑 messageBox 原型，不弹 UI |
| `diagnose/krkr_log_diagnose.py` | 运行日志诊断：区分首个 fatal 与次生错误，关联插件能力矩阵 |
| `tests/test_krkr_log_diagnose.py` | 诊断器单元测试（合成日志） |

## 用法

```sh
# messageBox 原型（需要已构建的 krkrz 可执行文件）
tools/tests/run_messagebox_probe.sh \
  <path>/krkrz.app/Contents/MacOS/krkrz

# 诊断一份日志
python3 tools/diagnose/krkr_log_diagnose.py <log> --exit-code 1
python3 tools/diagnose/krkr_log_diagnose.py <log> --json --events

# 诊断器单元测试
python3 tools/tests/test_krkr_log_diagnose.py
```

## 约定

- 诊断器只读日志，不覆盖、不改写原文件。
- 测试不打开浏览器、不弹出真实对话框；需要真实交互的部分一律标为手动测试。
- 不把「能加载」当作「功能等价」：原型只覆盖其文档中写明的子集。
