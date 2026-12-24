"""List every procedure in a Panos image, with its instructions, by splitting the code at ENTER...RXP."""

import re
from functools import lru_cache
from beebium.client.disassemble_ns32016 import _Decoder, _TruncatedError, _UndefinedError


def ins(r, a, n=1):
    """[(address, length, text)] for n instructions from a."""
    out = []
    while len(out) < n:
        try:
            t, k = _one(bytes(r.mem[a : a + 32]), a)
        except (_UndefinedError, _TruncatedError):
            t, k = '???', 1
        out.append((a, k, t))
        a += k
    return out


def _one(data, a):
    if data[0] == 0xE2:
        return f'SVC {data[1]}', 2  # Pandora takes the call's number from the byte after
    t, k = _Decoder(data, 0, len(data), a).decode()
    return t, k


def target(t):
    m = re.search(r"H'([0-9A-F]+)\s*$", t)
    return int(m[1], 16) if m and ';' in t else None


JUMP = re.compile(r'(BR|B[A-Z]{2}|BSR|ACB[BWD]) ')


def trace(r, start):
    """Follow every path from an entry. Returns {address: (length, text)} and local calls."""
    seen, todo, calls = {}, [start], set()
    while todo:
        a = todo.pop()
        while a not in seen and 0 <= a < r.base[3] + r.h['read']:
            ((_, k, t),) = ins(r, a)
            if t.startswith('???'):
                break
            if t.startswith('CASE'):
                size = {'B': 1, 'W': 2, 'D': 4}[t[4]]
                tab = re.search(r"; H'([0-9A-F]+)", t)
                seen[a] = (k, t)
                if tab:
                    tb = int(tab[1], 16)
                    q = tb
                    low = 1 << 30
                    while q < low and q - tb < 1024:
                        v = int.from_bytes(r.mem[q : q + size], 'little', signed=True)
                        d = a + v
                        if not tb < d < tb + 8192:
                            break
                        todo.append(d)
                        low = min(low, d)
                        q += size
                break
            seen[a] = (k, t)
            w = t.split()[0]
            if w == 'BSR':
                calls.add(target(t))
            elif JUMP.match(t) or w.startswith('ACB'):
                if target(t) is not None:
                    todo.append(target(t))
            if w in ('BR', 'RXP', 'RET', 'RETT', 'RETI', 'JUMP', 'BPT'):
                break
            a += k
    return seen, calls


def procedures(r, starts):
    """{entry: {address: (length, text)}}"""
    todo, out = set(starts), {}
    for m in r.links:
        if m[0] == 1 and m[1] & 0xFFFF and r.mem[r.proc(m[1])] == 0x82:
            todo.add(r.proc(m[1]))
    for a, m in r.reloc_at.items():
        if m == 1 and a < r.linktab and r.u32(a) & 0xFFFF and r.mem[r.proc(r.u32(a))] == 0x82:
            todo.add(r.proc(r.u32(a)))
    while todo:
        a = todo.pop()
        if a in out:
            continue
        body, calls = trace(r, a)
        out[a] = body
        todo |= {c for c in calls if c not in out}
        for x, (k, t) in body.items():  # CXPD/ADDR of a local procedure
            if t.startswith('ADDR *'):
                q = target(t)
                if q is not None and r.mem[q] == 0x82 and q not in out:
                    todo.add(q)
    return out


if __name__ == '__main__':
    import sys
    from rif import Rif
    from names import public, public14, owner

    r = Rif(open(sys.argv[1], 'rb').read())
    names, _ = (public14 if '14' in sys.argv[1] else public)(r)
    P = procedures(r, names)
    cov = set()
    for b in P.values():
        for a, (k, _) in b.items():
            cov |= set(range(a, a + k))
    print(len(P), 'procedures;', len(cov), 'of', r.pure, 'bytes of the pure section reached')
