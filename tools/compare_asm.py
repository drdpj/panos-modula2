"""Compare what the assembler made of our modules with Acorn's Panos 1.40, byte by byte.

compare_asm.py [MODULE...]

A module's source says its number, as `module 5 of`, and where Acorn's tables are that go with it, as
`Area 3, NAME, at Acorn: 17BE0`. The number is the assembler's own: it doesn't keep the order. Each address in it, and each entry of its
link table, must lead to the same place as Acorn's."""

import re
import sys

import acorn
from acorn import HERE, image
from aof import Aof
from compare import sources
from m2 import OUT

IS_CODE, IS_READ, IS_EMPTY = 0x08, 0x01, 0x40  # bits of an area's flags


class Assembled:
    def __init__(self, name):
        text = (HERE / 'asm' / f'{name}.asm').read_text('latin1')
        self.name = name
        number = re.search(r'This is module (\d+)\s+of', text)
        self.number = int(number[1]) if number else 0  # one that has only data has none
        self.aof = Aof((OUT / f'{name}.aof').read_bytes())
        self.base = {}
        for area, flags in self.aof.flags.items():
            if flags & IS_CODE:
                self.code = area
                self.base[area] = image().mods[self.number - 1]['code']
            elif not flags & (IS_READ | IS_EMPTY) and re.search(r'DEFSB\s+data', text):
                self.base[area] = acorn.data_range(self.number)[0]
        for area, at in re.findall(r'Area (\d+), \w+, at Acorn: ([0-9A-F]{5})', text):
            self.base[int(area)] = int(at, 16)

    def descriptor(self, offset):
        return offset << 16 | self.number


class Everything:
    """Where all the names are, in Modula-2 or in assembler."""

    def __init__(self):
        self.sources = sources()
        self.assembled = {
            p.stem: Assembled(p.stem)
            for p in (HERE / 'asm').glob('*.asm')
            if (OUT / f'{p.stem}.aof').exists()
        }

    def procedure(self, module, name):
        """(the module's number, address)"""
        if module in self.assembled:
            it = self.assembled[module]
            return it.number, it.base[it.code] + it.aof.symbols.get(name, -1 << 20)
        source = self.sources.get(module)
        if not source:
            return 0, 0
        if name == '_' + module:
            return source.number, max(acorn.split(image(), *acorn.module_range(source.number)))
        return source.number, source.at.get(name, 0)

    def data(self, module, name, offset):
        owners = [a for a in self.assembled.values() if name in a.aof.data_symbols]
        it = self.assembled.get(module) or (owners[0] if owners and not module else None)
        if not (it or module):
            return 0
        if it and name in it.aof.data_symbols:
            area, at = it.aof.data_symbols[name]
            return it.base[area] + at + offset
        return acorn.data_range(self.sources[module].number)[0] + offset

    def word(self, it, what):
        """The value of a word that has an address in it."""
        if what[0] == 'area':
            return it.base.get(what[2], 0) + what[1]
        if what[0] == 'number':
            return what[1]
        if what[0] == 'local':
            return it.descriptor(what[1])
        number, at = self.procedure(what[1], what[2])
        if number:
            return (at - image().mods[number - 1]['code']) << 16 | number
        return -1

    def link(self, it, what):
        if what[0] == 'local':
            return it.base[it.code] + what[1]
        if what[0] == 'import':
            return self.procedure(what[1], what[2])[1]
        if what[0] == 'data':
            return self.data(*what[1:])
        return it.base.get(what[2], 0) + what[1]


def differences(it, everything):
    out = []
    mem = image().mem
    for area, content in it.aof.areas.items():
        if area not in it.base:
            out.append(f'area {area} has no known place')
            continue
        base = it.base[area]
        if it.aof.flags[area] & IS_EMPTY:
            continue
        addresses = {o: w for (a, o), w in it.aof.addresses.items() if a == area}
        for o, what in addresses.items():
            ours, theirs = everything.word(it, what), image().u32(base + o)
            if ours != theirs:
                out.append(
                    f'{base + o:05X} (area {area}+{o}): {theirs:X}, ours {ours:X} for {what}'
                )
        skip = {o + i for o in addresses for i in range(4)}
        wrong = [o for o, b in enumerate(content) if o not in skip and mem[base + o] != b]
        if wrong:
            o = wrong[0]
            out.append(
                f'{len(wrong)} bytes of area {area} differ, first at {base + o:05X} (+{o:X}): '
                f'{bytes(mem[base + o : base + o + 8]).hex(" ")}, ours {bytes(content[o : o + 8]).hex(" ")}'
            )
    if not it.number:
        return out
    source = everything.sources.get(it.name)
    for name, at in source.at.items() if source else ():  # as the definition module says
        ours = everything.procedure(it.name, name)[1]
        if ours != at:
            out.append(f'{name}: {at:05X}, ours {max(ours, 0):05X}')
    start, end = acorn.module_range(it.number)
    if end > start and end - start - len(it.aof.areas[it.code]) not in range(4):
        out.append(f'the code has {end - start} bytes, ours {len(it.aof.areas[it.code])}')
    for i, what in enumerate(it.aof.links):
        theirs = acorn.link(it.number, i)[1]
        if everything.link(it, what) != theirs:
            out.append(f'link {i}: {theirs:05X}, ours {everything.link(it, what):05X} for {what}')
    return out


def main(names):
    everything = Everything()
    bad = 0
    for name in names or sorted(everything.assembled):
        if name not in everything.assembled:
            print(f'{name}: not assembled')
            bad += 1
            continue
        found = differences(everything.assembled[name], everything)
        print(
            f'{name}: ' + ('identical' if not found else 'different\n  ' + '\n  '.join(found[:30]))
        )
        bad += bool(found)
    return bad


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
