"""Draft the bodies of procedures in Modula-2 from Acorn's code.

draft.py NUMBER             every procedure of a module that has no source yet, with invented names
draft.py MODULE             writes the bodies of the procedures in mod/MODULE.mod that are only `BEGIN END`
draft.py MODULE NAME...     shows the bodies of these procedures

A local variable that Acorn's code keeps in a register is marked in its declaration, as in
`length (*r7*) : CARDINAL`. The marks are taken out when the body is written."""

import re
import sys

import acorn
from acorn import HERE, image
from declarations import BASIC
from expressions import CASES, X, const, is_const, place_text, write
from names import public14
from procedure import Procedure, Program, module_sources
from simulate import pseudo
from structure import Structure

INDENT = '    '


class Writer:
    def __init__(self, procedure):
        self.p, self.lines = procedure, []

    def line(self, depth, text):
        self.lines.append(INDENT * depth + text)

    def block(self, statements, depth):
        statements = list(statements)
        first = True
        while statements:
            s = statements.pop(0)
            if s.kind == 'with':
                w, inside = s.args[0], []
                rest = self.last_use(w, statements)
                inside, statements = statements[:rest], statements[rest:]
                text = (
                    place_text(w.what.args[0], stop=True)[0]
                    if w.what.kind == 'adr'
                    else write(w.what, None, 4) + '^'
                )
                self.begin(first)
                self.line(depth, f'WITH {text} DO')
                self.block(inside, depth + 1)
                self.line(depth, 'END')
            else:
                self.begin(first)
                getattr(self, 'write_' + s.kind)(s, depth)
            first = False

    def begin(self, first):
        if not first and self.lines:
            self.lines[-1] += ';'

    def last_use(self, w, statements):
        """How many of the statements are inside a WITH."""
        last = 0
        for i, s in enumerate(statements):
            before = w.used
            trial = Writer(self.p)
            trial.block([s] if s.kind != 'with' else [s], 0)
            if s.kind == 'with' and s.args[0].what.kind == 'adr':
                place_text(s.args[0].what.args[0], stop=True)
            if w.used != before:
                last = i + 1
        return last

    # ---- statements ----

    def write_assign(self, s, depth):
        to, value = s.args
        if to.kind == 'place':  # its type may depend on the CASE that it is in
            to = X('place', *to.args, type=place_text(to.args[0])[1] or to.type)
        if (v := pseudo(to)) and value.type and value.type.kind == 'CHAR':
            to = X('place', *to.args, type=v.settle())
        text = write(value, to.type)
        if (
            to.type
            and to.type.name == 'WORD'
            and not pseudo(to)
            and (is_const(value) or value.type and value.type.name != 'WORD')
        ):
            text = f'WORD ({text})'
        self.line(depth, f'{write(to)} := {text}')

    def write_step(self, s, depth):
        to, op, by = s.args
        if is_const(by) and by.args[0] < 0:
            op, by = '-' if op == '+' else '+', const(-by.args[0])
        by = '' if is_const(by, 1) else f', {write(by)}'
        self.line(depth, f'{"INC" if op == "+" else "DEC"} ({write(to)}{by})')

    def write_copy(self, s, depth):
        to, source, count, step = s.args
        name = lambda x: (
            place_text(x.args[0], stop=True)[0]
            if x.kind == 'adr'
            else write(x) + ('^' if x.kind != 'str' else '')
        )
        if to.kind == source.kind == 'adr' and is_const(count):
            size = count.args[0] * step
            (a, ta), (b, tb) = (place_text(x.args[0], stop=SizeStop(size)) for x in (to, source))
            if ta and tb and ta is not tb:  # one may be a field that is as big as its record
                c, tc = place_text(source.args[0], stop=ta)
                d, td = place_text(to.args[0], stop=tb)
                a, b = (a, c) if tc is ta else (d, b) if td is tb else (a, b)
            self.line(depth, f'{a} := {b}')
            return
        note = f' (*{write(count)} of {step}*)'
        self.line(depth, f'{name(to)} := {name(source)}{note}')

    def sized(self, place, size):
        """The variable at a place that has this size."""

        class Stop:
            pass

        from declarations import Type

        return place_text(place, stop=SizeStop(size))[0]

    def write_call(self, s, depth):
        self.line(depth, write(s.args[0]))

    def write_return(self, s, depth):
        value = s.args[0]
        result = self.p.heading.result
        self.line(depth, 'RETURN' + (f' {write(value, result)}' if value else ''))

    def write_exit(self, s, depth):
        self.line(depth, 'EXIT')

    def write_goto(self, s, depth):
        self.line(depth, f'?GOTO {s.args[0]:05X}')

    def write_note(self, s, depth):
        self.line(depth, f'?{s.args[0]}')

    def write_until(self, s, depth):
        self.line(depth, f'?UNTIL {write(s.args[0])}')

    def write_if(self, s, depth):
        arms, rest = s.args
        for i, (x, statements) in enumerate(arms):
            self.line(depth, f'{"ELSIF" if i else "IF"} {write(x)} THEN')
            self.block(statements, depth + 1)
        if rest is not None:
            self.line(depth, 'ELSE')
            self.block(rest, depth + 1)
        self.line(depth, 'END')

    def write_while(self, s, depth):
        self.line(depth, f'WHILE {write(s.args[0])} DO')
        self.block(s.args[1], depth + 1)
        self.line(depth, 'END')

    def write_loop(self, s, depth):
        self.line(depth, 'LOOP')
        self.block(s.args[0], depth + 1)
        self.line(depth, 'END')

    def write_repeat(self, s, depth):
        self.line(depth, 'REPEAT')
        self.block(s.args[1], depth + 1)
        self.line(depth, f'UNTIL {write(s.args[0])}')

    def write_for(self, s, depth):
        variable, first, limit, by, body = s.args
        by = '' if by == 1 else f' BY {by}'
        t = variable.type
        self.line(depth, f'FOR {write(variable)} := {write(first, t)} TO {write(limit, t)}{by} DO')
        self.block(body, depth + 1)
        self.line(depth, 'END')

    def write_case(self, s, depth):
        variable, arms, rest = s.args
        self.line(depth, f'CASE {write(variable)} OF')
        for i, (labels, statements) in enumerate(arms):
            self.line(depth, f'{"|" if i else " "}   {self.labels(labels, variable.type)} :')
            names = set(re.findall(r'\w+', self.labels(labels, variable.type))) - CASES
            CASES.update(names)
            self.block(statements, depth + 2)
            CASES.difference_update(names)
        if rest is not None:
            self.line(depth, 'ELSE')
            self.block(rest, depth + 1)
        self.line(depth, 'END')

    def labels(self, values, type_):
        out, values = [], sorted(values)
        while values:
            first = last = values.pop(0)
            while values and values[0] == last + 1:
                last = values.pop(0)
            text = lambda v: write(const(v), type_)
            out.append(
                text(first)
                if last == first
                else f'{text(first)}, {text(last)}'
                if last == first + 1
                else f'{text(first)} .. {text(last)}'
            )
        return ', '.join(out)


