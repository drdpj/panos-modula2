"""Read the object file (-aof) that Acorn's Modula-2 compiler or its assembler writes for one module."""

CODE, STRINGS = 2, 3
SIZES, STATIC_BASE, ENTRY, HANDLER = 0x0A, 0x0F, 0x10, 0x11
AREA_HEADER, SYMBOL, LINK, PLACE, BYTES, ADDRESS, END = 0x04, 0x05, 0x09, 0x06, 0x07, 0x0B, 0x02
KIND_NUMBER = 0
KIND_AREA, KIND_CODE, KIND_IMPORT_DATA, KIND_IMPORT_CODE, KIND_LOCAL_CODE = 1, 2, 3, 4, 5


class Aof:
    """name, compiler, symbols {name: code offset}, links [('import', module, name) or ('local', offset)],
    areas {number: bytearray}, addresses {(area, offset): what is put there}."""

    def __init__(self, data):
        self.data, self.at = data, 7
        self.symbols, self.data_symbols, self.links = {}, {}, []
        self.areas, self.flags, self.addresses = {}, {}, {}
        self.magic = data[:7]
        self.at = 11
        self.name, self.date, self.compiler = self.text(), self.text(), self.text()
        self.sizes = []
        if self.data[self.at] == SIZES:  # the assembler leaves them out
            self.at += 1
            self.sizes = [self.number() for _ in range(6)]
        self.records()

    def byte(self):
        self.at += 1
        return self.data[self.at - 1]

    def number(self):
        first = self.byte()
        if first < 0x80:
            return first
        if first < 0xC0:
            return (first & 0x3F) << 8 | self.byte()
        if first == 0xE0:  # a large one follows, with its lowest byte first
            return sum(self.byte() << 8 * i for i in range(4))
        raise ValueError(f'number that begins with {first:X} at {self.at:X}')

    def text(self):
        size = self.byte()
        self.at += size
        return self.data[self.at - size : self.at].decode('latin1')

    def records(self):
        area = offset = 0
        while True:
            start, tag = self.at, self.byte()
            if tag == END:
                return
            if tag == AREA_HEADER:
                flags = self.data[self.at : self.at + 4]
                self.at += 4
                self.byte()
                self.flags[len(self.areas) + 1] = flags[0]
                self.areas[len(self.areas) + 1] = bytearray(self.number())
                self.byte()
            elif tag == STATIC_BASE:
                if self.byte() == KIND_AREA:
                    self.static_base = self.byte(), self.number()
                else:  # a name in another module
                    self.static_base = self.number(), self.text(), self.text()
            elif tag == ENTRY:  # where the program begins
                self.entry = self.number()
            elif tag == HANDLER:
                self.handler = self.number()
            elif tag == SYMBOL:
                kind, where = self.byte(), self.number()
                if kind == KIND_CODE:
                    self.symbols[self.text()] = where
                else:
                    number = self.byte()
                    self.data_symbols[self.text()] = (number, where)
            elif tag == LINK:
                index, kind = self.number(), self.byte()
                self.links += [None] * (index + 1 - len(self.links))  # they need not be in order
                if kind == KIND_LOCAL_CODE:
                    self.links[index] = 'local', self.number()
                elif kind == KIND_IMPORT_CODE:
                    self.links[index] = 'import', self.text(), self.text()
                elif kind == KIND_IMPORT_DATA:
                    offset = self.number()
                    self.links[index] = 'data', self.text(), self.text(), offset
                elif kind == KIND_AREA:
                    self.links[index] = 'area', self.number(), self.byte()
                else:
                    raise ValueError(f'link of kind {kind} at {start:X}')
            elif tag == PLACE:
                area, offset = self.byte(), self.number()
            elif tag == BYTES:
                size = self.number()
                self.areas[area][offset : offset + size] = self.data[self.at : self.at + size]
                self.at += size
                offset += size
            elif tag == ADDRESS:
                kind = self.byte()
                if kind == KIND_NUMBER:
                    what = ('number', self.number())
                elif kind == KIND_AREA:
                    what = ('area', self.number(), self.byte())
                elif kind == KIND_LOCAL_CODE:
                    what = ('local', self.number())
                elif kind in (KIND_IMPORT_CODE, KIND_IMPORT_DATA):
                    what = ('import', self.text(), self.text())
                else:
                    raise ValueError(f'address of kind {kind} at {start:X}')
                self.addresses[area, offset] = what
                offset += 4
            else:
                raise ValueError(f'tag {tag:X} at {start:X}')


if __name__ == '__main__':
    import sys

    a = Aof(open(sys.argv[1], 'rb').read())
    print(a.name, a.date, a.compiler, a.sizes)
    print(a.symbols, a.data_symbols)
    for i, l in enumerate(a.links):
        print(i, l)
    print({k: len(v) for k, v in a.areas.items()})
    print(a.addresses)
