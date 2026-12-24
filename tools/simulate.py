"""Follow 32016 instructions, and turn them into Modula-2 expressions and statements."""

import re

from declarations import BASIC, Declarations, Type, target
from expressions import (
    NIL,
    ORD_CHAR,
    Place,
    X,
    binary,
    both,
    const,
    is_const,
    negate,
    place_type,
    signed,
)

FRAME, STATIC, STACK = 'FP', 'SB', 'SP'
SIZES = {'B': 1, 'W': 2, 'D': 4, 'Q': 8}
MEMORY2 = re.compile(r'(-?\d+)\((-?\d+)\((FP|SB)\)\)$')
MEMORY1 = re.compile(r'(-?\d+)\((FP|SB|SP|R\d)\)$')
EXTERNAL = re.compile(r'EXT\((-?\d+)\)\+(-?\d+)$')
CONDITION = {  # CMP a,b then Bcc: what is true of b and a
    'BEQ': '=', 'BNE': '#', 'BGT': '<', 'BHI': '<', 'BLE': '>=', 'BLS': '>=',
    'BGE': '<=', 'BHS': '<=', 'BLT': '>', 'BLO': '>',
}  # fmt: skip
BOOLEAN = BASIC['BOOLEAN']
SWAPPED = {'=': '=', '#': '#', '<': '>', '>': '<', '<=': '>=', '>=': '<='}


# What REGISTER calls the registers that aren't R0 to R7
SPECIAL = {'UPSR': 8, 'FP': 9, 'SP': 10, 'SB': 11, 'PSR': 12, 'INTBASE': 13, 'MOD': 14}


class Statement:
    def __init__(self, kind, *args, at=0):
        self.kind, self.args, self.at = kind, list(args), at


class With:
    def __init__(self, type_, what):
        self.type, self.what, self.used = type_, what, 0


class Call:
    """A call whose result may be used, or not."""

    def __init__(self, x, at):
        self.x, self.at, self.read = x, at, False


class Pseudo:
    def __init__(self, name, type_=None):
        self.name, self.type, self.open, self.by_var, self.note = (
            name,
            type_ or BASIC['WORD'],
            False,
            False,
            '',
        )
        self.big, self.values, self.others = False, set(), False
        self.count = 0
        self.signed = self.loaded_char = self.as_byte = self.as_word = False

    def hint(self, type_):
        """Something shows what the type is. The first to say so is believed, but a sign is not."""
        if type_ is SIGN:
            self.signed = True
        if type_ and type_.kind != 'WORD' and self.type.kind in ('WORD', 'SIGN'):
            self.type = type_

    def settle(self):
        """A variable that is only ever 0 or 1 is a Boolean."""
        if self.big:
            if self.type.kind != 'WORD':
                return self.type
            array = Type(
                'array',
                self.big_size,
                low=0,
                count=self.count or self.big_size,
                element=BASIC['CHAR'],
                index=None,
            )
            return array
        if self.loaded_char and self.type.kind in ('WORD', 'SIGN', 'CARDINAL'):
            return BASIC['CARDINAL' if self.as_word or not self.as_byte else 'CHAR']
        if self.type.kind == 'CARDINAL' and self.signed:
            return BASIC['INTEGER']
        if self.type.kind in ('WORD', 'SIGN'):
            if self.values and self.values <= {0, 1} and not self.others:
                return BASIC['BOOLEAN']
            return (
                BASIC['INTEGER']
                if self.type.kind == 'SIGN' or min(self.values, default=0) < 0
                else BASIC['CARDINAL']
            )
        return self.type


SIGN = Type('SIGN')


def hint(x, type_):
    if (
        x.kind == 'place'
        and x.args[0].root[0] == 'var'
        and isinstance(x.args[0].root[1], Pseudo)
        and not x.args[0].offset
        and not x.args[0].indexes
    ):
        x.args[0].root[1].hint(type_)


def pseudo(x):
    if (
        x.kind == 'place'
        and x.args[0].root[0] == 'var'
        and isinstance(x.args[0].root[1], Pseudo)
        and not x.args[0].offset
        and not x.args[0].indexes
    ):
        return x.args[0].root[1]
    return None


