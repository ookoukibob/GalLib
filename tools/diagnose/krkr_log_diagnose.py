#!/usr/bin/env python3
"""KiriKiriZ 运行日志诊断原型。

设计目标（对应审计结论）:
  1. 按时间顺序保留事件，不重排。
  2. 区分 fatal / error / warning / info。
  3. 只把**最早出现的 fatal** 作为根因候选；之后的 error/fatal 标记为
     secondary（k2compat 这类层在失败后会留下半初始化状态，后续错误具有
     误导性 —— 见 docs/windows-plugin-compat-audit.md 的 P8）。
  4. 普通的 warning（含 `! ` 重要日志）永不作为根因。
  5. 能识别插件名时，关联运行时插件能力矩阵并给出影响面。
  6. 无法判定时输出 uncertain，而不是猜一个原因。
  7. 只读取日志，不修改原文件。

用法:
  krkr_log_diagnose.py <log> [--exit-code N] [--json]
"""

import argparse
import json
import re
import sys

# --- 与运行时一致的模式 ------------------------------------------------
# krkrz 的行格式: "HH:MM:SS <body>"；重要日志以 "! " 标注
TS_RE = re.compile(r"^(\d{1,2}:\d{2}:\d{2})\s+(.*)$")
IMPORTANT_PREFIX = "! "

# 插件加载失败（中/英）
RE_PLUGIN_ZH = re.compile(r"插件加载失败[：:]\s*([^\s,，]+)")
RE_PLUGIN_EN = re.compile(r"(?:cannot load plugin|Cannot load plugin|"
                          r"TVPCannotLoadPlugin)[:\s]*([^\s,]+)", re.IGNORECASE)
# TJS 成员缺失
RE_MISSING_MEMBER = re.compile(r'未找到 Member\s*"([^"]+)"')
RE_MISSING_MEMBER_EN = re.compile(r'Member\s+"([^"]+)"\s+not found', re.IGNORECASE)
# 脚本异常
RE_EXC_ZH = re.compile(r"触发脚本异常")
RE_EXC_EN = re.compile(r"Script exception raised", re.IGNORECASE)
RE_EXC_MSG = re.compile(r"script exception\s*[:：]\s*(.+)")
RE_TRACE = re.compile(r"^\s*trace\s*[:：]\s*(.*)")
# 对话框渲染宿主缺失
RE_NO_DEVICE = re.compile(r"ElementsDialog:\s*no DrawDevice registered")
RE_NO_RENDERER = re.compile(r"ElementsDialog:\s*no renderer for given DrawDevice")

# 插件能力矩阵（与 docs 审计一致；未知插件按 uncertain 处理）
PLUGIN_IMPACT = {
    "win32dialog": ("startup", "Win32 对话框/控件体系；k2compat 的 console/pad 链依赖它"),
    "menu": ("startup", "原生菜单；k2compat MenuItem 懒加载依赖它"),
    "windowEx": ("window", "窗口扩展（图标/热键/overlay/布局事件）"),
    "layerExDraw": ("render", "GDI+ 绘图；演出/特效层依赖"),
    "win32ole": ("integration", "ActiveX/OLE；Windows 专有集成"),
    "process": ("integration", "外部进程启动"),
    "shellExecute": ("integration", "外壳执行（当前版本已由核心提供 System.shellExecute）"),
    "systemEx": ("integration", "注册表/环境变量/DLL 目录/DPI"),
    "gamepad": ("input", "手柄；核心另有 PadManager + k2compat 纯 TJS Pad"),
    "httprequest": ("network", "HTTP 请求；联网功能"),
    "KAGParser": ("parser", "KAG 解析器；KAGParserEx 亦注册同名类"),
    "KAGParserEx": ("parser", "KAG 解析器扩展"),
}

FATAL = "fatal"
ERROR = "error"
WARNING = "warning"
INFO = "info"


def normalize_plugin(name):
    """把 win32dialog.dll / libwin32dialog.dylib 归一到能力矩阵的键。"""
    n = (name or "").strip().rstrip(",，")
    low = n.lower()
    for suffix in (".dll", ".dylib", ".so"):
        if low.endswith(suffix):
            n = n[: -len(suffix)]
            low = n.lower()
            break
    if low.startswith("lib"):
        n = n[3:]
    return n


