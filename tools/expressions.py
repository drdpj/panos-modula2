"""The expressions that draft.py builds from instructions, and how they are written in Modula-2."""

import re

from declarations import BASIC, LABELS, SET_TYPES, Type, Var, target

NIL = 0x80000000
RELATION, SUM, PRODUCT, FACTOR = 1, 2, 3, 4
LEVEL = {'=': 1, '#': 1, '<': 1, '>': 1, '<=': 1, '>=': 1, 'IN': 1}
LEVEL.update({'+': 2, '-': 2, 'OR': 2, '*': 3, 'DIV': 3, 'MOD': 3, 'AND': 3})
OPPOSITE = {'=': '#', '#': '=', '<': '>=', '>=': '<', '>': '<=', '<=': '>'}


class X:
    def __init__(self, kind, *args, type=None):
        self.kind, self.args, self.type = kind, args, type

    def __eq__(self, other):
        return isinstance(other, X) and (self.kind, self.args) == (other.kind, other.args)

    def __hash__(self):
        return id(self)

    def __repr__(self):
        return write(self)


class Place:
    """Somewhere in memory: a root, a distance from it, and indexes with the size of their steps.
    The root is ('var', Var), ('deref', X), ('with', With) or ('strings',)."""

    def __init__(self, root, offset=0, indexes=()):
        self.root, self.offset, self.indexes = root, offset, tuple(indexes)

    def __eq__(self, other):
        return (self.root, self.offset, self.indexes) == (other.root, other.offset, other.indexes)

    def moved(self, by, index=None):
        return Place(self.root, self.offset + by, self.indexes + ((index,) if index else ()))


def const(value, type=None):
    return X('const', value, type=type)


def is_const(x, value=None):
    return x.kind == 'const' and (value is None or x.args[0] == value)


def signed(v):
    return v - (1 << 32) if v >= 1 << 31 else v


def binary(op, a, b, type=None, fold=True):
    if a.kind == b.kind == 'const' and op in '+-' and ORD_CHAR not in (a.type, b.type):
        return const(a.args[0] + b.args[0] if op == '+' else a.args[0] - b.args[0])
    if (
        op in '+-'
        and is_const(b)
        and b.type is not ORD_CHAR
        and not (a.kind == 'bin' and a.args[2].type is ORD_CHAR)
    ):
        value = b.args[0] if op == '+' else -b.args[0]
        if (
            a.kind == 'bin'
            and a.args[0] in '+-'
            and is_const(a.args[2])
            and (fold or a.args[1].kind == 'count')
        ):
            value += a.args[2].args[0] if a.args[0] == '+' else -a.args[2].args[0]
            a = a.args[1]
        if value == 0:
            return a
        big = value < -65536  # an address or a mask, and not something to take away
        op, b = ('+', const(value)) if value > 0 or big else ('-', const(-value))
    if not type:
        found = [
            t
            for t in (a.type, b.type)
            if t and t is not ORD_CHAR and t.kind not in ('CHAR', 'BOOLEAN', 'enum', 'BYTE', 'WORD')
        ]
        type = found[0] if found else BASIC['CARDINAL'] if a.type or b.type else None
    return X('bin', op, a, b, type=type)


def negate(x):
    if x.kind == 'not':
        return x.args[0]
    if x.kind == 'rel' and x.args[0] in OPPOSITE:
        return X('rel', OPPOSITE[x.args[0]], *x.args[1:], type=BASIC['BOOLEAN'])
    if x.kind == 'both':
        op, a, b = x.args
        return X('both', 'AND' if op == 'OR' else 'OR', negate(a), negate(b), type=BASIC['BOOLEAN'])
    return X('not', x, type=BASIC['BOOLEAN'])


def both(op, a, b):
    if (
        b.kind == 'in'
        and a.kind == 'rel'
        and any(is_const(v) and v.args[0] in (31, 32) for v in a.args[1:])
        and op == 'AND'
    ):
        return b
    if (
        op == 'OR'
        and b.kind == 'not'
        and b.args[0].kind == 'in'
        and a.kind == 'rel'
        and any(is_const(v) and v.args[0] in (31, 32) for v in a.args[1:])
    ):
        return b
    return X('both', op, a, b, type=BASIC['BOOLEAN'])


# ---- writing ----


def char(v):
    return f'"{chr(v)}"' if 32 <= v < 127 and v != 34 else "'\"'" if v == 34 else f'{v:o}C'


