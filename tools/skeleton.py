"""skeleton.py NUMBER NAME: begin mod/NAME.mod for one of Acorn's modules.

The names, parameters and comments of private procedures come from our C, which was converted from the
same code. Public ones have their headings from def/NAME.def. The bodies are left for draft.py."""

import json
import re
import sys
import textwrap

import acorn
from acorn import HERE, image
from declarations import Declarations
from names import public14
from procedure import words_taken

TYPES = {'uint32_t': 'CARDINAL', 'int32_t': 'INTEGER', 'result_t': 'INTEGER', 'bool': 'BOOLEAN', 'char': 'CHAR', 'uint8_t': 'CHAR', 'address_t': 'ADDRESS', 'stream_t': 'CARDINAL'}  # fmt: skip


def c_functions():
    """{address: (name, prototype, comment)} from our C."""
    out = {}
    for path in sorted((HERE.parent / 'decompile' / 'panos').glob('*.c')):
        text = path.read_text('latin1')
        for m in re.finditer(
            r'/\*((?:(?!\*/).)*)\*/\s*\n([^\n;{}]*?\b(\w+)\([^;{}]*)\{', text, re.S
        ):
            if 'Acorn:' not in m[1]:
                continue
            said = re.sub(r'\s+', ' ', m[1].split('Acorn:')[0]).strip()
            for a in re.findall(r'\b([01][0-9A-F]{4})\b', m[1][m[1].rfind('Acorn:') :]):
                out.setdefault(int(a, 16), (m[3], re.sub(r'\s+', ' ', m[2]), said))
    return out


def title(name):
    return ''.join(w[:1].upper() + w[1:] for w in name.split('_'))


def split_arguments(prototype):
    inside = prototype[prototype.index('(') + 1 : prototype.rindex(')')]
    return [] if inside.strip() in ('', 'void') else [a.strip() for a in inside.split(',')]


def parameters(prototype, words):
    """Modula-2 parameters for C ones, if they take the same number of words."""
    out, arguments, used = [], split_arguments(prototype), 0
    while arguments:
        a = arguments.pop(0)
        name = (re.search(r'(\w+)(\[\w*\])?$', a) or re.search(r'(\w+)', a))[1]
        type_ = next((v for k, v in TYPES.items() if re.search(rf'\b{k}\b', a)), 'WORD')
        words_here = 1
        if '*' in a and type_ == 'CHAR' and arguments and re.search(r'count|size', arguments[0]):
            arguments.pop(0)
            out.append(('' if 'const' in a else 'VAR ') + f'{name} : ARRAY OF CHAR')
            words_here = 2
        else:
            out.append(('VAR ' if '*' in a else '') + f'{name} : {type_}')
        used += words_here
    if words is not None and used != words:
        return None
    return out


def infer(at, prototype):
    """Parameters worked out from how the code uses them, with C's names if there are as many."""
    body = acorn.listing_until_return(image(), at, at + 9000)
    texts = [t.split(';')[0].strip() for _, _, t in body]
    words = words_taken(at)
    held = {}  # the registers that have a parameter
    for t in texts[1:12]:
        if m := re.match(r'MOV\w+ (\d+)\(FP\), (R[4-7])$', t):
            held[m[2]] = int(m[1])
    place = lambda t: (
        held.get(t) if t in held else int(m[1]) if (m := re.match(r'(\d+)\(FP\)$', t)) else None
    )
    joined = ' ; '.join(texts)
    kinds, k = {}, 12
    pushes = [place(t[5:].split(',')[0]) if re.match(r'MOVD \S+, TOS$', t) else None for t in texts]
    pairs = {b for a, b in zip(pushes, pushes[1:]) if a and b and a == b + 4}
    while k < 12 + 4 * words:
        names = [rf'{k}\(FP\)'] + [r for r, v in held.items() if v == k]
        by = '|'.join(names)
        high = re.search(rf'MOVD {k + 4}\(FP\), R\d ; ADDQD -1, R\d', joined)
        if k + 4 < 12 + 4 * words and (k in pairs or high):
            kinds[k] = (
                'ARRAY OF CHAR',
                bool(re.search(rf'MOV\w+ [^;]*, (0\((?:{by})\)|(?:{by}))(\[R\d:B\])', joined)),
            )
            k += 8
            continue
        offsets = {int(n) for n in re.findall(rf'(-?\d+)\((?:{by})\)', joined)}
        if offsets - {0}:
            kinds[k] = 'ADDRESS', False
        elif offsets:
            kinds[k] = 'CARDINAL', True
        elif re.search(rf'MOVZBD {k}\(FP\)|CMPB [^;]*{k}\(FP\)', joined):
            kinds[k] = 'CHAR', False
        elif (
            re.search(rf'CMPQD 0, (?:{by}) ; B(EQ|NE)', joined)
            and len(re.findall(rf'(?:{by})\b', joined)) <= 2
        ):
            kinds[k] = 'BOOLEAN', False
        else:
            kinds[k] = 'CARDINAL', False
        k += 4
    c = parameters(prototype, None) if prototype else []
    named = (
        [x.replace('VAR ', '').split(' : ')[0] for x in c]
        if c and len(c) == len(kinds)
        else [f'p{k}' for k in kinds]
    )
    return [('VAR ' if var else '') + f'{n} : {t}' for n, (t, var) in zip(named, kinds.values())]