class SizeStop:
    """Matches a type by its size, for block moves."""

    name = None

    def __init__(self, size):
        self.size = size

    def __eq__(self, other):
        return False


def draft(program, number, at, body, heading=None):
    """The lines of a procedure's body. It is followed three times, as the uses of an undeclared variable
    show its type."""
    for _ in range(3):
        p = Procedure(program, number, at, body, heading)
        statements = Structure(p).statements()
        heading = p.heading
        heading.guesses = {n: v.settle() for n, v in p.unknown.items()}
    w = Writer(p)
    w.block(statements, 1)
    return p, w.lines


class Frames:
    """The compiler has a fault: words of the frame that it uses for itself in one procedure are in the
    frames of all that come after it. This keeps count of them."""

    leaked = 0


def declare(p, body):
    """Declarations for the variables that had to be invented, in the order that puts them in their
    places in the frame."""
    words = int(re.match(r'ENTER \[.*\], (\d+)', body[0][2])[1]) // 4
    big = [t for _, _, t in body[:20] if t.startswith('ADJSPB') or t.startswith('ADJSPW')]
    known = len(p.heading.locals)
    if m := re.match(r'-(\d+)\(FP\)', getattr(p, 'saved_stack', '')):
        words = int(m[1]) // 4 - 1  # what is after the saved SP is the compiler's own
    registers = sorted((n for n in p.unknown if re.fullmatch('r[4-7]', n)), reverse=True)
    in_memory = {
        int(place.split('(')[0]): v
        for v, place in p.big_places
        if place.endswith('(FP)') and hasattr(v, 'big_size')
    }
    registers += [
        v.name for v, place in p.big_places if not place.endswith('(FP)') and hasattr(v, 'big_size')
    ]
    lines = []
    total = int(re.match(r'ENTER \[.*\], (\d+)', body[0][2])[1]) // 4
    texts = ' '.join(t for _, _, t in body)
    if words < total:
        Frames.leaked = total - words - 1
    else:
        while (
            words > known
            and Frames.leaked
            and total - words < Frames.leaked
            and f'-{4 * words}(FP)' not in texts
        ):
            free = [k for k in range(known + 1, words + 1) if f'-{4 * k}(FP)' not in texts]
            if len(free) <= len(registers):
                break
            words -= 1
        own = [
            k
            for k in range(known + 1, words + 1)
            if f'v{4 * k}' not in p.unknown and f'-{4 * k}(FP)' in texts
        ]
        Frames.leaked = max(Frames.leaked, total - words, len(own) and total - own[0] + 1)
    for k in range(known + 1, words + 1):
        name = in_memory[-4 * k].name if -4 * k in in_memory else f'v{4 * k}'
        if name not in p.unknown:
            if registers:
                name = registers.pop(0)
            elif any(f'-{4 * k}(FP)' in t for _, _, t in body):
                continue  # the compiler's own
            else:
                lines.append(f'{INDENT}unused{4 * k} : CARDINAL;')
                continue
        type_ = p.unknown[name].settle()
        if type_.kind == 'array' and not type_.name:
            kind = f'ARRAY [0..{type_.count - 1}] OF {type_.element.name}'
        else:
            kind = type_.name or f'(*{type_.kind}*) ADDRESS'
        lines.append(f'{INDENT}{p.unknown[name].name} : {kind};')
    return lines


