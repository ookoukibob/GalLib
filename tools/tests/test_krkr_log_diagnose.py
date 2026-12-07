#!/usr/bin/env python3
"""krkr_log_diagnose 的单元测试（全部使用合成日志，不含任何商业游戏内容）。"""

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "diagnose", "krkr_log_diagnose.py")


def run_tool(text, *args):
    fd, path = tempfile.mkstemp(suffix=".log")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        proc = subprocess.run(
            [sys.executable, TOOL, path, "--json", *args],
            capture_output=True, text=True, check=True)
        return json.loads(proc.stdout)
    finally:
        os.unlink(path)


PLUGIN_THEN_SECONDARY = """\
01:00:00 TVP Log system initialized with level: 2
01:00:01 ! （info）已选择项目的目录
01:00:02 00000101 entry 000000119, %1
01:00:02 ! 插件加载失败：win32dialog.dll, 
01:00:02 触发脚本异常
01:00:02 script exception : 插件加载失败：win32dialog.dll
01:00:02 trace : k2compat.tjs loadPlugin <-- requireWIN32Dialog <-- Initialize.tjs
01:00:02 ! ElementsDialog: no DrawDevice registered
01:00:02 未找到 Member "WIN32DialogEX"
01:00:03 插件加载失败：menu.dll, 
"""

WARNING_ONLY = """\
01:00:00 TVP Log system initialized with level: 2
01:00:01 ! （info）总物理内存：17179869184
01:00:02 [app.cpp:GetDefaultDrawDevice:1236] GetDefaultDrawDevice: default -> SDLOGLDrawDevice
01:00:03 ! ElementsDialog: no DrawDevice registered
"""

MISSING_MEMBER_ONLY = """\
01:00:00 TVP Log system initialized with level: 2
01:00:01 未找到 Member "someThing"
"""

ENGLISH_PLUGIN = """\
01:00:00 TVP Log system initialized with level: 2
01:00:01 Cannot load plugin: KAGParser.dll
01:00:02 Script exception raised
"""


class DiagnoseTests(unittest.TestCase):
    def test_plugin_failure_is_root_and_later_errors_are_secondary(self):
        r = run_tool(PLUGIN_THEN_SECONDARY, "--exit-code", "1")
        self.assertEqual(r["root_cause"]["kind"], "missing_plugin")
        self.assertEqual(r["root_cause"]["plugin"], "win32dialog.dll")
        self.assertEqual(r["root_cause"]["confidence"], "high")
        # menu.dll 出现在首个失败之后 -> 次生
        self.assertIn("menu.dll", r["plugins"])
        self.assertGreaterEqual(r["counts"]["secondary"], 1)
        # 次生错误里应包含误导性的 member 缺失
        messages = " ".join(e["message"] for e in r["secondary_errors"])
        self.assertIn("WIN32DialogEX", messages)

    def test_warning_only_log_has_no_root_cause(self):
        r = run_tool(WARNING_ONLY, "--exit-code", "0")
        self.assertEqual(r["root_cause"]["kind"], "none")
        self.assertEqual(r["counts"]["fatal"], 0)

    def test_missing_member_alone_is_not_fatal(self):
        r = run_tool(MISSING_MEMBER_ONLY, "--exit-code", "0")
        self.assertNotEqual(r["root_cause"]["kind"], "missing_plugin")
        # 无 fatal 时应为 uncertain，而不是把 warning/error 当根因
        self.assertEqual(r["root_cause"]["kind"], "uncertain")
        self.assertEqual(r["root_cause"]["confidence"], "low")

    def test_english_plugin_error(self):
        r = run_tool(ENGLISH_PLUGIN, "--exit-code", "1")
        self.assertEqual(r["root_cause"]["kind"], "missing_plugin")
        self.assertEqual(r["root_cause"]["plugin"], "KAGParser.dll")

    def test_plugin_name_normalized_for_capability_lookup(self):
        r = run_tool(PLUGIN_THEN_SECONDARY, "--exit-code", "1")
        caps = {c["plugin"]: c for c in r["capabilities"]}
        self.assertIn("win32dialog.dll", caps)
        # .dll 后缀应被归一化后命中能力矩阵
        self.assertEqual(caps["win32dialog.dll"]["level"], "startup")
        self.assertIn("对话框", caps["win32dialog.dll"]["note"])

    def test_dialog_host_uncertainty_reported(self):
        r = run_tool(PLUGIN_THEN_SECONDARY, "--exit-code", "1")
        joined = " ".join(r["uncertainties"])
        self.assertIn("Dialog", joined)

    def test_nonzero_exit_without_fatal_is_uncertain(self):
        r = run_tool("01:00:00 TVP Log system initialized\n", "--exit-code", "3")
        self.assertEqual(r["root_cause"]["kind"], "uncertain")

    def test_event_order_preserved(self):
        r = run_tool(PLUGIN_THEN_SECONDARY, "--exit-code", "1", "--events")
        lines = [e["line"] for e in r["events"]]
        self.assertEqual(lines, sorted(lines))
        kinds = [e["kind"] for e in r["events"]]
        self.assertLess(kinds.index("plugin_load_failed"),
                        kinds.index("script_exception_raised"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
