#!/bin/sh
# messageBox 兼容原型的端到端回归。
#
# 用 -replfile 的模态通道自动应答 System.choice，因此**不会弹出任何 UI**，
# 也不会打开浏览器。回答顺序必须与 messagebox/startup.tjs 的用例顺序一致。
#
# 用法: run_messagebox_probe.sh /path/to/krkrz [--keep]
set -eu

EXE="${1:-}"
if [ -z "$EXE" ] || [ ! -x "$EXE" ]; then
  echo "usage: $0 /path/to/krkrz.app/Contents/MacOS/krkrz" >&2
  exit 2
fi

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)

PROJECT=$(mktemp -d "${TMPDIR:-/tmp}/gallib-msgbox-proj.XXXXXX")
REPLDIR=$(mktemp -d "${TMPDIR:-/tmp}/gallib-msgbox-repl.XXXXXX")
LOG=$(mktemp "${TMPDIR:-/tmp}/gallib-msgbox-log.XXXXXX")

cleanup() {
  if [ "${1:-}" != "--keep" ]; then
    rm -rf "$PROJECT" "$REPLDIR"
  fi
}
trap 'cleanup' EXIT INT TERM

cp "$REPO/tools/prototypes/k2_messagebox_compat.tjs" "$PROJECT/"
cp "$HERE/messagebox/startup.tjs" "$PROJECT/"

# 回答队列（与 startup.tjs 顺序一一对应）
set -- "0" "1" "Yes" "1" "" "0" "1" "9"
python3 "$HERE/repl_modal_responder.py" "$REPLDIR" "$@" \
  --timeout 60 --log "$REPLDIR/requests.log" &
RESPONDER=$!

"$EXE" "$PROJECT" "-replfile=$REPLDIR" "-replmodaltimeout=20" > "$LOG" 2>&1 || true

wait "$RESPONDER" 2>/dev/null || true

echo "--- results ---"
grep 'P14 |' "$LOG" || echo "(no probe output)"
echo "--- modal requests ---"
[ -f "$REPLDIR/requests.log" ] && cat "$REPLDIR/requests.log" || echo "(none)"

FAILS=$(grep -c 'FAIL' "$LOG" || true)
PASSES=$(grep -c 'PASS' "$LOG" || true)
echo "--- summary: PASS=$PASSES FAIL=$FAILS ---"

if [ "$FAILS" -ne 0 ] || [ "$PASSES" -eq 0 ]; then
  echo "log kept at: $LOG"
  exit 1
fi
rm -f "$LOG"
exit 0
