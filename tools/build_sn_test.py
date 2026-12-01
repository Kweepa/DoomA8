#!/usr/bin/env python3
"""Build SN76489 test discs into build/bbc.

    python tools/build_sn_test.py       sn_test.ssd:  440 Hz, 0.5 s every 2 s
    python tools/build_sn_test.py 2     sn_test2.ssd: two real notes from the Doom menu tune through the real
                                        music envelope / output code, alternating every 2 s
    python tools/bbc_run.py --play build/bbc/sn_test2.ssd
"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from mkssd import SsdFile, write_ssd  # noqa: E402

acme = os.environ.get("ACME") or r"C:\app\acme\acme.exe"
out = ROOT / "build" / "bbc"
out.mkdir(parents=True, exist_ok=True)
spike = ROOT / "src" / "bbc" / "spike"
which = sys.argv[1] if len(sys.argv) > 1 else "1"

if which == "2":
    import bbc_genmusic as G
    import genpokey as gp
    subprocess.run([sys.executable, str(ROOT / "tools" / "bbc_genmusic.py"), str(out / "music_bbc.asm")], check=True)
    tick_hz, init_writes, ticks, loop_start, loop_len = gp.emulate(gp.TUNE)
    ni, nl = loop_start + 1, loop_len
    frames = gp.render_voices(tick_hz, init_writes, ticks, ni + 3 * nl, [k / tick_hz for k in range(ni + 3 * nl)])
    insts = {}
    for row in frames[:ni] + frames[ni + nl:ni + 2 * nl]:
        for r in row:
            insts.setdefault((r[5], r[6]), len(insts))

    def first_note(vi: int, sr_want=None):
        for k in range(ni + nl):
            wc, hz, lvl, gate, rt, ad, sr = frames[k][vi]
            if wc and wc != "noise" and rt and hz >= gp.MIN_TONE_HZ and (sr_want is None or sr == sr_want):
                g = 0
                while frames[k + g][vi][3]:
                    g += 1
                return G.period(gp.quant_pitch(hz)), insts[(ad, sr)], g, hz, (ad, sr)

    na, ia, ga, hza, ea = first_note(0, 0x00)
    nb, ib, gb, hzb, eb = first_note(2)
    fr = lambda g: max(1, int(round(g * G.BBC_VBI_HZ / tick_hz)))
    ga, gb = fr(ga), fr(gb)
    print(f"note A (voice 1): {hza:.1f} Hz -> N={na}, AD/SR {ea[0]:02x}/{ea[1]:02x}, gate {ga} frame(s)")
    print(f"note B (voice 3): {hzb:.1f} Hz -> N={nb}, AD/SR {eb[0]:02x}/{eb[1]:02x}, gate {gb} frame(s)")
    (spike / "sn_test2_params.asm").write_text(
        f"N_A = {na}\nN_B = {nb}\nINST_A = {ia}\nINST_B = {ib}\nGATE_A = {ga}\nGATE_B = {gb}\n", encoding="ascii")
    cmd = [acme, "-I", str(ROOT / "src"), "-I", str(out), "-DPLATFORM=2", "-o", str(out / "sn_test2.bin"), "-f", "plain",
           "sn_test2.asm"]
    subprocess.run(cmd, cwd=spike, check=True)
    code = (out / "sn_test2.bin").read_bytes()
    write_ssd(out / "sn_test2.ssd", [SsdFile("!BOOT", code, 0x1100, 0x1100)], title="SNTEST2", boot_opt=2)
    print("wrote", out / "sn_test2.ssd", len(code), "bytes")
else:
    subprocess.run([acme, "-o", str(out / "sn_test.bin"), "-f", "plain", "sn_test.asm"], cwd=spike, check=True)
    code = (out / "sn_test.bin").read_bytes()
    write_ssd(out / "sn_test.ssd", [SsdFile("!BOOT", code, 0x1100, 0x1100)], title="SNTEST", boot_opt=2)
    print("wrote", out / "sn_test.ssd", len(code), "bytes")
