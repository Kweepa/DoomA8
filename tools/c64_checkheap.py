#!/usr/bin/env python3
"""Check C64 64K heap fit across E1M1..E1M8 using checkheap.py's exact per-room calculation
with C64's HEAP_LIM ($C000) and isolated build/c64 maps/enemies/prefix paths.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import checkheap  # noqa: E402
from mkreloc import parse_labels  # noqa: E402

C64_HEAP_LIM = 0xC000


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--labels", required=True, type=Path)
    ap.add_argument("--maps", required=True, type=Path)
    ap.add_argument("--enemies", required=True, type=Path)
    ap.add_argument("--prefix", type=Path, default=None)
    ap.add_argument("--sizes", type=Path, default=ROOT / "build" / "c64" / "enemy_sizes.asm")
    ap.add_argument("--json", required=True, type=Path)
    args = ap.parse_args()

    checkheap.MAP_DIR = args.maps
    checkheap.ENEMY_DIR = args.enemies
    checkheap.ENEMY_SIZES = args.sizes
    checkheap.PREFIX_ASM = args.prefix if args.prefix is not None else args.labels.parent / "level_prefix.asm"

    lbl = parse_labels(args.labels)
    end_game = lbl["end_game"]
    heap_free = C64_HEAP_LIM - end_game

    rep, _ = checkheap.heap_report(args.labels)
    worst_slack = 10**9
    for lvl_name, info in rep["levels"].items():
        slack = heap_free - info["need"]
        info["c64_slack"] = slack
        worst_slack = min(worst_slack, slack)

    rep["c64_heap_lim"] = C64_HEAP_LIM
    rep["c64_end_game"] = end_game
    rep["c64_heap_free"] = heap_free
    rep["c64_worst_slack"] = worst_slack

    args.json.parent.mkdir(parents=True, exist_ok=True)
    args.json.write_text(json.dumps(rep, indent=2) + "\n", encoding="utf-8")
    print(
        f"c64_checkheap: end_game=${end_game:04x} free={heap_free} B "
        f"(ceiling $C000), worst_slack={worst_slack} B"
    )
    if worst_slack < 0:
        bad = [
            f"{k}:{v['c64_slack']}"
            for k, v in rep["levels"].items()
            if v["c64_slack"] < 0
        ]
        raise SystemExit(f"c64_checkheap FAIL: negative slack ({', '.join(bad)})")


if __name__ == "__main__":
    main()
