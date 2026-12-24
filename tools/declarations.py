"""Read the declarations of our Modula-2 modules: types, constants, variables and procedure headings.

This is for draft.py. It knows how the compiler lays out records and variables."""

import os
import pathlib
import re
import sys

if not os.environ.get('M2_TRACE'):
    sys.excepthook = lambda kind, e, _: print(
        f'{pathlib.Path(sys.argv[0]).name}: {kind.__name__}: {e}', file=sys.stderr
    )
HERE = pathlib.Path(__file__).resolve().parent.parent
WORD = 4


class Type:
    def __init__(self, kind, size=WORD, **more):
        self.kind, self.size, self.name = kind, size, None
        self.__dict__.update(more)

    def __repr__(self):
        return self.name or f'<{self.kind}>'


BASIC = {
    n: Type(n)
    for n in ('INTEGER', 'CARDINAL', 'BOOLEAN', 'WORD', 'ADDRESS', 'BITSET', 'PROC', 'REAL')
}
BASIC['CHAR'] = Type('CHAR', 1)
BASIC['BYTE'] = Type('BYTE', 1)
for _n, _t in BASIC.items():
    _t.name = _n
TOKEN = re.compile(
    r'\(\*.*?\*\)|"[^"\n]*"|\'[^\'\n]*\'|[0-9][0-9A-F]*[HBC]?(?![\w])|\d+|\w+|:=|\.\.|<=|>=|[^\s\w]',
    re.S,
)
KEY = {'END', 'BEGIN', 'PROCEDURE', 'VAR', 'CONST', 'TYPE', 'MODULE', 'EXPORT', 'IMPORT', 'FROM'}


LABELS = {}  # {id of a field in a variant of a record: the values that it is for}
SET_TYPES = []  # those that have been declared


class Var:
    def __init__(self, name, type_, by_var=False, open_=False, note=''):
        self.name, self.type, self.by_var, self.open, self.note = name, type_, by_var, open_, note

    @property
    def big(self):
        return (
            self.type.kind in ('array', 'record')
            and self.type.size > WORD
            or self.type.kind in ('array', 'record')
        )


class Heading:
    def __init__(self, name, parameters, result, address=None, outer=None):
        self.name, self.parameters, self.result = name, parameters, result
        self.address, self.outer, self.locals, self.module = address, outer, [], None
        self.guesses = {}

    def slots(self):
        """{offset from FP: (parameter, whether this is its count)}"""
        out, at = {}, 12
        for p in self.parameters:
            out[at] = (p, False)
            at += WORD
            if p.open:
                out[at] = (p, True)
                at += WORD
        return out