def whole_module(program, number):
    start, end = acorn.module_range(number)
    for at, body in acorn.split(image(), start, end).items():
        found = program.heading(at)
        try:
            p, lines = draft(
                program, number, at, body, program.at[at][1] if at in program.at else None
            )
        except Exception as e:  # noqa: BLE001
            print(f'\n(* {at:05X} *) {found[1]}: ?? {type(e).__name__} {e}')
            continue
        frame = re.match(r'ENTER \[(.*)\], (\S+)', body[0][2])
        sizes = [t.split()[1] for _, _, t in body[:12] if t.startswith('ADJSP')]
        print(
            f'\n(* {at:05X} *) {found[1]} ({", ".join(v.name for v in p.heading.parameters)}) frame {frame[2]} {"big " + " ".join(sizes) if sizes else ""}'
        )
        print('\n'.join(lines))


def share_strings(text, module):
    """A string that is in the program once but is used more than once was a constant."""
    r, new = image(), []
    base = r.u32(acorn.data_range(module.number)[0] + 4)
    for offset, users in sorted(Procedure.strings.items()):
        string = bytes(r.mem[base + offset : r.mem.index(0, base + offset)]).decode('latin1')
        quoted = write(X('str', string.encode('latin1'), offset))
        if len(users) < 2 or text.count(quoted) < 2:
            continue
        words = re.findall(r'[A-Za-z0-9]+', string)[:3]
        name = ''.join(w[:1].upper() + w[1:] for w in words)[:24] + 'Text'
        name = name if name[0].isalpha() else 'Text' + name
        text = text.replace(quoted, name)
        new.append(f'    {name} = {quoted};')
    if new:
        start = re.search(r'(?m)^(CONST|TYPE|VAR|\(\*(?:(?!\*\)).)*Acorn:|PROCEDURE)', text, re.S)
        text = text[: start.start()] + 'CONST\n' + '\n'.join(new) + '\n\n' + text[start.start() :]
    return text


def fill(program, name, wanted):
    """Writes the bodies that are empty, or shows those that are asked for."""
    module = program.modules[name]
    text, end = module.text, len(module.text)
    code = acorn.split(image(), *acorn.module_range(module.number))
    if module.start and '_' + name in module.procedures:
        module.procedures['_' + name].address = max(code)
    out = []
    Frames.leaked = 0
    for h in sorted(module.procedures.values(), key=lambda h: h.address or 0):
        if not hasattr(h, 'body_start') or h.address is None:
            continue
        empty = re.fullmatch(r'BEGIN\s*(END )?', text[h.body_start : h.body_end])
        if wanted and h.name not in wanted or not wanted and not empty:
            continue
        try:
            p, lines = draft(program, module.number, h.address, code[h.address], h)
        except Exception as e:  # noqa: BLE001
            print(h.name, type(e).__name__, e)
            continue
        out.append((h, lines, declare(p, code[h.address])))
    if wanted:
        for h, lines, new in out:
            print(f'(* {h.address:05X} *) {h.name}:\n' + '\n'.join(new + lines))
        return
    nl, edits = '\n', []
    for h, lines, new in out:
        last = '' if h.name == '_' + module.name else 'END '
        body = f'BEGIN\n{nl.join(lines)}\n{last}'
        inside = [x.start for x in module.procedures.values() if x.outer is h]
        comments = text.rfind('(*', h.start, min(inside)) if inside else None
        place = comments if inside else h.body_start
        if new:
            new = nl.join(([] if h.locals else ['VAR']) + new) + nl
            if inside:
                edits.append((place, place, new + nl))
            else:
                body = new + body
        edits.append((h.body_start, h.body_end, body))
        declarations = text[h.start : place]
        marks = re.finditer(r'\s*\(\*r[4-7]\*\)', declarations)
        edits += [(h.start + m.start(), h.start + m.end(), '') for m in marks]
    for start, end, new in sorted(edits, key=lambda e: (e[0], e[1]), reverse=True):
        text = text[:start] + new + text[end:]
    text = share_strings(re.sub(r'\(\*(cast|type|local) [\w.]+=[\w:]+\*\)\n*', '', text), module)
    module.path.write_text(text, 'latin1', newline='\n')
    for i, line in enumerate(text.split('\n'), 1):
        if '?' in line and ('?' in re.sub(r'"[^"]*"|\(\*.*?\*\)', '', line)):
            print(i, line)


def main(arguments):
    sources = module_sources()
    program = Program(sources, public14(image())[0])
    if arguments[0].isdigit():
        whole_module(program, int(arguments[0]))
    else:
        fill(program, arguments[0], arguments[1:])


if __name__ == '__main__':
    main(sys.argv[1:])