class Event:
    __slots__ = ("line_no", "ts", "severity", "kind", "message", "detail", "secondary")

    def __init__(self, line_no, ts, severity, kind, message, detail=""):
        self.line_no = line_no
        self.ts = ts
        self.severity = severity
        self.kind = kind
        self.message = message
        self.detail = detail
        self.secondary = False

    def as_dict(self):
        return {
            "line": self.line_no,
            "ts": self.ts,
            "severity": self.severity,
            "kind": self.kind,
            "message": self.message,
            "detail": self.detail,
            "secondary": self.secondary,
        }


def parse_lines(text):
    events = []
    for i, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip("\r")
        if not line.strip():
            continue
        m = TS_RE.match(line)
        ts, body = (m.group(1), m.group(2)) if m else ("", line)
        events.append((i, ts, body))
    return events


def classify(parsed):
    out = []
    pending_exception = False  # 已看到「触发脚本异常」，下一条 script exception 归因

    for line_no, ts, body in parsed:
        is_important = body.startswith(IMPORTANT_PREFIX)
        text = body[len(IMPORTANT_PREFIX):] if is_important else body

        # 1. 插件加载失败 -> fatal（这是会导致未处理异常的那类）
        m = RE_PLUGIN_ZH.search(text) or RE_PLUGIN_EN.search(text)
        if m:
            name = m.group(1).strip().rstrip(",，")
            out.append(Event(line_no, ts, FATAL, "plugin_load_failed",
                             f"插件加载失败：{name}", name))
            continue

        # 2. 脚本异常标记
        if RE_EXC_ZH.search(text) or RE_EXC_EN.search(text):
            pending_exception = True
            out.append(Event(line_no, ts, FATAL, "script_exception_raised", text))
            continue

        # 3. 异常正文
        m = RE_EXC_MSG.search(text)
        if m:
            pending_exception = True
            out.append(Event(line_no, ts, FATAL, "script_exception", m.group(1).strip()))
            continue

        # 4. 调用栈
        m = RE_TRACE.match(text)
        if m:
            out.append(Event(line_no, ts, INFO, "trace", "", m.group(1).strip()))
            continue

        # 5. 成员缺失 -> error（是否致命取决于是否被捕获，不能单独判死）
        m = RE_MISSING_MEMBER.search(text) or RE_MISSING_MEMBER_EN.search(text)
        if m:
            sev = ERROR
            out.append(Event(line_no, ts, sev, "missing_member", f'未找到 Member "{m.group(1)}"',
                             m.group(1).strip()))
            continue

        # 6. 对话框宿主缺失 -> warning（诊断能力受限，不是根因）
        if RE_NO_DEVICE.search(text) or RE_NO_RENDERER.search(text):
            out.append(Event(line_no, ts, WARNING, "dialog_host_missing", text))
            continue

        # 7. 其它：重要日志按 warning，其余按 info
        if is_important:
            out.append(Event(line_no, ts, WARNING, "important_log", text))
        else:
            out.append(Event(line_no, ts, INFO, "info", text))

    return out


