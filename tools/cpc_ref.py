#!/usr/bin/env python3
"""The CPC build takes the GBC sources, generators and data from one commit, not from the working tree,
so work in progress on gbc/ cannot break it half way. The commit is extracted to cpc/build/ref.

CPC_GBC_REF=<commit> picks another one (tools/cpc_patches.py must still match it); CPC_GBC_REF=worktree
uses the working tree. Importing this module puts the matching tools/ first on sys.path.
"""
import io
import os
import shutil
import subprocess
import sys
import tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REF = os.environ.get("CPC_GBC_REF", "08f8fec")
PATHS = ["gbc", "tools", "editor", "ui", "src", "ref", "assets", "maps", "enemies", "music"]


def extract():
    if REF == "worktree":
        return ROOT
    out = os.path.join(ROOT, "cpc", "build", "ref")
    stamp = os.path.join(out, ".commit")
    if os.path.exists(stamp) and open(stamp).read() == REF:
        return out
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    tracked = [p for p in PATHS if subprocess.run(["git", "ls-tree", "--name-only", REF, "--", p], cwd=ROOT,
                                                  capture_output=True, text=True).stdout.strip()]
    data = subprocess.run(["git", "archive", REF, "--"] + tracked, cwd=ROOT, capture_output=True, check=True).stdout
    with tarfile.open(fileobj=io.BytesIO(data)) as t:
        t.extractall(out, filter="data")
    # untracked inputs the generators read
    os.makedirs(os.path.join(out, "ref"), exist_ok=True)
    for name in ("At_Dooms_Gate_E1M1.sid", "DOOM.WAD"):
        if not os.path.exists(os.path.join(out, "ref", name)):
            shutil.copy2(os.path.join(ROOT, "ref", name), os.path.join(out, "ref", name))
    with open(stamp, "w") as f:
        f.write(REF)
    return out


BASE = extract()
TOOLS = os.path.join(BASE, "tools")
GBC = os.path.join(BASE, "gbc")
sys.path.insert(0, TOOLS)