def operands(text):
    out, depth, start = [], 0, 0
    for i, c in enumerate(text):
        depth += (c in '([') - (c in ')]')
        if c == ',' and depth == 0:
            out.append(text[start:i].strip())
            start = i + 1
    if text[start:].strip():
        out.append(text[start:].strip())
    return out


def number(t):
    t = t.split(':')[0]
    return int(t[2:], 16) if t.startswith("H'") else int(t)


class State:
    def __init__(self, procedure):
        self.p = procedure
        self.registers, self.stack, self.calls = {}, [], []
        self.flag, self.statements, self.fresh = None, [], set()
        self.left = None  # an operand of the last comparison, if it must have been on the left
        self.temporary = set()  # of R4 to R7, those that only hold part of an address for now

    def copy(self):
        s = State(self.p)
        s.registers, s.stack, s.calls = dict(self.registers), list(self.stack), list(self.calls)
        s.left = self.left
        s.flag, s.fresh, s.temporary = self.flag, set(self.fresh), set(self.temporary)
        return s

    # ---- statements ----

    def emit(self, kind, *args, at=0):
        if kind in ('step', 'for') and pseudo(args[0]):
            pseudo(args[0]).others = kind == 'step' or not (
                is_const(args[2]) and args[2].args[0] in (0, 1)
            )
        self.flush()
        self.statements.append(Statement(kind, *args, at=at))

    def flush(self):
        """Calls whose results nothing has used are statements."""
        for call in self.calls:
            if not call.read:
                self.statements.append(Statement('call', call.x, at=call.at))
        self.calls = []

    def use(self, x):
        """Notes that an expression is used, so that calls in it aren't statements."""
        for call in self.calls:
            if call.x is x or self.inside(call.x, x):
                call.read = True
        self.calls = [c for c in self.calls if not c.read]
        return x

    def inside(self, wanted, x):
        if x is wanted:
            return True
        for a in x.args:
            if isinstance(a, X) and self.inside(wanted, a):
                return True
            if isinstance(a, Place):
                if a.root[0] == 'deref' and self.inside(wanted, a.root[1]):
                    return True
                if any(self.inside(wanted, i) for i, _ in a.indexes):
                    return True
            if isinstance(a, (list, tuple)) and any(
                isinstance(y, X) and self.inside(wanted, y) for y in a
            ):
                return True
        return False

    # ---- operands ----

    def place(self, p):
        return X('place', p, type=place_type(p))

    def load(self, base, offset, index=None):
        """What is in memory at a distance from an address."""
        if base.kind == 'adr':
            return base.args[0].moved(offset, index)
        if base.kind == 'static':
            cell = self.p.outer_cell(offset)
            return cell.args[0].moved(0, index) if index and cell.kind == 'place' else cell
        if base.kind == 'str':
            return Place(('strings',), base.args[1] + offset, (index,) if index else ())
        if (
            base.kind == 'bin'
            and base.args[0] in '+-'
            and base.args[1].type
            and base.args[1].type.kind in ('pointer', 'ADDRESS')
            and is_const(base.args[2])
        ):
            k = base.args[2].args[0]
            return self.load(base.args[1], offset + (k if base.args[0] == '+' else -k), index)
        cast = self.p.cast(base)
        if cast:
            base = X('call', cast.name, [base], None, type=cast)
        v = pseudo(base)
        if v and index and index[1] == 1 and v.type.kind in ('WORD', 'ADDRESS', 'CARDINAL', 'SIGN'):
            v.type = Declarations.definition('SystemTypes').types['String']  # it is used as a text
            base = X('place', *base.args, type=v.type)
        return Place(('deref', self.use(base)), offset, (index,) if index else ())

    def index(self, text):
        m = re.match(r'(.*)\[(R\d):([BWDQ])\]$', text)
        if not m:
            return text, None
        x, factor = self.use(self.register(m[2])), SIZES[m[3]]
        if pseudo(x):
            pseudo(x).others = pseudo(x).as_word = True
        while x.kind == 'bin' and x.args[0] == '*' and is_const(x.args[2]):
            x, factor = x.args[1], factor * x.args[2].args[0]
        base = m[1] if not re.match(r'R\d$', m[1]) else f'0({m[1]})'
        return base, (x, factor)

    def register(self, name):
        if name in self.p.bound:
            return self.p.bound[name]
        if name not in self.registers and name.lower() in self.p.unknown:
            return self.p.pseudo(name.lower())
        return self.registers.get(name) or X('name', f'?{name}')

    def memory(self, text):
        """The place that a memory operand names, or an X for what isn't one."""
        text, index = self.index(text)
        if text.startswith('*'):
            text = '0(0)'
        if m := MEMORY2.match(text):
            return self.load(self.cell(m[3], int(m[2])), int(m[1]), index)
        if m := MEMORY1.match(text):
            offset, base = int(m[1]), m[2]
            if base in (FRAME, STATIC) and index is None:
                return self.cell(base, offset)
            if base in (FRAME, STATIC):
                cell = self.cell(base, offset)
                return cell.args[0].moved(0, index) if cell.kind == 'place' else cell
            if base == STACK:
                return X('stack', offset // 4)
            return self.load(self.register(base), offset, index)
        if m := EXTERNAL.match(text):
            return self.p.external(int(m[1]), int(m[2]), index)
        if text.startswith('@'):
            return Place(
                ('deref', const(number(text[1:].split(' ')[0]))), 0, (index,) if index else ()
            )
        raise ValueError(text)

    def cell(self, base, offset):
        return self.p.frame_cell(offset) if base == FRAME else self.p.static_cell(offset)

    def read(self, text, size=4):
        if text == 'TOS':
            return self.stack.pop() if self.stack else X('name', '?TOS')
        if re.match(r'R\d$', text):
            x = self.use(self.register(text))
            self.seen_as(x, size)
            return x
        if re.match(r"(-?\d+|H'[0-9A-F]+)(:\w)?$", text):
            return const(signed(number(text)), BASIC['CHAR'] if size == 1 else None)
        m = self.memory(text)
        if isinstance(m, Place):
            return self.place(m)
        self.seen_as(m, size)
        if m.kind == 'stack':
            return self.stack[-1 - m.args[0]]
        return m

    def seen_as(self, x, size):
        """Notes whether an invented variable is used as a byte or as a word."""
        if v := pseudo(x):
            v.as_byte, v.as_word = v.as_byte or size == 1, v.as_word or size == 4

    def address(self, text):
        """What ADDR gives for an operand."""
        if re.match(r'R\d$', text):
            held = self.register(text)
            return X('adr', held.args[0]) if held.kind == 'place' else held
        m = self.memory(text)
        if isinstance(m, X):
            return (
                X('adr', m.args[0])
                if m.kind == 'place'
                else m
                if m.kind == 'proc'
                else X('name', f'?ADR({m})')
            )
        if m.root == ('strings',):
            return self.p.string(m.offset)
        if m.root[0] == 'deref' and m.offset == 0 and not m.indexes:
            return m.root[1]
        return X('adr', m)

    # ---- stores ----

    def is_variable(self, text):
        return not re.match(r'R\d$', text) and text != 'TOS' or text in self.p.bound

    def store(self, text, value, source=None, at=0):
        if text == 'TOS':
            self.stack.append(self.use(value))
            return
        if re.match(r'R\d$', text) and text not in self.p.bound:
            if text in 'R4R5R6R7' and self.p.keep(text, value, self, at):
                if (
                    source
                    and re.match(r'R[0-3]$', source)
                    and source not in self.p.bound
                    and value.kind != 'adr'
                ):
                    self.registers[source] = self.registers[text]
                return
            self.registers[text] = value
            self.fresh.add(text)
            return
        m = X('place', None) if False else self.destination(text)
        if m.kind == 'stack':
            self.stack[-1 - m.args[0]] = value
            return
        self.use(value)
        self.learn(m, value)
        if m.kind == 'slot':
            self.p.extra[m.args[0]] = value
            return
        self.emit('assign', m, value, at=at)
        simple = (
            value.kind == 'place'
            and value.args[0].root[0] == 'var'
            and not value.args[0].offset
            and not value.args[0].indexes
        )
        if source and re.match(r'R[0-3]$', source) and not simple:
            self.registers[source] = m

    def learn(self, to, value):
        v = pseudo(to)
        if v and is_const(value):
            v.values.add(value.args[0])
        elif v:
            v.others = v.others or value.type is None or value.type.kind != 'BOOLEAN'
        if v and value.type and value.type.kind == 'CHAR' and not is_const(value):
            v.loaded_char = True
            return
        if not is_const(value) and not (value.kind == 'call' and value.args[0] == 'REGISTER'):
            hint(to, value.type)
        hint(value, to.type)

    def destination(self, text):
        if text in self.p.bound:
            return self.p.bound[text]
        m = MEMORY1.match(text)
        if m and m[2] == FRAME and self.p.is_extra(int(m[1])):
            return X('slot', int(m[1]))
        m = self.memory(text)
        return self.place(m) if isinstance(m, Place) else m

    def change(self, op, source, text, at=0, signed_op=False):
        """An instruction such as ADDD, that changes its second operand."""
        value = self.read(source)
        first = op == '+' and self.is_spilled(source)
        if text.endswith('(SP)'):
            i = -1 - int(text.split('(')[0]) // 4
            self.stack[i] = self.combine(op, self.stack[i], value)
            return
        if self.is_variable(text):
            place = self.destination(text)
            self.use(value)
            if op in '+-':
                self.emit('step', place, op, value, at=at)
            else:
                self.emit('assign', place, self.combine(op, place, value), at=at)
            return
        held = self.register(text)
        if text in 'R4R5R6R7':
            self.seen_as(held, 4)
        if text in self.temporary:
            self.registers[text] = self.combine(op, held, value)
            return
        if (
            text in 'R4R5R6R7'
            and held.kind == 'place'
            and self.p.unknown.get(text.lower()) is held.args[0].root[1]
        ):
            self.use(value)
            if op in '+-':
                self.emit('step', held, op, value, at=at)
            else:
                self.emit('assign', held, self.combine(op, held, value), at=at)
            return
        x = self.combine(op, value, held) if first else self.combine(op, held, value)
        if signed_op and x.kind == 'bin' and not is_const(value):
            x.type = BASIC['INTEGER']
        self.registers[text] = x
        self.fresh.add(text)

    def is_spilled(self, text):
        """Whether an operand was worked out before a call, and kept in the frame. It is on the left."""
        m = re.match(r'(-\d+)\(FP\)$', text)
        return bool(m) and self.p.is_extra(int(m[1]))

    def combine(self, op, a, b):
        if op == 'AND' and is_const(b):
            mask = b.args[0] & 0xFFFFFFFF
            if mask == 0x5F and a.type and a.type.kind == 'CHAR':
                return X('call', 'CAP', [a], None, type=BASIC['CHAR'])
            if a.type and a.type.kind in ('set', 'BITSET'):
                if bin(~mask & 0xFFFFFFFF).count('1') < 8:
                    return X('bin', '-', a, const(~mask & 0xFFFFFFFF, a.type), type=a.type)
                return X('bin', '*', a, const(mask, a.type), type=a.type)
            if mask & (mask + 1) == 0:
                return X('bin', 'MOD', a, const(mask + 1), type=BASIC['CARDINAL'])
            return X(
                'bin',
                '*',
                X('call', 'BITSET', [a], None),
                const(mask, BASIC['BITSET']),
                type=BASIC['BITSET'],
            )
        if op in ('AND', 'OR'):
            name = {'AND': '*', 'OR': '+'}[op]
            if a.type and a.type.kind == 'BOOLEAN':
                return both(op, a, b)
            type_ = a.type if a.type and a.type.kind in ('set', 'BITSET') else BASIC['BITSET']
            if is_const(b):
                b = const(b.args[0], type_)
            return X('bin', name, a, b, type=type_)
        if op == 'SHIFT':
            n = b.args[0] if is_const(b) else None
            if n is None:
                return X('call', '?LSH', [a, b], None)
            number = (
                a.type if a.type and a.type.kind in ('INTEGER', 'CARDINAL') else BASIC['CARDINAL']
            )
            return X('bin', '*' if n > 0 else 'DIV', a, const(1 << abs(n)), type=number)
        return binary(op, a, b, fold=False)

    # ---- instructions ----

    def step(self, at, text):
        """Follows one instruction that isn't a branch."""
        self.p.now = at
        name, _, rest = text.partition(' ')
        rest = rest.split(';')[0] if not rest.startswith('.') else rest
        ops = operands(rest)
        action = getattr(self, 'do_' + name, None)
        if name.startswith('.byte'):
            return self.block_of_bytes(text, at)
        if action:
            return action(ops, at)
        if m := re.match(r'(MOVQ|MOVZB|MOVZW|MOVXB|MOVXW|MOV)([BWD])$', name):
            size = {'MOVZB': 1, 'MOVXB': 1, 'MOVZW': 2, 'MOVXW': 2}.get(m[1], SIZES[m[2]])
            return self.move(ops, size, at, name)
        if m := re.match(r'(CMPQ|CMP)([BWD])$', name):
            a, b = self.read(ops[0], SIZES[m[2]]), self.read(ops[1], SIZES[m[2]])
            if m[2] == 'B':  # a number that is compared as a byte was made a character
                a, b = (
                    X('call', 'CHAR', [x], None, type=BASIC['CHAR'])
                    if x.kind != 'const'
                    and x.type
                    and x.type.kind in ('INTEGER', 'CARDINAL')
                    and not pseudo(x)
                    else x
                    for x in (a, b)
                )
            self.flag = ('compare', a, b)
            self.left = a if self.is_spilled(ops[0]) else b if self.is_spilled(ops[1]) else None
            return None
        change = {'ADDQ': '+', 'ADD': '+', 'SUB': '-', 'AND': 'AND', 'OR': 'OR', 'MUL': '*', 'LSH': 'SHIFT', 'ASH': 'SHIFT', 'QUO': 'DIV', 'REM': 'MOD'}  # fmt: skip
        if name[:-1] in change:
            return self.change(
                change[name[:-1]], ops[0], ops[1], at, name[:-1] in ('MUL', 'QUO', 'REM', 'ASH')
            )
        if m := re.match(r'(TBIT|SBIT|CBIT)[BWD]$', name):
            return self.bits(m[1], ops, at)
        self.emit('note', f'{at:05X} {text}', at=at)
        return None

    def move(self, ops, size, at, name=''):
        source, to = ops
        if source == to:
            return
        value = self.read(source, size)
        if is_const(value) and size == 1 and to == 'TOS':
            value = const(value.args[0] & 255)
        elif is_const(value) and size == 1:
            value = const(value.args[0] & 255, BASIC['CHAR'] if self.is_char(to) else None)
        if (
            name == 'MOVZBD'
            and is_const(value)
            and re.match(r'R[0-3]$', to)
            and 32 <= value.args[0] < 127
        ):
            value = const(value.args[0], ORD_CHAR)
        kind = value.type.kind if value.type else None
        if (
            name == 'MOVZBD'
            and re.match(r'R\d$', source)
            and not is_const(value)
            and kind not in ('CHAR', 'BYTE', 'BOOLEAN', 'enum')
        ):
            value = X('call', 'CHAR', [value], None, type=BASIC['CHAR'])
            source = None
        if (
            name == 'MOVZBD'
            and source
            and re.match(r'R[4-7]$', source)
            and re.match(r'R[0-3]$', to)
            and value.type
            and value.type.kind == 'CHAR'
        ):
            value = X('call', 'ORD', [value], None, type=BASIC['CARDINAL'])
            self.store(to, value, None, at)
            return
        if to.endswith('(FP)') and '(' in to and to.count('(') == 1:
            self.seen_as(
                self.destination(to),
                size if name.startswith('MOV') and not name.startswith('MOVZ') else 4,
            )
        self.store(to, value, source, at)

    def is_char(self, text):
        if re.match(r'R[0-7]$|TOS', text) and text not in self.p.bound:
            return False
        d = self.destination(text)
        return bool(d.type and d.type.kind in ('CHAR', 'BYTE'))

    def bits(self, name, ops, at):
        n, s = (
            self.read(ops[0]),
            self.destination(ops[1]) if self.is_variable(ops[1]) else self.register(ops[1]),
        )
        if (
            is_const(n)
            and s.kind == 'place'
            and (s.type is None or s.type.kind not in ('set', 'BITSET'))
        ):
            s = X('call', 'BITSET', [s], None, type=BASIC['BITSET'])
        if is_const(n) and s.type and s.type.kind == 'set' and s.type.element.kind == 'enum':
            n = const(n.args[0], s.type.element)
        if name == 'TBIT':
            self.flag = ('bit', n, s)
        elif self.is_variable(ops[1]):
            self.emit('call', X('call', 'INCL' if name == 'SBIT' else 'EXCL', [s, n], None), at=at)
        else:
            self.registers[ops[1]] = X(
                'bin', '+' if name == 'SBIT' else '-', s, X('name', f'{{{n}}}')
            )

    def do_NOP(self, ops, at):
        pass

    def do_ADDR(self, ops, at):
        x = self.address(ops[0])
        if x.kind == 'adr' and MEMORY2.match(ops[0]):
            x = X('adr', x.args[0], 'element')  # as in ADR (Name [0]), and not ADR (Name)
        self.store(ops[1], x, None, at)

    def do_SPRD(self, ops, at):
        if ops[0] == FRAME and ops[1] == 'TOS':
            self.stack.append(X('frame'))
        elif ops[0] in SPECIAL and ops[1] != 'TOS':
            self.store(
                ops[1],
                X('call', 'REGISTER', [const(SPECIAL[ops[0]])], None, type=BASIC['INTEGER']),
                None,
                at,
            )
        elif ops[0] == STACK and self.p.is_extra_text(ops[1]):
            pass
        else:
            self.store(ops[1], X('name', f'?{ops[0]}'), None, at)

    def do_LPRD(self, ops, at):
        if ops[0] != STACK:
            self.emit('note', f'LPRD {ops}', at=at)

    def do_NEGD(self, ops, at):
        self.store(ops[1], X('neg', self.read(ops[0]), type=BASIC['INTEGER']), None, at)

    def do_ABSD(self, ops, at):
        self.store(
            ops[1], X('call', 'ABS', [self.read(ops[0])], None, type=BASIC['INTEGER']), None, at
        )

    def do_NOTD(self, ops, at):
        self.store(ops[1], negate(self.read(ops[0])), None, at)

    def do_COMD(self, ops, at):
        x = self.read(ops[0])
        self.store(
            ops[1], const(~x.args[0]) if is_const(x) else X('call', '?COM', [x], None), None, at
        )

    def do_BICD(self, ops, at):
        a, b = self.read(ops[1]), self.read(ops[0])
        self.store(ops[1], X('bin', '-', a, b, type=a.type), None, at)

    def pair(self, ops):
        low = ops[1]
        return low, f'R{int(low[1]) + 1}'

    def do_DEID(self, ops, at):
        low, high = self.pair(ops)
        by, x = self.read(ops[0]), self.use(self.registers.get(low) or X('name', '?'))
        self.registers[low] = X('bin', 'MOD', x, by, type=BASIC['CARDINAL'])
        self.registers[high] = X('bin', 'DIV', x, by, type=BASIC['CARDINAL'])

    def do_MEID(self, ops, at):
        low, _ = self.pair(ops)
        self.registers[low] = X(
            'bin',
            '*',
            self.use(self.registers.get(low) or X('name', '?')),
            self.read(ops[0]),
            type=BASIC['CARDINAL'],
        )

    def do_SVC(self, ops, at):
        args, i = [], 0
        while f'R{i}' in self.fresh or i == 0:
            args.append(self.use(self.register(f'R{i}')))
            i += 1
        x = X('call', 'TKCALL', args, None, type=BASIC['INTEGER'])
        self.flush()
        for i in range(8):
            if i > 3 and (f'R{i}' in self.registers or f'r{i}' in self.p.unknown):
                continue
            self.registers[f'R{i}'] = X('call', 'REGISTER', [const(i)], None, type=BASIC['INTEGER'])
        self.registers['R0'] = x
        self.calls.append(Call(x, at))
        self.fresh = set()

    def do_CXP(self, ops, at):
        callee = self.p.linked(number(re.search(r'EXT\((.*)\)', ops[0])[1]))
        self.call(callee, at)

    def do_CXPD(self, ops, at):
        x = self.read(ops[0])
        self.use(x)
        heading = x.type.heading if x.type and x.type.kind == 'procedure' else None
        words = sum(2 if p.open else 1 for p in heading.parameters) if heading else len(self.stack)
        self.call((x, heading, words), at)

    def do_BSR(self, ops, at):
        callee = self.p.local(int(at))
        if self.stack and self.stack[-1].kind in ('frame', 'static'):
            self.stack.pop()
        self.call((callee[0], callee[1], callee[2] - 1), at)

    def call(self, callee, at):
        name, heading, words = callee
        args = [self.stack.pop() if self.stack else X('name', '?') for _ in range(max(words, 0))]
        x = X('call', name, args, heading, type=heading.result if heading else None)
        for a in args:
            self.use(a)
        if heading:
            i = 0
            for parameter in heading.parameters:
                if (
                    parameter.open
                    and i + 1 < len(args)
                    and args[i].kind == 'adr'
                    and is_const(args[i + 1])
                ):
                    v = pseudo(X('place', args[i].args[0]))
                    if v and v.big and (args[i + 1].args[0] + 3) & -4 == v.big_size:
                        v.count = args[i + 1].args[0]
                if (
                    i < len(args)
                    and not parameter.open
                    and not parameter.by_var
                    and not parameter.big
                ):
                    hint(args[i], parameter.type)
                if (
                    i < len(args)
                    and args[i].kind == 'adr'
                    and parameter.by_var
                    and not parameter.open
                ):
                    hint(X('place', args[i].args[0]), parameter.type)
                if i < len(args) and args[i].kind == 'adr' and parameter.big and not parameter.open:
                    v = pseudo(X('place', args[i].args[0]))
                    if v and v.big and (v.big_size + 3) // 4 == (parameter.type.size + 3) // 4:
                        v.type = parameter.type
                i += 1 + parameter.open
        self.flush()
        self.calls.append(Call(x, at))
        self.registers = {k: v for k, v in self.registers.items() if k in ('R4', 'R5', 'R6', 'R7')}
        self.registers['R0'] = x
        self.fresh = set()

    def block_move(self, step, at):
        count, source, to = (self.registers.get(r, X('name', '?')) for r in ('R0', 'R1', 'R2'))
        self.emit('copy', to, source, count, step, at=at)

    def do_MOVSD(self, ops, at):
        self.block_move(4, at)

    def do_MOVSB(self, ops, at):
        self.block_move(1, at)

    def block_of_bytes(self, text, at):
        m = re.search(r'; MOVM(\w) (.*), (\d+) bytes', text)
        if not m:
            return self.emit('note', f'{at:05X} {text}', at=at)
        source, to = operands(m[2])
        extra = SIZES[m[1]] - 1  # the disassembler counts too many
        self.emit(
            'copy', self.address(to), self.address(source), const(int(m[3]) - extra), 1, at=at
        )

    def do_ADJSPB(self, ops, at):
        self.emit('note', f'{at:05X} ADJSP {ops}', at=at)

    def do_ADJSPD(self, ops, at):
        self.emit('note', f'{at:05X} ADJSPD {self.read(ops[0])}', at=at)

    do_ADJSPW = do_ADJSPB

    # ---- conditions ----

    def condition(self, branch):
        """What is true if a conditional branch is taken."""
        if self.flag is None:
            return X('name', '?flag')
        kind, a, b = self.flag
        if kind == 'bit':
            x = X('in', a, b, type=BOOLEAN)
            return x if branch == 'BFS' else negate(x)
        op = CONDITION.get(branch, '?' + branch)
        for one, other in ((a, b), (b, a)):
            if not is_const(other):
                hint(one, other.type)
            hint(
                one,
                SIGN
                if branch in ('BGT', 'BLE', 'BGE', 'BLT')
                else BASIC['CARDINAL']
                if op not in '=#'
                else None,
            )
            if pseudo(one) and is_const(other):
                pseudo(one).values.add(other.args[0])
        if is_const(a, 0) and op in '=#' and b.kind in ('rel', 'both', 'in', 'not'):
            return negate(b) if op == '=' else b
        if a.type and a.type.kind == 'CHAR' and is_const(b) and b.type is None:
            b = const(b.args[0], a.type)
        if is_const(a) and is_const(b):
            return X('name', '?constant')
        if self.left is a:
            return X('rel', SWAPPED[op], a, b, type=BOOLEAN)
        if (
            self.left is None
            and (a.kind == 'place') != (b.kind == 'place')
            and 'const' not in (a.kind, b.kind)
        ):
            return X('rel', SWAPPED[op], a, b, type=BOOLEAN)
        return X('rel', op, b, a, type=BOOLEAN)
