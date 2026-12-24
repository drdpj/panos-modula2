"""Read an Acorn 32016 relocatable image (RIF), as loaded by Panos's own Loader module."""

import struct

F = 'magic entry modules links r_code r_pure r_read r_write r_uninit r_symcode r_symdata strings pure read write uninit'.split()
up = lambda n, g: (n + g - 1) // g * g


class Rif:
    """mem holds pure, read-only (link table last) and writeable sections from address 0, as after loading."""

    def __init__(s, data):
        s.h = h = dict(zip(F, struct.unpack('<16I', data[:64])))
        assert h['magic'] == 0x22331480
        mt, lt = up(h['modules'], 2) * 2, up(h['links'], 8) // 2
        o = 128
        nib = lambda at, i: data[at + i // 2] >> 4 * (i & 1) & 15
        mr = [nib(o, i) for i in range(h['modules'] * 4)]
        lr = [nib(o + mt, i) for i in range(h['links'])]
        p = o + mt + lt
        s.relocs = []
        counts = [h[k] for k in F[4:11]]
        for mode, n in enumerate(counts, 1):
            s.relocs += [(mode, x) for x in struct.unpack(f'<{n}I', data[p : p + 4 * n])]
            p += 4 * n
        s.strings = data[p : p + h['strings']]
        p += h['strings']
        prefix = p
        mods = [
            struct.unpack('<4I', data[p + 16 * i : p + 16 * i + 16]) for i in range(h['modules'])
        ]
        p += 16 * h['modules']
        s.start = p
        P, R, W = up(h['pure'], 16), up(h['read'] + 4 * h['links'], 16), up(h['write'], 16)
        s.size = P + R + W
        assert p + s.size == len(data), (p + s.size, len(data))
        s.base = {0: 0, 1: 0, 2: 0, 3: P, 4: P + R, 5: P + R + W}
        s.mem = bytearray(data[p:])
        s.pure, s.ro_end = h['pure'], P + h['read']
        s.linktab = P + h['read']
        fix = lambda v, m: (v + s.base[m]) & 0xFFFFFFFF
        s.mods = [
            dict(
                sb=fix(a, mr[4 * i]),
                link=fix(b, mr[4 * i + 1]),
                code=fix(c, mr[4 * i + 2]),
                no=i + 1,
            )
            for i, (a, b, c, _) in enumerate(mods)
        ]
        s.reloc_at = {}
        for mode, x in s.relocs:
            a = x - p
            s.reloc_at[a] = mode
            (v,) = struct.unpack_from('<I', s.mem, a)
            if mode in (2, 3, 4, 5):
                struct.pack_into('<I', s.mem, a, fix(v, mode))
        s.links = []
        for i in range(h['links']):
            (v,) = struct.unpack_from('<I', s.mem, s.linktab + 4 * i)
            s.links.append((lr[i], fix(v, lr[i]) if lr[i] in (2, 3, 4, 5) else v))
            s.reloc_at[s.linktab + 4 * i] = lr[i]
            if lr[i] in (2, 3, 4, 5):
                struct.pack_into('<I', s.mem, s.linktab + 4 * i, s.links[-1][1])
        s.entry = s.proc(h['entry'])

    def u32(s, a):
        return struct.unpack_from('<I', s.mem, a)[0]

    def proc(s, desc):
        """Address of a procedure descriptor: module number in the low half, offset in the high."""
        return s.mods[(desc & 0xFFFF) - 1]['code'] + (desc >> 16)

    def pstr(s, a):
        return bytes(s.mem[a + 1 : a + 1 + s.mem[a]]).decode('latin1')


if __name__ == '__main__':
    import sys

    r = Rif(open(sys.argv[1], 'rb').read())
    print({k: hex(v) for k, v in r.h.items()})
    print('bases', {k: hex(v) for k, v in r.base.items()}, 'entry', hex(r.entry))
    for m in r.mods:
        print(m['no'], *(f'{k}={m[k]:x}' for k in ('sb', 'link', 'code')))
