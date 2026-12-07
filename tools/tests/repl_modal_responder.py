#!/usr/bin/env python3
"""Answer KiriKiriZ REPL file-channel modal requests from a fixed queue.

Protocol (src/core/common/utils/ReplModal.cpp):
  engine writes <dir>/modal          (JSON request)
  engine waits for <dir>/modalresp   (plain text answer)
  engine deletes modalresp after reading it

Answers are consumed in order. When the queue is exhausted the responder
stops answering (the engine then hits its own modal timeout).
"""

import argparse
import json
import os
import sys
import time


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", help="directory passed to -replfile=")
    ap.add_argument("answers", nargs="*", help="answers in order, e.g. 1 Yes 0")
    ap.add_argument("--timeout", type=float, default=60.0)
    ap.add_argument("--log", default="", help="append request/answer log here")
    args = ap.parse_args()

    modal = os.path.join(args.dir, "modal")
    modalresp = os.path.join(args.dir, "modalresp")
    queue = list(args.answers)
    log = open(args.log, "a", encoding="utf-8") if args.log else None

    deadline = time.time() + args.timeout
    served = 0
    while time.time() < deadline:
        if queue and os.path.exists(modal):
            try:
                with open(modal, "r", encoding="utf-8") as f:
                    req = f.read()
            except OSError:
                time.sleep(0.05)
                continue
            answer = queue.pop(0)
            # write atomically-ish: temp then rename
            tmp = modalresp + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(answer)
            os.replace(tmp, modalresp)
            served += 1
            if log:
                try:
                    parsed = json.loads(req)
                except ValueError:
                    parsed = {"raw": req}
                log.write(json.dumps(
                    {"seq": served, "type": parsed.get("type"),
                     "caption": parsed.get("caption"), "answers": answer},
                    ensure_ascii=False) + "\n")
                log.flush()
        if not queue and served:
            break
        time.sleep(0.05)

    if log:
        log.close()
    print(f"responder served {served} request(s)", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