def write_const(v, type_):
    k = type_.kind if type_ else None
    if k in ('CHAR', 'BYTE') or type_ is BASIC['CHAR']:
        return char(v & 255)
    if k == 'BOOLEAN' and v in (0, 1):
        return ('FALSE', 'TRUE')[v]
    if k == 'enum' and 0 <= v < len(type_.values):
        return type_.values[v]
    if k in ('pointer', 'ADDRESS') and v & 0xFFFFFFFF == NIL:
        return 'NIL'
    if k == 'pointer':
        return f'{type_}({v})'
    if k in ('set', 'BITSET'):
        return write_set(v & 0xFFFFFFFF, type_)
    if v & 0xFFFFFFFF == NIL:
        return 'NIL'
    if abs(v) > 65535 or v in (0xFFFF, 0x8000):
        return ('0' if f'{v & 0xFFFFFFFF:X}'[0] > '9' else '') + f'{v & 0xFFFFFFFF:X}H'
    return str(v)


def write_set(v, type_):
    values = type_.element.values if type_.kind == 'set' and type_.element.kind == 'enum' else None
    members = [values[i] if values and i < len(values) else str(i) for i in range(32) if v >> i & 1]
    return (type_.name or '' if type_.kind == 'set' else '') + '{' + ', '.join(members) + '}'


def bracket(text, level, outer):
    return f'({text})' if level < outer else text


NUMBERS = ('INTEGER', 'CARDINAL')
ORDINALS = ('CHAR', 'BYTE', 'BOOLEAN', 'enum')


def kind_of(x):
    return x.type.kind if x.type else None


def write(x, want=None, outer=0):
    """An expression, with a conversion if a different type is wanted."""
    have, need = kind_of(x), want.kind if want else None
    if (
        x.kind in ('const', 'str')
        or have is None
        or need is None
        or have == need
        and have != 'pointer'
        or need in ('WORD', 'open')
    ):
        return write_plain(x, want, outer)
    if need in NUMBERS and have in ORDINALS:
        return f'ORD ({write_plain(x)})'
    if need in NUMBERS and have in ('pointer', 'ADDRESS', 'BITSET', 'set', 'WORD'):
        return f'{need} ({write_plain(x)})'
    if need == 'CHAR' and have in NUMBERS + ('WORD',):
        return f'CHAR ({write_plain(x)})'
    if need == 'enum' and have in NUMBERS:
        return f'VAL ({want.name}, {write_plain(x)})'
    if need == 'ADDRESS' and have == 'WORD' or need in NUMBERS and have == 'WORD':
        return f'{want.name} ({write_plain(x)})'
    if need == 'pointer' and (
        have in NUMBERS + ('WORD',)
        or have == 'pointer'
        and x.type is not want
        and x.type.name != want.name
    ):
        return f'{want.name} ({write_plain(x)})'
    if need in ('BITSET', 'set') and have in NUMBERS + ('WORD',):
        return f'{want.name or "BITSET"} ({write_plain(x)})'
    return write_plain(x, want, outer)


def operand(x, outer):
    """One side of an arithmetic operation, as a number."""
    if x.kind == 'const' and x.type is ORD_CHAR:
        return f'ORD ({char(x.args[0])})'
    return write(
        x,
        BASIC['CARDINAL']
        if kind_of(x) in ORDINALS + ('pointer', 'WORD', 'BITSET', 'set') and x.kind != 'const'
        else None,
        outer,
    )


def signs_differ(x, l, r):
    """Whether an operation on numbers with a sign has one without, or the other way round."""
    return any(kind_of(a) in NUMBERS and kind_of(a) != kind_of(x) for a in (l, r))


def sided(x, type_, outer):
    if kind_of(x) in NUMBERS and kind_of(x) != type_.kind:
        return f'{type_.name} ({write_plain(x)})'
    return operand(x, outer)


ORD_CHAR = Type('CARDINAL')  # the type of a constant that was ORD of a character