def attribute(events, exit_code=None):
    """选根因：最早 fatal；其余 error/fatal 标 secondary。"""
    fatal_idx = next((i for i, e in enumerate(events) if e.severity == FATAL), None)

    if fatal_idx is None:
        # 没有 fatal：若进程非零退出或存在 error，也只能给 uncertain
        errors = [e for e in events if e.severity == ERROR]
        if errors or (exit_code not in (None, 0)):
            return {
                "kind": "uncertain",
                "confidence": "low",
                "message": "没有明确的致命事件；可能被脚本捕获，或日志被截断",
                "evidence": [errors[0].as_dict()] if errors else [],
            }, events
        return {"kind": "none", "confidence": "medium",
                "message": "日志中未发现致命事件", "evidence": []}, events

    # 标记次生错误
    for i, e in enumerate(events):
        if i > fatal_idx and e.severity in (FATAL, ERROR):
            e.secondary = True

    root = events[fatal_idx]

    # 根因细化：向前找最近的插件加载失败 / 异常正文
    plugin = None
    for e in events[:fatal_idx + 1]:
        if e.kind == "plugin_load_failed":
            plugin = e.detail
    if plugin is None:
        # 异常正文里可能带插件名
        for e in events[:fatal_idx + 1]:
            if e.kind == "script_exception":
                m = RE_PLUGIN_ZH.search(e.message) or RE_PLUGIN_EN.search(e.message)
                if m:
                    plugin = m.group(1).strip().rstrip(",，")

    if plugin:
        impact = PLUGIN_IMPACT.get(normalize_plugin(plugin))
        return {
            "kind": "missing_plugin",
            "plugin": plugin,
            "confidence": "high",
            "message": f"缺少 Windows 专属插件 {plugin}，加载失败导致脚本异常",
            "impact": impact[1] if impact else None,
            "impact_level": impact[0] if impact else None,
            "evidence": [root.as_dict()],
        }, events

    # 无插件名：看首个 error 是否成员缺失
    first_error = next((e for e in events if e.severity == ERROR), None)
    if first_error and first_error.kind == "missing_member":
        return {
            "kind": "missing_member",
            "member": first_error.detail,
            "confidence": "medium",
            "message": f'缺少 TJS 成员 {first_error.detail}；是否为根因需结合实际调用栈',
            "evidence": [root.as_dict(), first_error.as_dict()],
        }, events

    return {
        "kind": "script_exception",
        "confidence": "medium",
        "message": "未处理脚本异常，但日志不足以归因到具体依赖",
        "evidence": [root.as_dict()],
    }, events


def summarize(events, root, exit_code=None):
    plugins = []
    for e in events:
        if e.kind == "plugin_load_failed" and e.detail not in plugins:
            plugins.append(e.detail)

    capabilities = []
    for p in plugins:
        impact = PLUGIN_IMPACT.get(normalize_plugin(p))
        capabilities.append({
            "plugin": p,
            "level": impact[0] if impact else "unknown",
            "note": impact[1] if impact else "能力矩阵中无此插件，需要人工确认",
        })

    uncertainties = []
    if not plugins:
        uncertainties.append("日志中没有可识别的插件名，无法关联能力矩阵")
    for e in events:
        if e.kind == "dialog_host_missing":
            uncertainties.append("存在 Dialog 宿主缺失记录：错误对话框可能未能正常渲染")
            break
    if any(e.secondary for e in events):
        uncertainties.append("存在次生错误：首个失败后状态可能不完整，后续错误不可直接归因")
    if exit_code is None:
        uncertainties.append("未提供进程退出码")

    return {
        "root_cause": root,
        "plugins": plugins,
        "capabilities": capabilities,
        "secondary_errors": [e.as_dict() for e in events if e.secondary],
        "uncertainties": uncertainties,
        "counts": {
            "fatal": sum(1 for e in events if e.severity == FATAL and not e.secondary),
            "secondary": sum(1 for e in events if e.secondary),
            "error": sum(1 for e in events if e.severity == ERROR and not e.secondary),
            "warning": sum(1 for e in events if e.severity == WARNING),
        },
    }


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--exit-code", type=int, default=None)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--events", action="store_true", help="输出全部事件")
    args = ap.parse_args(argv)

    with open(args.log, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()  # 只读；不写回

    events = classify(parse_lines(text))
    root, events = attribute(events, args.exit_code)
    report = summarize(events, root, args.exit_code)

    if args.json:
        payload = dict(report)
        if args.events:
            payload["events"] = [e.as_dict() for e in events]
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        return 0

    print(f"log: {args.log}")
    print(f"root cause: {root['kind']} ({root['confidence']})")
    print(f"  {root['message']}")
    if report["plugins"]:
        print("plugins referenced:")
        for c in report["capabilities"]:
            print(f"  - {c['plugin']} [{c['level']}] {c['note']}")
    print("counts:", report["counts"])
    if report["secondary_errors"]:
        print("secondary errors (not root cause):")
        for e in report["secondary_errors"][:5]:
            print(f"  - line {e['line']}: {e['message']}")
    if report["uncertainties"]:
        print("uncertain:")
        for u in report["uncertainties"]:
            print(f"  - {u}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