class Declarations:
    cache = {}

    def __init__(self, path):
        self.path = pathlib.Path(path)
        self.text = self.path.read_text('latin1')
        self.types, self.variables = dict(BASIC), []
        self.constants = {
            'MAXCARD': 0xFFFFFFFF,
            'MAXINT': 0x7FFFFFFF,
            'BITSPERWORD': 32,
            'BYTESPERWORD': 4,
        }
        self.procedures, self.imported, self.qualified = {}, {}, set()
        self.tokens = [(m.group(), m.start()) for m in TOKEN.finditer(self.text)]
        self.comments = []
        self.i, self.last_comment = 0, ''
        self.pending = []
        self.name = None
        self.module()

    @classmethod
    def definition(cls, name):
        if name not in cls.cache:
            path = HERE / 'def' / f'{name}.def'
            cls.cache[name] = None
            cls.cache[name] = cls(path) if path.exists() else None
        return cls.cache[name]

    # ---- tokens ----

    def peek(self, k=0):
        self.skip()
        if k == 0:
            return self.tokens[self.i][0] if self.i < len(self.tokens) else ''
        j, seen = self.i, 0
        while j < len(self.tokens):
            if not self.tokens[j][0].startswith('(*'):
                if seen == k:
                    return self.tokens[j][0]
                seen += 1
            j += 1
        return ''

    def skip(self):
        while self.i < len(self.tokens) and self.tokens[self.i][0].startswith('(*'):
            self.last_comment = self.tokens[self.i][0]
            self.i += 1

    def next(self):
        t = self.peek()
        self.i += 1
        return t

    def want(self, what):
        t = self.next()
        if t != what:
            at = self.tokens[self.i - 1][1]
            raise SyntaxError(
                f'{self.path.name}:{self.text.count(chr(10), 0, at) + 1}: {t!r} where {what!r} was expected'
            )

    def names(self):
        out = [self.next()]
        while self.peek() == ',':
            self.next()
            out.append(self.next())
        return out

    # ---- modules ----

    def module(self):
        while self.next() != 'MODULE':
            pass
        self.name = self.next()
        self.implementation = 'IMPLEMENTATION' in self.text[: self.text.index('MODULE')]
        if self.implementation:
            own = Declarations.definition(self.name)
            if own:
                self.types.update(own.types)
                self.constants.update(own.constants)
                self.variables += own.variables
                self.procedures.update(own.procedures)
                self.imported.update(own.imported)
        self.declarations(None)
        self.start = None
        if self.implementation and self.peek() == 'BEGIN':
            h = Heading('_' + self.name, [], None)
            h.module, h.start = self, self.tokens[self.i][1]
            h.body_start, h.body_end = h.start, self.text.rindex(f'END {self.name}')
            h.types, h.constants = self.types, self.constants
            self.start, self.procedures[h.name] = h, h

    def declarations(self, outer):
        while self.i < len(self.tokens):
            t = self.peek()
            if t == 'FROM':
                self.next()
                module = self.next()
                self.want('IMPORT')
                self.take(module, self.names())
            elif t == 'IMPORT':
                self.next()
                for n in self.names():
                    self.qualified.add(n)
                    self.imported[n] = (n, None)
            elif t == 'EXPORT':
                while self.next() != ';':
                    pass
            elif t == 'CONST':
                self.next()
                while self.peek() not in KEY and self.peek():
                    self.constant()
            elif t == 'TYPE':
                self.next()
                while self.peek() not in KEY and self.peek():
                    name = self.next()
                    if self.peek() == ';':
                        self.next()
                        self.types[name] = Type('ADDRESS')
                        self.types[name].name = name
                        continue
                    self.want('=')
                    old = self.types.get(name)
                    new = self.type()
                    if new.name is None:
                        new.name = name
                    self.types[name] = new
                    self.want(';')
            elif t == 'VAR':
                self.next()
                self.vars(self.variables if outer is None else outer.locals)
            elif t == 'PROCEDURE':
                self.procedure(outer)
            elif t == 'BEGIN' or t == 'END':
                return
            else:
                self.next()

    def take(self, module, names):
        other = Declarations.definition(module)
        for n in names:
            self.imported[n] = (module, n)
            if not other:
                continue
            if n in other.types:
                self.types[n] = other.types[n]
                for value, enum in other.constants.items():
                    if isinstance(enum, tuple) and enum[1] is other.types[n]:
                        self.constants[value] = enum
            if n in other.constants:
                self.constants[n] = other.constants[n]

    def constant(self):
        name = self.next()
        self.want('=')
        start = self.i
        self.constants[name] = self.expression()
        while self.peek() != ';':
            self.next()
        self.next()

    def expression(self):
        """The value of a constant expression, or None. Knows + - * and brackets."""
        value = self.term()
        while self.peek() in ('+', '-'):
            op, right = self.next(), self.term()
            if (
                None in (value, right)
                or isinstance(value, (str, tuple))
                or isinstance(right, (str, tuple))
            ):
                return None
            value = value + right if op == '+' else value - right
        return value

    def term(self):
        value = self.factor()
        while self.peek() in ('*', 'DIV'):
            op, right = self.next(), self.factor()
            if not isinstance(value, int) or not isinstance(right, int):
                return None
            value = value * right if op == '*' else value // right
        return value

    def factor(self):
        t = self.next()
        if t == '+':
            return self.factor()
        if t == '-':
            v = self.factor()
            return -v if v is not None else None
        if t == '(':
            v = self.expression()
            self.want(')')
            return v
        if t[0].isdigit():
            if t.endswith('H'):
                return int(t[:-1], 16)
            if t.endswith('B'):
                return int(t[:-1], 8)
            if t.endswith('C'):
                return chr(int(t[:-1], 8))
            return int(t)
        if t[0] in '"\'':
            return t[1:-1]
        if t in ('SIZE', 'TSIZE') and self.peek() == '(':
            self.next()
            found = self.types.get(self.next())
            self.want(')')
            return found.size if found else None
        v = self.constants.get(t)
        return v

    # ---- types ----

    def type(self):
        t = self.peek()
        if t == '(':
            self.next()
            e = Type('enum', values=[])
            for i, n in enumerate(self.names()):
                e.values.append(n)
                self.constants[n] = (i, e)
            self.want(')')
            return e
        if t == '[':
            self.next()
            low = self.expression()
            self.want('..')
            high = self.expression()
            self.want(']')
            if isinstance(low, tuple):
                return low[1]
            if isinstance(low, str):
                return BASIC['CHAR']
            size = WORD
            return Type('INTEGER' if low < 0 else 'CARDINAL', size, low=low, high=high)
        if t == 'ARRAY':
            self.next()
            bounds = [self.bounds()]
            while self.peek() == ',':
                self.next()
                bounds.append(self.bounds())
            self.want('OF')
            element = self.type()
            for low, high, index in reversed(bounds):
                size = (high - low + 1) * element.size
                element = Type(
                    'array', size, low=low, count=high - low + 1, element=element, index=index
                )
                element.size = (size + 3) & -4 if element.element.size == 1 else size
            return element
        if t == 'RECORD':
            return self.record()
        if t == 'POINTER':
            self.next()
            self.want('TO')
            p = Type('pointer', target=None, owner=self)
            if re.match(r'\w+$', self.peek()) and self.peek() not in (
                'ARRAY',
                'RECORD',
                'POINTER',
                'SET',
                'PROCEDURE',
            ):
                p.target_name = self.qualident()
            else:
                p.target = self.type()
            return p
        if t == 'SET':
            self.next()
            self.want('OF')
            SET_TYPES.append(Type('set', element=self.type()))
            return SET_TYPES[-1]
        if t == 'PROCEDURE':
            self.next()
            parameters = []
            if self.peek() == '(':
                self.next()
                while self.peek() != ')':
                    by_var = self.peek() == 'VAR'
                    if by_var:
                        self.next()
                    open_ = self.peek() == 'ARRAY'
                    if open_:
                        self.next()
                        self.want('OF')
                    parameters.append(Var('', self.type(), by_var, open_))
                    if self.peek() == ',':
                        self.next()
                self.next()
            result = None
            if self.peek() == ':':
                self.next()
                result = self.type()
            return Type('procedure', heading=Heading('', parameters, result))
        name = self.qualident()
        if name not in self.types:
            unknown = Type('WORD')  # the compiler will say so, too
            unknown.name = name
            return unknown
        return self.types[name]

    def qualident(self):
        name = self.next()
        while self.peek() == '.':
            self.next()
            module, name = name, self.next()
            other = Declarations.definition(module)
            if other and name in other.types:
                self.types[f'{module}.{name}'] = other.types[name]
            name = f'{module}.{name}'
        return name

    def bounds(self):
        if self.peek() == '[':
            self.next()
            low = self.expression()
            self.want('..')
            high = self.expression()
            self.want(']')
            index = None
            if isinstance(low, tuple):
                index, low, high = low[1], low[0], high[0]
            if isinstance(low, str):
                index, low, high = BASIC['CHAR'], ord(low), ord(high)
            return low, high, index
        t = self.type()
        if t.kind == 'enum':
            return 0, len(t.values) - 1, t
        if t.kind == 'CHAR':
            return 0, 255, t
        if t.kind == 'BOOLEAN':
            return 0, 1, t
        return t.low, t.high, None

    def record(self):
        self.want('RECORD')
        fields, at = self.fields(0)
        self.want('END')
        return Type('record', (at + 3) & -4, fields=fields)

    def fields(self, at):
        fields = []
        while self.peek() not in ('END', '|', 'ELSE'):
            if self.peek() == ';':
                self.next()
                continue
            if self.peek() == 'CASE':
                at = self.variants(fields, at)
                continue
            names = self.names()
            self.want(':')
            t = self.type()
            for n in names:
                if t.size > 1:
                    at = (at + 3) & -4
                fields.append((n, at, t))
                at += t.size
        return fields, at

    def variants(self, fields, at):
        self.next()
        if self.peek(1) == 'OF':
            self.next()
        elif self.peek() != ':':
            tag = self.next()
            self.want(':')
            t = self.type()
            at = (at + 3) & -4 if t.size > 1 else at
            fields.append((tag, at, t))
            at += t.size
        else:
            self.next()
            self.type()
        self.want('OF')
        end = at = (at + 3) & -4
        while self.peek() != 'END':
            if self.peek() in ('|', 'ELSE'):
                self.next()
                continue
            labels = set()
            while (label := self.next()) != ':':
                labels.add(label)
            more, stop = self.fields(at)
            for f in more:
                LABELS[id(f)] = labels
            fields += more
            end = max(end, stop)
        self.next()
        return end

    # ---- variables and procedures ----

    def vars(self, into):
        while self.peek() not in KEY and self.peek():
            names = []
            while True:
                n = self.next()
                note = ''
                while self.i < len(self.tokens) and self.tokens[self.i][0].startswith('(*'):
                    note = self.tokens[self.i][0]
                    self.i += 1
                names.append((n, note))
                if self.next() == ':':
                    break
            t = self.type()
            self.want(';')
            for n, note in names:
                into.append(Var(n, t, note=note))

    def procedure(self, outer):
        self.last_comment = self.last_comment if self.tokens[self.i - 1][0].startswith('(*') else ''
        found = re.search(r'Acorn: ([0-9A-F]{5})', self.last_comment)
        start = self.tokens[self.i][1]
        self.want('PROCEDURE')
        name = self.next()
        parameters = []
        if self.peek() == '(':
            self.next()
            while self.peek() != ')':
                if self.peek() == ';':
                    self.next()
                    continue
                by_var = self.peek() == 'VAR'
                if by_var:
                    self.next()
                names = self.names()
                self.want(':')
                open_ = self.peek() == 'ARRAY'
                if open_:
                    self.next()
                    self.want('OF')
                t = self.type()
                parameters += [Var(n, t, by_var, open_) for n in names]
            self.next()
        result = None
        if self.peek() == ':':
            self.next()
            result = self.type()
        self.want(';')
        h = Heading(name, parameters, result, int(found[1], 16) if found else None, outer)
        h.module, h.start = self, start
        self.procedures[name] = h
        if not self.implementation or self.peek() == 'FORWARD':
            return
        types, constants = dict(self.types), dict(self.constants)
        self.declarations(h)
        h.types, h.constants = self.types, self.constants
        depth = 0
        h.body_start = self.tokens[self.i][1]
        if self.peek() == 'BEGIN':
            while True:
                t = self.next()
                if t in ('IF', 'WHILE', 'LOOP', 'FOR', 'CASE', 'WITH'):
                    depth += 1
                elif t == 'END':
                    if depth == 0 and self.peek() == name:
                        break
                    depth -= 1
        else:
            self.want('END')
        h.body_end = self.tokens[self.i][1]
        self.want(name)
        self.want(';')
        self.types, self.constants = types, constants


def target(pointer):
    """The type that a pointer leads to, which may have been declared after it."""
    if pointer.target is None:
        pointer.target = pointer.owner.types.get(pointer.target_name)
    return pointer.target


def global_layout(variables):
    """{offset from SB: (variable, whether this is a pointer to it)}, and {offset: big variable}."""
    cells, at = {}, 12
    big = []
    for v in variables:
        cells[at] = v
        if v.big:
            big.append(v)
        at += WORD
    data = {}
    for v in big:
        data[at] = v
        at += v.type.size
    return cells, data, at