def write_plain(x, want=None, outer=0):
    k, a = x.kind, x.args
    if k == 'const':
        return write_const(a[0], want or x.type)
    if k == 'str':
        return write_string(a[0])
    if k == 'place':
        return place_text(a[0])[0]
    if k == 'adr' and a[0].root[0] == 'with' and not a[0].offset and not a[0].indexes:
        return write(a[0].root[1].what, want, outer)  # the subject of a WITH
    if k == 'adr':
        text, type_ = place_text(a[0], stop=len(a) == 1 or None)
        if type_ and type_.kind in ('array', 'open') and type_.element.kind == 'CHAR':
            text += ' [0]'  # as Acorn wrote it: the difference shows in the use of registers
        return f'ADR ({text})'
    if k == 'count':
        return f'HIGH ({a[0].name}) + 1' if outer < SUM else f'(HIGH ({a[0].name}) + 1)'
    if k == 'bin':
        op, l, r = a
        if op == '-' and l.kind == 'count' and is_const(r):
            less = r.args[0] - 1
            return f'HIGH ({l.args[0].name})' + (f' - {less}' if less else '')
        level = LEVEL[op]
        if kind_of(x) in ('set', 'BITSET'):
            return bracket(
                f'{write(l, x.type, level)} {op} {write(r, x.type, level + 1)}', level, outer
            )
        if kind_of(x) in NUMBERS and signs_differ(x, l, r):
            return bracket(
                f'{sided(l, x.type, level)} {op} {sided(r, x.type, level + 1)}', level, outer
            )
        return bracket(f'{operand(l, level)} {op} {operand(r, level + 1)}', level, outer)
    if k == 'neg':
        return bracket(f'-{write(a[0], None, PRODUCT)}', SUM, outer)
    if k == 'not':
        return f'NOT {write(a[0], None, FACTOR)}'
    if k == 'rel':
        return write_relation(a, outer)
    if k == 'in':
        element = a[0].type
        if is_const(a[1]) and kind_of(a[0]) == 'enum':
            sets = [t for t in SET_TYPES if t.element is element]
            members = write_set(
                a[1].args[0] & 0xFFFFFFFF, sets[0] if sets else Type('set', element=element)
            )
            return bracket(f'{write(a[0], None, SUM)} IN {members}', RELATION, outer)
        if is_const(a[1]):
            return bracket(
                f'{write(a[0], None, SUM)} IN {write_set(a[1].args[0] & 0xFFFFFFFF, BASIC["BITSET"])}',
                RELATION,
                outer,
            )
        return bracket(
            f'{write(a[0], None, SUM)} IN {write(a[1], None if kind_of(a[1]) == "set" else BASIC["BITSET"], SUM)}',
            RELATION,
            outer,
        )
    if k == 'both':
        level = LEVEL[a[0]]
        return bracket(
            f'{write(a[1], None, level)} {a[0]} {write(a[2], None, level + 1)}', level, outer
        )
    if k == 'call':
        return write_call(a[0], a[1], a[2])
    if k in ('name', 'proc'):
        return a[0]
    return f'<{k} {a}>'


def write_string(data):
    text = data.decode('latin1')
    return f'"{text}"' if '"' not in text else f"'{text}'"


def write_relation(a, outer):
    op, l, r = a
    lt, rt = l.type, r.type
    if is_const(r) and lt and lt.kind == 'BOOLEAN' and op in '=#':
        if r.args[0]:
            return bracket(f'{write(l, None, SUM)} {op} TRUE', RELATION, outer)
        value = op == '#'
        return write(l, None, outer) if value else f'NOT {write(l, None, FACTOR)}'
    for one, other in ((l, r), (r, l)):
        if (
            is_const(one)
            and one.args[0] > 126
            and kind_of(other) == 'CHAR'
            and kind_of(one) != 'CHAR'
        ):
            one.type = BASIC['CARDINAL']
            l, r = [
                X('call', 'ORD', [x], None, type=BASIC['CARDINAL']) if x is other else x
                for x in (l, r)
            ]
            lt, rt = l.type, r.type
    if l.kind == 'const' and l.type is None:
        left, right = write(l, rt), write(r, None, SUM)
    elif r.kind == 'const':
        left, right = write(l, None, SUM), write(r, lt)
    else:
        lk, rk = kind_of(l), kind_of(r)
        left = write(l, rt if rk in NUMBERS and lk not in NUMBERS else None, SUM)
        right = write(
            r, lt if lk in NUMBERS and rk not in NUMBERS or lk == rk == 'pointer' else None, SUM
        )
    return bracket(f'{left} {op} {right}', RELATION, outer)


def write_call(name, args, heading):
    if isinstance(name, X):
        name = write(name, None, FACTOR)
    if heading is None:
        return f'{name} ({", ".join(write(x) for x in args)})'
    out, i = [], 0
    for p in heading.parameters:
        if i >= len(args):
            out.append('?missing')
            break
        x = args[i]
        i += 1
        if p.open:
            out.append(write_open(x, args[i] if i < len(args) else None, p))
            i += 1
        elif p.by_var or p.big:
            out.append(write_reference(x, p.type))
        else:
            out.append(write(x, p.type))
    out += [f'?{write(x)}' for x in args[i:]]
    return f'{name} ({", ".join(out)})' if out or heading.result else name


