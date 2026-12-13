#!/usr/bin/env python3
"""The CPC disk's packer, for cpc/game/unpack.inc (the menu's data and the intermission's map).

LZ with interlaced Elias gamma numbers, ZX0-like but not its format. Bits are read from bytes of the same
stream, high bit first. A number: 1, then while the next bit is 0, one more bit shifts into it.

  token 0: number = n, then n literal bytes
  token 1: number = hi (255 ends), a byte b, then the length - 1, whose first stop bit is b's bit 0;
           offset = (hi - 1) * 128 + b / 2 + 1
"""

END = 255
MAX_OFFSET = (END - 1) * 128


def _gamma_bits(n):
    return 2 * n.bit_length() - 1


def _matches(data):
    """Per position: [(length, offset)] of rising length, each with the nearest offset reaching it."""
    seen, out = {}, []
    for i in range(len(data)):
        found, best = [], 1
        for j in reversed(seen.get(data[i:i + 2], ())):
            if i - j > MAX_OFFSET:
                break
            k = 0
            while i + k < len(data) and data[j + k] == data[i + k]:
                k += 1
            if k > best:
                best = k
                found.append((k, i - j))
        out.append(found)
        seen.setdefault(data[i:i + 2], []).append(i)
    return out


def _parse(data):
    """Cheapest tokens: [(length, offset or 0 for literals)]."""
    n = len(data)
    matches = _matches(data)
    cost, step = [0] * (n + 1), [None] * n
    runs = list(range(1, 65)) + [96, 128, 192, 256]
    for i in range(n - 1, -1, -1):
        best, how = None, None
        for length in runs:
            if i + length > n:
                break
            c = 1 + _gamma_bits(length) + 8 * length + cost[i + length]
            if best is None or c < best:
                best, how = c, (length, 0)
        low = 2
        for length, offset in matches[i]:
            c = 1 + _gamma_bits((offset - 1) // 128 + 1) + 7
            for k in range(low, length + 1):
                v = c + _gamma_bits(k - 1) + cost[i + k]
                if v < best:
                    best, how = v, (k, offset)
            low = length + 1
        cost[i], step[i] = best, how
    i = 0
    while i < n:
        yield step[i]
        i += step[i][0]


class _Writer:
    def __init__(self):
        self.out = bytearray()
        self.at, self.used = 0, 8

    def bit(self, b):
        if self.used == 8:
            self.at, self.used = len(self.out), 0
            self.out.append(0)
        self.out[self.at] |= b << (7 - self.used)
        self.used += 1

    def data_bits(self, n):
        """A number's bits below its top one, each after a 0, then the 1 that stops."""
        for i in range(n.bit_length() - 2, -1, -1):
            self.bit(0)
            self.bit(n >> i & 1)
        self.bit(1)


def pack(data):
    data = bytes(data)
    w = _Writer()
    i = 0
    for length, offset in _parse(data):
        if not offset:
            w.bit(0)
            w.data_bits(length)
            w.out += data[i:i + length]
        else:
            w.bit(1)
            w.data_bits((offset - 1) // 128 + 1)
            n = length - 1
            w.out.append(((offset - 1) % 128) << 1 | (n == 1))
            if n > 1:                               # the first 0 is in the offset byte
                top = n.bit_length() - 2
                for k in range(top, -1, -1):
                    if k != top:
                        w.bit(0)
                    w.bit(n >> k & 1)
                w.bit(1)
        i += length
    w.bit(1)
    w.data_bits(END)
    packed = bytes(w.out)
    assert unpack(packed)[0] == data, "cpc_pack: round trip failed"
    return packed


def unpack(packed):
    """-> (data, the most the output ever leads the input read: what unpacking in place must allow)."""
    at, bits = 0, []
    out = bytearray()
    lead = 0

    def byte():
        nonlocal at
        at += 1
        return packed[at - 1]

    def bit():
        if not bits:
            b = byte()
            bits.extend(b >> (7 - k) & 1 for k in range(8))
        return bits.pop(0)

    def number(n=1):
        while not bit():
            n = n * 2 + bit()
        return n

    while True:
        if not bit():
            for _ in range(number()):
                out.append(byte())
                lead = max(lead, len(out) - at)
        else:
            hi = number()
            if hi == END:
                return bytes(out), lead
            b = byte()
            offset = (hi - 1) * 128 + (b >> 1) + 1
            n = 1 if b & 1 else number(2 + bit())
            for _ in range(n + 1):
                out.append(out[-offset])
                lead = max(lead, len(out) - at)
