"""Read the public names from the loader's table (LinkTable) in a Panos image."""


def text(r, a):
    if not 0 < a < r.linktab:
        return None
    n = r.mem[a]
    s = bytes(r.mem[a + 1 : a + 1 + n])
    return s.decode() if 0 < n < 40 and s.isascii() and s.decode().isidentifier() else None


def public(r):
    """-> {code address: (module, name)}, {data address: (module, name)}. X names are the signalling versions."""
    # A procedure cell is next, name, descriptor, descriptor; the descriptors are relocated as code items (mode 1).
    pc = {
        a: text(r, r.u32(a + 4))
        for a in range(r.base[3], r.linktab - 12, 4)
        if r.reloc_at.get(a + 8) == 1 and r.reloc_at.get(a + 4) in (2, 3) and text(r, r.u32(a + 4))
    }
    out, data, seen = {}, {}, set()
    for a in range(
        r.base[3], r.linktab - 12, 4
    ):  # a module cell: next, name, data chain, code chain
        mod = text(r, r.u32(a + 4)) if r.reloc_at.get(a + 4) in (2, 3) else None
        if not mod or a in pc or r.u32(a + 12) not in pc:
            continue
        p = r.u32(a + 12)
        while p in pc:
            seen.add(p)
            for off, pre in ((8, ''), (12, 'X')):
                if r.reloc_at.get(p + off) == 1:
                    out.setdefault(r.proc(r.u32(p + off)), (mod, pre + pc[p]))
            p = r.u32(p)
        p = r.u32(a + 8)
        while r.reloc_at.get(p + 4) in (2, 3) and text(r, r.u32(p + 4)):
            data[r.u32(p + 8)] = (mod, text(r, r.u32(p + 4)))
            p = r.u32(p)
    assert seen == set(pc), (len(seen), len(pc))
    return out, data


VECTORS = 0x17C58, 284  # Panos 1.40: the real descriptors, indexed by the vector number


def public14(r):
    """Names in Panos 1.4. A cell holds two vectors instead of descriptors: a vector is a false descriptor that
    lands on CXP 34 in low memory, and the dispatcher (module 29) recovers its number from MOD and PC."""
    base, count = VECTORS
    out, vec = {}, {}
    cells = {
        a: text(r, r.u32(a + 4))
        for a in range(r.base[3], r.linktab - 12, 4)
        if r.reloc_at.get(a + 4) in (2, 3)
    }
    cells = {a: n for a, n in cells.items() if n}
    pointed = {r.u32(a) for a in cells}
    for a, mod in cells.items():
        p = r.u32(a + 12)  # a module cell's code chain
        if r.reloc_at.get(a + 12) not in (2, 3) or p not in cells:
            continue
        while p in cells:
            i, j = [
                ((r.u32(p + o) >> 16) - 0x333) * 16 + (r.u32(p + o) & 0xFFFF) - 0x314
                for o in (8, 12)
            ]
            if 0 <= i < count:
                vec.setdefault(i, (mod, cells[p]))
                out.setdefault(r.proc(r.u32(base + 4 * i)), (mod, cells[p]))
                if j != i:
                    vec[j] = (mod, 'X' + cells[p])
                    out.setdefault(r.proc(r.u32(base + 4 * j)), (mod, 'X' + cells[p]))
            p = r.u32(p)
    return out, vec


def owner(r, a):
    """Number of the module whose code holds this address."""
    return max((m for m in r.mods if m['code'] <= a), key=lambda m: m['code'])['no']


if __name__ == '__main__':
    import sys
    from collections import Counter, defaultdict
    from rif import Rif

    r = Rif(open(sys.argv[1], 'rb').read())
    o, d = public14(r) if '14' in sys.argv[1] else public(r)
    print(len(o), 'procedure names,', len(d), 'data names or vectors')
    by = defaultdict(Counter)
    for a, (m, n) in o.items():
        by[owner(r, a)][m] += 1
    for k in sorted(by):
        print(k, dict(by[k]))