def write_open(x, count, parameter):
    """An argument for an open array: its address and its number of elements."""
    if x.kind == 'str':
        return write_string(x.args[0])
    text, type_ = reference(x, 'array')
    expected = type_.count if type_ and type_.kind == 'array' else None
    if count is None:
        return text
    if x.kind == 'const' or type_ is None:
        return f'{text} (*{write(count)}*)'
    if type_ and type_.kind == 'open':
        ok = count.kind == 'count' and count.args[0].name == text
    else:
        ok = expected is not None and is_const(count, expected)
    return text if ok else f'{text} (*{write(count)} of {expected}*)'


def write_reference(x, type_):
    return reference(x, type_)[0]


def reference(x, wanted):
    """The variable at an address."""
    if (
        x.kind == 'adr'
        and x.args[0].root[0] == 'with'
        and not x.args[0].offset
        and not x.args[0].indexes
    ):
        text, type_ = place_text(x.args[0], stop=wanted)
        if text and type_ and matches(type_, wanted):
            return text, type_  # its first field
        if wanted not in (None, True, 'array') and wanted.name == 'WORD':
            return place_text(x.args[0])
        return reference(x.args[0].root[1].what, wanted)
    if x.kind == 'adr':
        return place_text(x.args[0], stop=wanted)
    if x.kind == 'const':
        return f'?{write(x)}^', None
    if x.kind == 'str':
        return write_string(x.args[0]), None
    t = target(x.type) if x.type and x.type.kind == 'pointer' else None
    return (
        place_text(Place(('deref', x)), stop=wanted) if t else (f'{write(x, None, FACTOR)}^', None)
    )


def matches(type_, stop):
    if hasattr(stop, 'size') and stop.name is None and not hasattr(stop, 'kind'):
        return type_.size == stop.size
    if stop is True:
        return True
    if stop == 'array':
        return type_.kind in ('array', 'open')
    return stop is not None and (type_ is stop or (type_.name and type_.name == stop.name))


OPEN = {}


def open_type(var):
    return OPEN.setdefault(var, Type('open', 0, element=var.type, low=0, count=None, index=None))


CASES = set()  # the labels of the CASEs that are being written


def place_text(place, stop=None):
    """(text, type) of a place. With stop, it is the biggest thing there that has the type."""
    kind = place.root[0]
    if kind == 'strings':
        return f'<string+{place.offset}>', BASIC['CHAR']
    if kind == 'var':
        var = place.root[1]
        type_ = open_type(var) if var.open else var.type
        text = var.name
    elif kind == 'with':
        type_, text = place.root[1].type, ''
        place.root[1].used += 1
    else:
        base = place.root[1]
        text = write(base, None, FACTOR) + '^'
        type_ = target(base.type) if base.type and base.type.kind == 'pointer' else None
    return walk(text, type_, place.offset, list(place.indexes), stop)


def walk(text, type_, offset, indexes, stop):
    while True:
        if type_ is None:
            rest = ''.join(f'[{write(i)}*{f}]' for i, f in indexes)
            return f'{text}{{+{offset}{rest}}}' if offset or rest else text, None
        if offset == 0 and not indexes and matches(type_, stop):
            return text, type_
        if type_.kind == 'record':
            found = [f for f in type_.fields if f[1] <= offset < f[1] + max(f[2].size, 1)]
            if not found:
                return f'{text}{{+{offset}?}}', None
            # The variants of a record overlap. One of them may be just what is wanted.
            right = [f for f in found if LABELS.get(id(f), set()) & CASES]
            fits = [
                f
                for f in found
                if f[2].kind in ('array', 'record') or f[1] == offset and not indexes
            ]
            found = right or fits or found
            wanted = [
                f
                for f in found
                if f[1] == offset and stop not in (None, True) and matches(f[2], stop)
            ]
            name, at, type_ = (wanted or found)[0]
            text = f'{text}.{name}' if text else name
            offset -= at
        elif type_.kind in ('array', 'open'):
            size = type_.element.size
            used = [i for i in indexes if i[1] % size == 0]
            number = offset // size
            offset -= number * size
            number += type_.low
            if used:
                indexes.remove(used[0])
                x, factor = used[0]
                if factor != size:
                    x = X('bin', '*', x, const(factor // size))
                inside = write(binary('+', x, const(number)) if number else x)
            else:
                inside = write_const(number, type_.index)
            text = f'{text} [{inside}]' if text else f'[{inside}]'
            type_ = type_.element
        elif offset == 0 and not indexes:
            return text, type_
        else:
            return walk(text, None, offset, indexes, stop)


def place_type(place):
    return place_text(place)[1]


def identifiers(text):
    return set(re.findall(r'[A-Za-z]\w*', text))
