"""Compare what the compiler made of our modules with Acorn's Panos 1.40, procedure by procedure.

compare.py [-v] [MODULE...]    -v shows the differences

A procedure's comment in the source says where Acorn's is, as `Acorn: 0174C`. A module's says its
number, as `module 36`. A procedure is the same if all its bytes are, and if each entry of the link
table that it uses leads to the same procedure."""

import difflib
import pathlib
import re
import sys

import acorn
from acorn import HERE, image
from aof import CODE, Aof
from m2 import OUT

CODE_AREA, DATA_AREA = 1, 2
NUMBER = re.compile(r'module (\d+)')
PROCEDURE = re.compile(r'Acorn: ([0-9A-F]{5})\b.*?\*\)\s*PROCEDURE\s+(\w+)', re.S)
START = re.compile(r'Start, at Acorn: ([0-9A-F]{5})')


class Source:
    """What the comments of a module say: its number, and the address of each procedure."""

    def __init__(self, path):
        text = path.read_text('latin1')
        self.name = path.stem
        self.number = int(NUMBER.search(text)[1])
        self.at, self.line = {}, {}
        place = 0
        for found in PROCEDURE.finditer(text):
            between = text[found.start() : found.end()]
            assert between.count('Acorn:') == 1, between[:200]
            self.at[found[2]] = int(found[1], 16)
            self.line[found[2]] = text.count('\n', 0, found.end()) + 1


def sources():
    from procedure import module_sources

    return {source.name: source for source in map(Source, module_sources())}


class Memory:
    """Enough of an image for the disassembler."""

    def __init__(self, mem):
        self.mem = mem


class Module:
    unconfirmed = {}  # names of procedures that aren't written yet, and where they must be

    def __init__(self, source, everything, folder=OUT):
        self.source, self.everything = source, everything
        self.aof = Aof((folder / f'{source.name}.aof').read_bytes())
        self.code = bytes(self.aof.areas[CODE_AREA])
        self.names = {at: name for name, at in self.aof.symbols.items()}
        self.start, self.end = acorn.module_range(source.number)
        self.theirs = acorn.split(image(), self.start, self.end)
        self.ours = acorn.split(Memory(self.code + bytes(32)), 0, len(self.code))
        self.names_there = {
            a: f'{s.name}.{n}' for s in everything.values() for n, a in s.at.items()
        }

    def our_link(self, index):
        """The address in Acorn's program that an entry of our link table should lead to."""
        what = self.aof.links[index]
        if what[0] == 'local':
            name = self.names.get(what[1], '?')
            return self.source.at.get(name), f'{self.source.name}.{name}'
        if what[0] == 'data':
            module = self.everything.get(what[1])
            return (
                acorn.data_range(module.number)[0] + what[3] if module else None
            ), f'{what[1]}.{what[2]}'
        if what[0] == 'import':
            module = self.everything.get(what[1])
            return (module.at.get(what[2]) if module else None), f'{what[1]}.{what[2]}'
        return None, str(what)

    def their_link(self, index):
        kind, value = acorn.link(self.source.number, index)
        if kind == 4:
            for source in self.everything.values():
                if acorn.data_range(source.number)[0] == value:
                    return value, f'{source.name}.data'
        known = {a: n for n, a in Module.unconfirmed.items()}
        name = (
            self.names_there.get(value) or known.get(value, f'P{value:05X}')
            if kind == 'code'
            else f'{kind}:{value:X}'
        )
        return value, name

    def text(self, body, start, link):
        """Instructions with names in place of links, and branches from the start of the procedure."""
        out = []
        mem = image().mem if body is self.theirs.get(start) else self.code
        for at, _, text in body:
            if text.startswith('BSR'):
                to = int(text.split("H'")[1], 16)
                if mem[to] != acorn.ENTER:
                    text = 'BSR to a failed check'
            text = re.sub(
                r"\*[+-]\d+(:\w)?\s*; H'([0-9A-F]+)",
                lambda m: f'+{int(m[2], 16) - start}{m[1] or ""}',
                text,
            )
            text = re.sub(r'EXT\((\d+)\)', lambda m: self.known_as(*link(int(m[1]))), text)
            out.append((at - start, text))
        return out

    def known_as(self, address, name):
        """One name for a place, even if a definition gives it two."""
        return self.names_there.get(address, name) if name.split('.')[-1] != 'data' else name

    def links_used(self, body):
        return [int(i) for _, _, t in body for i in re.findall(r'EXT\((\d+)\)', t)]

    def same(self, name, our_at, their_at):
        """Whether two procedures have the same bytes and the same meaning of their links."""
        ours, theirs = self.ours[our_at], self.theirs[their_at]
        size = ours[-1][0] + ours[-1][1] - our_at
        for index in self.links_used(ours):  # to learn the names of what isn't written yet
            self.same_link(index)
        if self.code[our_at : our_at + size] != bytes(image().mem[their_at : their_at + size]):
            return False
        if size != theirs[-1][0] + theirs[-1][1] - their_at:
            return False
        for index in self.links_used(ours):
            if not self.same_link(index):
                return False
        return True

    def same_link(self, index):
        """Whether an entry of the link table is right. If the module that it leads to isn't written yet,
        it is enough that the same name always leads to the same place."""
        (address, name), (there, _) = self.our_link(index), self.their_link(index)
        if address is None:
            address = Module.unconfirmed.setdefault(name, there)
        return address == there

    def pairs(self):
        """[(name, our address, their address)], by the comments, and then the start of the module."""
        out = []
        for name, at in self.source.at.items():
            out.append((name, self.aof.symbols.get(name), at))
        body = '_' + self.source.name
        out.append((body, self.aof.symbols.get(body), max(self.theirs, default=None)))
        return out

    def like(self, our_at, their_at):
        """Whether two procedures differ only in the numbers of their links."""
        ours, theirs = self.ours[our_at], self.theirs[their_at]
        return [k for _, k, _ in ours] == [k for _, k, _ in theirs] and self.text(
            theirs, their_at, self.their_link
        ) == self.text(ours, our_at, self.our_link)

    def difference(self, our_at, their_at):
        a = self.text(self.theirs[their_at], their_at, self.their_link)
        b = self.text(self.ours[our_at], our_at, self.our_link)
        plain = lambda t: [
            re.sub(r'\+\d+(:\w)?', '+', x) if re.match(r'B[A-Z]+ ', x) else x for _, x in t
        ]
        out = []
        for tag, i, j, k, l in difflib.SequenceMatcher(
            None, plain(a), plain(b), autojunk=False
        ).get_opcodes():
            if tag == 'equal':
                shown = a[i:j] if j - i < 5 else a[i : i + 2] + [('', '...')] + a[j - 2 : j]
                out += [f'       {x} {t}' for x, t in shown]
            else:
                out += [f'  1.4  {x} {t}' for x, t in a[i:j]] + [
                    f'  ours {x} {t}' for x, t in b[k:l]
                ]
        return '\n'.join(out)

    def compare_data(self):
        """Where the data differ, as [(offset, theirs, ours)]."""
        ours, r = self.aof.areas[DATA_AREA], image()
        start, end = acorn.data_range(self.source.number)
        out = (
            []
            if (len(ours) + 15) & -16 >= end - start >= len(ours)
            else [('size', end - start, len(ours))]
        )
        for at in range(0, min(len(ours), end - start) & -4, 4):
            what, word = (
                self.aof.addresses.get((DATA_AREA, at)),
                int.from_bytes(ours[at : at + 4], 'little'),
            )
            if what and what[0] == 'area':
                word = what[1] + {CODE_AREA: self.start, DATA_AREA: start}.get(what[2], 0)
            if what and what[0] == 'local':
                continue
            if word != r.u32(start + at):
                out.append((at, f'{r.u32(start + at):X}', f'{word:X}'))
        return out


