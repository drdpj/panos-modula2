"""imports.py MODULE...: write a module's import lists from the names that it uses.

draft.py writes `Module.Name` for what comes from elsewhere. This makes it `Name`, and adds it to the
list of names from that module, unless the module has a `Name` of its own."""

import re
import sys

from acorn import HERE
from declarations import BASIC, Declarations

SYSTEM = (
    'ADR ADDRESS WORD TKCALL REGISTER MAXCARD MAXINT MININT BITSPERWORD BYTESPERWORD TSIZE CALLEXTPROC CALLEXTFUNC'
).split()


WORDS = set(
    '''AND ARRAY BEGIN BY CASE CONST DEFINITION DIV DO ELSE ELSIF END EXIT EXPORT FOR FROM IF IMPLEMENTATION
IMPORT IN LOOP MOD MODULE NOT OF OR POINTER PROCEDURE QUALIFIED RECORD REPEAT RETURN SET THEN TO TYPE UNTIL VAR
WHILE WITH ABS BITSET BOOLEAN CAP CARDINAL CHAR CHR DEC EXCL FALSE HALT HIGH INC INCL INTEGER NEW DISPOSE NIL ODD
ORD PROC REAL SIZE TRUE TRUNC VAL FORWARD'''.split()
)


def plain(text):
    """The text without comments and strings, at the same places."""
    return re.sub(
        r'\(\*.*?\*\)|"[^"\n]*"|\'[^\'\n]*\'',
        lambda m: re.sub(r'[^\n]', ' ', m[0]),
        text,
        flags=re.S,
    )


def exported(name):
    path = HERE / 'def' / f'{name}.def'
    if not path.exists():
        return set()
    d = Declarations.definition(name)
    listed = re.search(r'EXPORT\s+QUALIFIED\s*([^;]*);', plain(path.read_text('latin1')))
    out = set(re.findall(r'\w+', listed[1])) if listed else set()
    return out | {v for n in out for v in values_of(name, n)}


def names_declared(bare):
    """Names before a colon with a type after it, and not the labels of a CASE."""
    lists = re.findall(r'(\w[\w \t,]*?)[ \t]*:[ \t]*(?=[A-Za-z(\[])', bare)
    return {n for l in lists for n in re.findall(r'\w+', l)}


def types_of(name):
    d = Declarations.definition(name)
    return {t for t, v in d.types.items() if t in exported(name) and v.name == t} if d else set()


def enumeration(module, name):
    """The type of a value of an enumeration, or the name itself."""
    found = Declarations.definition(module).constants.get(name)
    return found[1].name if isinstance(found, tuple) and found[1].name else name


def values_of(module, name):
    d = Declarations.definition(module) if (HERE / 'def' / f'{module}.def').exists() else None
    t = d.types.get(name) if d else None
    return t.values if t and t.kind == 'enum' else ()


def rewrite(name):
    path = HERE / 'mod' / f'{name}.mod'
    text = path.read_text('latin1')
    modules = {p.stem for p in (HERE / 'def').glob('*.def')} - {name}
    lists = {}
    for m in re.finditer(r'(?m)^FROM\s+(\w+)\s+IMPORT\s+([^;]*);\n?', plain(text)):
        lists.setdefault(m[1], set()).update(re.findall(r'\w+', m[2]))
    first = re.search(r'(?m)^(FROM\s+\w+\s+)?IMPORT\b', plain(text))
    start = first.start() if first else None
    for m in reversed(list(re.finditer(r'(?m)^(FROM\s+\w+\s+)?IMPORT\s+[^;]*;\n?', plain(text)))):
        text = text[: m.start()] + text[m.end() :]
    bare = plain(text)
    own = set(re.findall(r'(?:PROCEDURE|MODULE)\s+(\w+)', bare)) | names_declared(bare)
    own |= set(re.findall(r'(?m)^\s+(\w+)\s*=', bare))
    whole = set()
    for m in reversed(list(re.finditer(r'\b([A-Z]\w*)\.([A-Za-z]\w*)', bare))):
        if m[1] not in modules or m[2] not in exported(m[1]):
            continue
        others = [k for k, v in lists.items() if m[2] in v and k != m[1]]
        if m[2] in own or others:
            whole.add(m[1])
            continue
        lists.setdefault(m[1], set()).add(enumeration(m[1], m[2]))
        text = text[: m.start()] + m[2] + text[m.end() :]
    bare = plain(text)
    known = (
        own
        | {n for v in lists.values() for n in v}
        | (exported(name) if (HERE / 'def' / f'{name}.def').exists() else set())
    )
    known |= {m for m in modules if m in whole}
    for t in (
        set(re.findall(r'(?<![.\w])([A-Za-z]\w*)', re.sub(r'\.\s*\w+', '', bare))) - known - WORDS
    ):
        homes = [m for m in modules if t in exported(m)]
        if len(homes) == 1:
            lists.setdefault(homes[0], set()).add(enumeration(homes[0], t))
        elif 'SystemTypes' in homes:
            lists.setdefault('SystemTypes', set()).add(t)
        elif homes:
            print(f'{name}: {t} is in {homes}')
    used = set(re.findall(r'\w+', bare))
    lists = {m: {enumeration(m, n) if m in modules else n for n in v} for m, v in lists.items()}
    for module, names in lists.items():  # an enumeration's values come with its type
        for n in list(names):
            if n not in used and any(v in used for v in values_of(module, n)):
                used.add(n)
    lists['SYSTEM'] = lists.get('SYSTEM', set()) | (set(SYSTEM) & used)
    out = []
    for module in sorted(whole):
        out.append(f'IMPORT {module};')
    for module in sorted(lists, key=lambda k: (k != 'SYSTEM', k)):
        kept = sorted(
            n for n in lists[module] if n in used and (n not in own or n in exported(module))
        )
        if kept:
            line, lines = f'FROM {module} IMPORT', []
            for i, n in enumerate(kept):
                word = n + (',' if i < len(kept) - 1 else ';')
                if len(line) + len(word) + 1 > 98:
                    lines.append(line)
                    line = '   '
                line += ' ' + word
            out.append('\n'.join([*lines, line]))
    if re.search(r'\b(NEW|DISPOSE)\b', bare):
        out.append('FROM Storage IMPORT ALLOCATE, DEALLOCATE;')
    if start is None:
        start = re.search(
            r'IMPLEMENTATION\s+MODULE\s+\w+;\n\s*((\(\*(?:(?!\*\)).)*\*\)\s*\n)?)\s*', text, re.S
        ).end()
    block = '\n'.join(out) + '\n' if out else ''
    text = (
        text[:start]
        + block
        + ('\n' if block and not text[start:].startswith('\n') else '')
        + text[start:]
    )
    path.write_text(re.sub(r'\n{3,}', '\n\n', text), 'latin1', newline='\n')


if __name__ == '__main__':
    for n in sys.argv[1:]:
        rewrite(n)