def comment(text, address):
    """A comment above a procedure, in lines of at most 100 characters."""
    text = re.sub(r'\s*DIFFERENT:.*?(?=FAULT:|$)', ' ', text).strip()  # that is about our C
    end = f'Acorn:\0{address:05X}\0*)'
    return textwrap.fill(
        f'(* {text} {end}'.replace('(*  ', '(* '), 96, subsequent_indent='   '
    ).replace('\0', ' ')


def heading_text(definition, name):
    """The heading of a public procedure, as its definition has it."""
    m = re.search(rf'PROCEDURE {name}\b.*?\)?\s*(:\s*[\w.]+)?;', definition, re.S)
    text = definition[m.start() :]
    depth, i = 0, 0
    while not (text[i] == ';' and depth == 0):
        depth += (text[i] == '(') - (text[i] == ')')
        i += 1
    return re.sub(r'\(\*.*?\*\)', '', text[: i + 1], flags=re.S)


def main(number, name):
    number, functions = int(number), c_functions()
    public = public14(image())[0]
    path = HERE / 'def' / f'{name}.def'
    definition = path.read_text('latin1') if path.exists() else ''
    d = Declarations(path) if definition else None
    out = [
        f'IMPLEMENTATION MODULE {name};',
        '',
        f'(* This is module {number} of Panos 1.40. *)',
        '',
    ]
    start, end = acorn.module_range(number)
    procedures = list(acorn.split(image(), start, end))
    for at in procedures[:-1]:
        words = words_taken(at)
        c = functions.get(at)
        if at in public and d and public[at][1] in d.procedures:
            text, own = heading_text(definition, public[at][1]), public[at][1]
        else:
            own = (
                title(c[0].split('_', 1)[1] if c and c[0][0].isupper() and '_' in c[0] else c[0])
                if c
                else f'P{at:05X}'
            )
            if at in public:
                own = public[at][1]
            found = parameters(c[1], words) if c else None
            if found is None:
                found = infer(at, c[1] if c else None)
            result = ''
            if c and not c[1].startswith(('void', 'static void')):
                result = ' : ' + next(
                    (v for k, v in TYPES.items() if re.search(rf'\b{k}\b', c[1].split('(')[0])),
                    'CARDINAL',
                )
            text = (
                f'PROCEDURE {own}'
                + (f' ({"; ".join(found)})' if found or result else '')
                + result
                + ';'
            )
        if len(text) > 95 and '\n' not in text:
            text = textwrap.fill(text, 95, subsequent_indent=' ' * (text.index('(') + 1))
        out += [comment(c[2] if c else '', at), text, 'BEGIN', f'END {own};', '']
    last = acorn.split(image(), start, end)[procedures[-1]]
    if len(last) > 3:
        out += ['BEGIN']
    out += [f'END {name}.', '']
    target = HERE / 'mod' / f'{name}.mod'
    if target.exists():
        raise SystemExit(f'{target} is there already')
    target.write_text('\n'.join(out), 'latin1', newline='\n')
    print(f'{name}: {len(procedures) - 1} procedures')


if __name__ == '__main__':
    main(*sys.argv[1:])
