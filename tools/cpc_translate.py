#!/usr/bin/env python3
"""SM83 -> Z80 source translation for assembling the GBC game code with RGBDS (tools/cpc_game.py).

RGBDS only knows SM83, but most opcodes are the same on the Z80. The instructions that differ are
rewritten:  ldh / ld a,[nn] / ld [nn],a -> `db $3A/$32 : dw nn`;  [hl+] / [hl-] -> access + inc/dec;
swap a -> 4 x rlca, and a;  reti -> ei, ret;  writes to the MBC bank register -> call SetBank;  WRAM /
VRAM bank selects -> dropped.  Any other hardware register is an error.  Flag use after the rotates
that differ (rlca / rla / rrca / rra clearing Z on the SM83) does not occur in these sources.
"""
import re

INSTR = re.compile(r'^(\s*(?:[\w.\@]+::?\s+|\.[\w\@]+\s+(?=(?:ld|ldh|swap|reti|stop)\b))?)'
                   r'(ld|ldh|swap|reti|stop)\b\s*(.*?)\s*$', re.I)
REGMEM = {"hl", "bc", "de", "hl+", "hl-", "hli", "hld", "c"}
DROP_REGS = {"rSVBK", "rVBK"}


def split_comment(line):
    quote = False
    for i, ch in enumerate(line):
        if ch == '"':
            quote = not quote
        elif ch == ";" and not quote:
            return line[:i], line[i:]
    return line, ""


def mem(op):
    """'[x]' -> x, else None."""
    op = op.strip()
    return op[1:-1].strip() if op.startswith("[") and op.endswith("]") else None


def rewrite(op, args):
    """Replacement instruction lines, or None to keep the line."""
    if op == "reti":
        return ["ei", "ret"]
    if op == "stop":
        raise ValueError("stop")
    if op == "swap":
        if args.lower() != "a":
            raise ValueError("swap " + args)
        return ["rlca", "rlca", "rlca", "rlca", "and a"]
    parts = [p.strip() for p in args.split(",", 1)]
    if len(parts) != 2:
        return None
    dst, src = parts
    dm, sm = mem(dst), mem(src)
    for m, other, load in ((dm, src, False), (sm, dst, True)):
        if m is None:
            continue
        low = m.lower().replace(" ", "")
        if low in ("hl+", "hli", "hl-", "hld"):
            step = "inc hl" if low in ("hl+", "hli") else "dec hl"
            acc = "ld %s, [hl]" % other if load else "ld [hl], %s" % other
            return [acc, step]
        if low in REGMEM:
            if op == "ldh":
                raise ValueError("ldh [c]")
            return None
        if m == "rROMB0":
            if other.lower() != "a":
                raise ValueError("bank write from " + other)
            return ["call SetBank"]
        if m in DROP_REGS:
            return []
        if re.match(r"r[A-Z]", m):
            raise ValueError("hardware register " + m)
        if other.lower() == "sp":
            raise ValueError("ld [nn], sp")
        if other.lower() != "a":
            raise ValueError("%s with %s" % (m, other))
        return ["db $%02X" % (0x3A if load else 0x32), "dw " + m]
    if op == "ldh":
        raise ValueError("ldh " + args)
    return None


def translate(text, name):
    out = []
    for n, line in enumerate(text.split("\n"), 1):
        code, comment = split_comment(line)
        m = INSTR.match(code)
        if not m:
            out.append(line)
            continue
        label, op, args = m.group(1), m.group(2).lower(), m.group(3)
        try:
            new = rewrite(op, args)
        except ValueError as e:
            raise SystemExit("cpc_translate: %s:%d: %s: %r" % (name, n, e, line))
        if new is None:
            out.append(line)
            continue
        # keep one output line per source line, so assembler errors still point at the source
        lead = label.rstrip() + " " if label.strip() else (label or "    ")
        out.append((lead + " :: ".join(new) + ("  " + comment if comment else "")) if new
                   else label.rstrip() + comment)
    return "\n".join(out)