def main(arguments):
    show = '-v' in arguments
    everything = sources()
    wanted = [a for a in arguments if a != '-v'] or [
        n for n in everything if (HERE / 'mod' / f'{n}.mod').exists()
    ]
    total = good = 0
    for name in wanted:
        if not (OUT / f'{name}.aof').exists():
            print(f'{name}: not compiled')
            continue
        module = Module(everything[name], everything)
        results = []
        for procedure, ours, theirs in module.pairs():
            if theirs not in module.theirs or ours not in module.ours:
                results.append((procedure, theirs, ours, None))
                continue
            results.append((procedure, theirs, ours, module.same(procedure, ours, theirs)))
        listed = {t for _, t, _, _ in results}
        missing = [a for a in module.theirs if a not in listed]
        same = sum(bool(x[3]) for x in results)
        whole = module.code == bytes(image().mem[module.start : module.start + len(module.code)])
        data = module.compare_data()
        print(
            f'{name}: {same} of {len(module.theirs)} the same'
            + (', code identical' if whole else '')
            + (f', data differ at {data[:6]}' if data else ', data identical')
        )
        if missing:
            print('  not in the source:', ' '.join(f'{a:05X}' for a in missing))
        for procedure, theirs, ours, ok in results:
            if not ok:
                only_links = ok is False and module.like(ours, theirs)
                print(
                    f'  {procedure} {theirs or 0:05X}: '
                    + (
                        'missing'
                        if ok is None
                        else 'the same but for its link numbers'
                        if only_links
                        else 'different'
                        if module.difference(ours, theirs).count('ours')
                        else 'the same but for the size of a branch'
                    )
                )
                if show and ok is False and not only_links:
                    print(module.difference(ours, theirs))
        total += len(module.theirs)
        good += same
    if show and Module.unconfirmed:
        print(
            'not written yet:',
            ', '.join(f'{n} {a:05X}' for n, a in sorted(Module.unconfirmed.items())),
        )
    print(f'{good} of {total} procedures are the same')


if __name__ == '__main__':
    main(sys.argv[1:])
