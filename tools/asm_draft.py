"""asm_draft.py NUMBER [NOTES]: source for Acorn's assembler from one of the modules of Panos that were
written in it.

It follows the code from where it can be entered, so that texts and tables come out as data. NOTES is
a Python file that gives names and comments:

    names = {address: name}       labels
    data = {offset: name}         what is at offsets from SB
    links = {number: name}        what the module uses of others
    notes = {address: comment}    before an instruction, or after it if it begins with '; '
    entries = [address]           more places where code begins
    texts = [address]             more texts, with their length in front
    bytes = {address: (size, how many)}  tables of numbers
    chars = {address: (size, how many)}  tables of short texts
    fields = [(from, to, {operand: name})]  names for operands in a part of the code"""

import re
import runpy
import sys

from acorn import image, link, module_range
from procs import ins

STOPS = ('BR ', 'RXP', 'RET ', 'RETT', 'JUMP', 'CXP EXT(handler)')
NUMBER = r"-?(?:H')?[0-9A-F]+"


def constant(text):
    """A number as the assembler wants it."""
    if "H'" in text:
        return '#x' + text.replace("H'", '')
    return text


class Draft:
    def __init__(self, number, notes):
        self.r, self.number = image(), number
        self.start, self.end = module_range(number)
        self.names = dict(notes.get('names', {}))
        self.data = notes.get('data', {})
        self.links = notes.get('links', {})
        self.notes = notes.get('notes', {})
        self.code, self.texts, self.tables, self.zero_ended = {}, {}, {}, set()
        for at in notes.get('texts', []):
            self.text_at(at)
        self.bytes = notes.get('bytes', {})
        self.fields = notes.get('fields', [])
        self.chars = notes.get('chars', {})
        self.bytes.update(self.chars)
        self.follow([*self.entries(), *notes.get('entries', [])])
        self.follow_gaps()

    def entries(self):
        """Where other modules, or tables, say that this one can be entered."""
        r = self.r
        places = {v >> 16 for k, v in r.links if k == 1 and v & 0xFFFF == self.number}
        for at, mode in r.reloc_at.items():
            if mode == 1 and r.u32(at) & 0xFFFF == self.number:
                places.add(r.u32(at) >> 16)
        return sorted(self.start + p for p in places)

    def text_at(self, at):
        self.texts[at] = 1 + self.r.mem[at]

    def follow(self, queue):
        while queue:
            at = queue.pop()
            while self.start <= at < self.end and not any(
                at in known for known in (self.code, self.texts, self.bytes)
            ):
                ((_, size, text),) = ins(self.r, at, 1)
                if text == '???' or (text.startswith('.byte') and 'MOVMD' not in text):
                    break
                self.code[at] = size, text
                for m in re.finditer(r"; H'([0-9A-F]+)", text):
                    target = int(m[1], 16)
                    if text.startswith(('MOVZBD *', 'ADDR *')) and 'TOS' in text:
                        self.maybe_text(at, size, target)
                    elif text.startswith(('ADDR', 'MOV', 'CHECK')):
                        self.names.setdefault(target, f'L_{target:05X}')
                    elif not text.startswith('CASE'):
                        queue.append(target)
                        self.names.setdefault(target, f'L_{target:05X}')
                if text.startswith('CASE'):
                    queue += self.table(at, size, text)
                    break
                if text.startswith(STOPS):
                    break
                at += size

    def follow_gaps(self):
        """What nothing leads to is code too, but for the odd byte at the end."""
        at = self.start
        while at < self.end:
            if at not in self.code and at not in self.texts and at not in self.tables:
                if not any(self.r.mem[at : self.end]):
                    return
                if at not in self.bytes and self.r.mem[at]:
                    self.follow([at])
            at += self.size(at)

    def size(self, at):
        if at in self.code:
            return self.code[at][0]
        if at in self.texts:
            return self.texts[at]
        if at in self.tables:
            return self.tables[at][1] * len(self.tables[at][2])
        if at in self.bytes:
            return self.bytes[at][0] * self.bytes[at][1]
        return 1

    def maybe_text(self, at, size, target):
        """MOVZBD text, TOS and ADDR text + 1, TOS are for a text with its length in front;
        ADDR text, TOS alone is for one that ends with a zero."""
        mem = self.r.mem
        if not self.start <= target < self.end:
            return
        if mem[at] == 0xCE:
            self.text_at(target)
            self.names.setdefault(target, f'T_{target:05X}')
        elif (
            target - 1 not in self.texts and 32 <= mem[target] < 127 and 32 <= mem[target + 1] < 127
        ):
            self.texts[target] = mem.index(0, target) + 1 - target
            self.zero_ended.add(target)
            self.names.setdefault(target, f'T_{target:05X}')

    def table(self, at, size, text):
        """The table of a CASE: it goes on until the first place that it leads to."""
        width = 1 if text[4] == 'B' else 2
        begin = at + int(re.search(r'\*\+(\d+)', text)[1])
        places, here = [], begin
        while here < min([self.end, *(p for p in places if p > at)]) and (
            here == begin or here not in self.names
        ):
            value = int.from_bytes(self.r.mem[here : here + width], 'little', signed=True)
            places.append(at + value)
            here += width
        self.tables[begin] = at, width, places
        for p in places:
            self.names.setdefault(p, f'L_{p:05X}')
        self.names.setdefault(at, f'L_{at:05X}')
        self.names.setdefault(begin, f'J_{begin:05X}')
        return places

    def near(self, address):
        """A label, or one and a distance."""
        if address in self.names:
            return self.names[address]
        for at in self.texts:
            if at < address <= at + self.texts[at]:
                return f'{self.names[at]}+{address - at}'
        return f'?{address:05X}'

    def operand(self, text, target):
        """One operand in the assembler's way."""
        index = re.search(r'\[(R\d:[BWDQ])\]$', text)
        tail = f'[{index[1]}]' if index else ''
        body = text[: index.start()] if index else text
        if body.startswith('*'):
            return self.near(target) + tail
        if m := re.fullmatch(r'EXT\((\d+)\)(?:\+(\d+))?', body):
            name = self.links.get(int(m[1]), f'EXT{m[1]}')
            return name + (f'+{m[2]}' if m[2] and m[2] != '0' else '') + tail
        if m := re.fullmatch(rf'({NUMBER})\((\d+)\(SB\)\)', body):
            return f'{constant(m[1])}({self.data.get(int(m[2]), m[2])}(SB)){tail}'
        if m := re.fullmatch(r'(\d+)\(SB\)', body):
            return f'{self.data.get(int(m[1]), m[1])}(SB){tail}'
        if re.fullmatch('F[0-7]', body):
            return body
        if re.fullmatch(NUMBER, body):
            return '=' + constant(body)
        return re.sub(r"H'([0-9A-F]+)", r'#x\1', body) + tail

    def instruction(self, at, text):
        """An instruction in the assembler's way, as (what, operands)."""
        target = re.search(r"; H'([0-9A-F]+)", text)
        target = int(target[1], 16) if target else None
        text = text.split(';')[0].strip()
        what, _, rest = text.partition(' ')
        if what == '.byte':
            what, rest = 'MOVMD', re.search(r'; MOVMD (.*), \d+ bytes', self.code[at][1])[1] + ', 4'
            parts = rest.split(', ')
            return what, ', '.join([self.operand(p, None) for p in parts[:2]] + parts[2:])
        if what == 'SVC':
            return 'SVC', int(rest)
        if what.startswith('SKPS') and rest:
            return what, f'[{rest}]'
        if what in ('RXP', 'RET', 'RETT', 'ENTER', 'EXIT', 'SAVE', 'RESTORE'):
            return what, rest
        if not rest:
            return what, ''
        parts = re.split(r',\s*(?![^\[]*\])', rest)
        plain = (
            2 if what.startswith(('EXTS', 'INSS')) else 1 if what.startswith(('EXT', 'INS')) else 0
        )
        out = [self.operand(p, target) for p in parts]
        return what, ', '.join(
            o.lstrip('=') if i >= len(out) - plain else o for i, o in enumerate(out)
        )

    def lines(self):
        at = self.start
        while at < self.end:
            if at in self.notes and not self.notes[at].startswith('; '):
                yield from ('; ' + l if l else ';' for l in self.notes[at].split('\n'))
            if at in self.names:
                yield self.names[at]
            after = self.notes.get(at, '')
            after = f'\t{after}' if after.startswith('; ') else ''
            if at in self.code:
                size, text = self.code[at]
                what, rest = self.instruction(at, text)
                rest = self.with_fields(at, rest)
                if what == 'SVC':
                    yield f'\tSVC{after}'
                    yield f'\tDCB\t{rest}'
                else:
                    yield f'\t{what}\t{rest}{after}'.rstrip()
            elif at in self.texts:
                size = self.texts[at]
                ended = at in self.zero_ended
                text = bytes(self.r.mem[at + 1 - ended : at + size - ended]).decode('latin1')
                if ended:
                    yield f"\tDCB\t'{self.quoted(text)}', 0{after}"
                else:  # with these quotes, the length comes first
                    zero = self.r.mem[at + size] == 0
                    size += zero
                    yield f'\tDCS\t"{self.quoted(text)}"' + (', 0' if zero else '') + after
            elif at in self.tables:
                _, width, places = self.tables[at]
                size = width * len(places)
                base = self.names[self.tables[at][0]]
                for p in places:
                    yield f'\tDC{"BW"[width - 1]}\t{self.names[p]}-{base}'
            elif at in self.bytes:
                width, count = self.bytes[at]
                size = width * count
                for i in range(at, at + size, width):
                    if at in self.chars:
                        text = bytes(self.r.mem[i : i + width]).decode('latin1')
                        yield f"\tDCB\t'{self.quoted(text)}'"
                        continue
                    value = int.from_bytes(self.r.mem[i : i + width], 'little')
                    yield f'\tDC{"BWDD"[width - 1]}\t#x{value:X}'
            else:
                size = 1
                yield f'\tDCB\t#x{self.r.mem[at]:02X}{after}'
            at += size

    def with_fields(self, at, rest):
        for start, end, names in self.fields:
            if start <= at < end:
                parts = re.split(r', (?![^\[]*\])', str(rest))
                rest = ', '.join(names.get(p, p) for p in parts)
        return rest

    @staticmethod
    def quoted(text):
        return ''.join(c if ' ' <= c <= '~' and c not in '"*%' else f'*{ord(c):02X}' for c in text)


def columns(line):
    """Lays a line out: what to do at 8, operands at 16, and a comment at 48."""
    if not line.startswith('\t'):
        return line
    parts = line[1:].split('\t')
    out = ' ' * 8 + parts[0].ljust(8)
    out += parts[1] if len(parts) > 1 else ''
    return (out.ljust(47) + ' ' + parts[2]) if len(parts) > 2 else out.rstrip()


def main(number, notes=None):
    draft = Draft(int(number), runpy.run_path(notes) if notes else {})
    print('\n'.join(map(columns, draft.lines())))


if __name__ == '__main__':
    main(*sys.argv[1:])
