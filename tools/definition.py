"""definition.py MODULE...: write def/MODULE.def for one of Panos's private modules.

It has the procedures that other modules use, and whatever is between (*export*) and (*end*) in the
implementation, which is moved there."""

import re
import sys

import acorn
from acorn import HERE, image
from declarations import Declarations


def used_elsewhere(number):
    """The addresses of the module's procedures that other modules have in their link tables."""
    r, out = image(), set()
    links = sorted(m['link'] for m in r.mods) + [r.linktab + 4 * len(r.links)]
    for m in r.mods:
        if m['no'] in (1, number):
            continue
        end = min(x for x in links if x > m['link'])
        for i in range((end - m['link']) // 4):
            kind, value = acorn.link(m['no'], i)
            if kind == 'code':
                out.add(value)
    table = {
        r.proc(r.u32(a))
        for a, k in r.reloc_at.items()
        if k == 1 and a < r.linktab and r.u32(a) & 0xFFFF
    }
    return out | table


def write(name):
    path = HERE / 'mod' / f'{name}.mod'
    text = path.read_text('latin1')
    moved = re.findall(r'(?s)\(\*export\*\)\n(.*?)\(\*end\*\)\n\n?', text)
    text = re.sub(r'(?s)\(\*export\*\)\n.*?\(\*end\*\)\n\n?', '', text)
    target = HERE / 'def' / f'{name}.def'
    d = Declarations(path)
    wanted = used_elsewhere(int(re.search(r'module (\d+)', text)[1]))
    out, names = [], []
    for part in moved:
        out.append(part.rstrip() + '\n')
        trial = re.sub(r'\(\*.*?\*\)', '', part, flags=re.S)
        names += re.findall(r'(?m)^    (\w+)\s*(?==)', trial)
        names += [
            n
            for line in re.findall(r'(?ms)^VAR\n(.*?)(?=^\S|\Z)', trial)
            for n in re.findall(r'(\w+)\s*[,:]', line)
            if n in {v.name for v in d.variables}
        ]
    for h in sorted(d.procedures.values(), key=lambda h: h.start if h.module is d else 0):
        if h.module is not d or h.address not in wanted or h.outer:
            continue
        names.append(h.name)
        heading = text_of(d.text, h)
        said = re.search(r'\(\*((?:(?!\*\)).)*)\*\)\s*$', d.text[: h.start], re.S)
        said = re.sub(r'\s*Acorn: \w+\s*$', '', said[1]).strip() if said else ''
        said = re.split(r'\s*FAULT:', said)[0].strip()
        out.append((f'(* {said} *)\n' if said else '') + heading + '\n')
    line, lines = 'EXPORT QUALIFIED', []
    for i, n in enumerate(names):
        word = n + (',' if i < len(names) - 1 else ';')
        if len(line) + len(word) + 1 > 98:
            lines.append(line)
            line = '   '
        line += ' ' + word
    lines.append(line)
    body = '\n'.join(out)
    system = [
        w
        for w in ('ADDRESS', 'WORD')
        if re.search(rf'\b{w}\b', re.sub(r'\(\*.*?\*\)', '', body, flags=re.S))
    ]
    imports = [f'FROM SYSTEM IMPORT {", ".join(system)};'] if system else []
    for module, those in re.findall(r'(?m)^FROM\s+(\w+)\s+IMPORT\s+([^;]*);', text):
        kept = [
            n
            for n in re.findall(r'\w+', those)
            if module != 'SYSTEM'
            and re.search(rf'\b{n}\b', re.sub(r'\(\*.*?\*\)', '', body, flags=re.S))
        ]
        if kept:
            imports.append(f'FROM {module} IMPORT {", ".join(kept)};')
    about = re.search(r'\(\*(.*?)\*\)', text, re.S)[1].strip()
    about = re.sub(r'\s*This is module \d+ of Panos 1\.40\.\s*', ' ', about).strip()
    parts = [f'DEFINITION MODULE {name};\n']
    if about:
        parts.append(f'(* {about} *)\n')
    if imports:
        parts.append('\n'.join(imports) + '\n')
    parts += ['\n'.join(lines) + '\n', body, f'END {name}.\n']
    target.write_text('\n'.join(parts), 'latin1', newline='\n')
    path.write_text(text, 'latin1', newline='\n')


MORE = '(* ---- For the rest of Panos ---- *)'


def add_private(name):
    """Adds to a definition the procedures that only other modules of Panos use. Those that were added
    before are done again."""
    path, target = HERE / 'mod' / f'{name}.mod', HERE / 'def' / f'{name}.def'
    text = target.read_text('latin1')
    if MORE in text:
        old = text[text.index(MORE) :]
        gone = set(re.findall(r'PROCEDURE (\w+)', old))
        end = re.search(r'\(\* ---- (?!For the rest)|END \w+\s*\.', old).start()
        text = text[: text.index(MORE)] + old[end:]
        listed = re.search(r'EXPORT\s+QUALIFIED([^;]*);', text)
        kept = [n for n in re.findall(r'\w+', listed[1]) if n not in gone]
        text = text[: listed.start()] + export_list(kept) + text[listed.end() :]
    Declarations.cache.pop(name, None)
    target.write_text(text, 'latin1', newline='\n')
    known = set(Declarations.definition(name).procedures)
    d = Declarations(path)
    wanted = used_elsewhere(int(re.search(r'module (\d+)', d.text)[1]))
    out, names = [], []
    for h in sorted((h for h in d.procedures.values() if h.module is d), key=lambda h: h.start):
        if h.name in known or h.address not in wanted or h.outer or h.name.startswith('_'):
            continue
        said = re.search(r'\(\*((?:(?!\*\)).)*)\*\)\s*$', d.text[: h.start], re.S)
        said = (
            re.split(r'\s*FAULT:', re.sub(r'\s*Acorn: \w+\s*$', '', said[1]))[0].strip()
            if said
            else ''
        )
        out.append((f'(* {said} *)\n' if said else '') + text_of(d.text, h) + '\n')
        names.append(h.name)
    if not names:
        return
    listed = re.search(r'EXPORT\s+QUALIFIED([^;]*);', text)
    kept = re.findall(r'\w+', listed[1]) + names
    text = text[: listed.start()] + export_list(kept) + text[listed.end() :]
    end = text.rindex(f'END {name}')
    text = text[:end].rstrip('\n') + f'\n\n{MORE}\n\n' + '\n'.join(out) + '\n' + text[end:]
    target.write_text(re.sub(r'\n{3,}', '\n\n', text), 'latin1', newline='\n')


def export_list(names):
    line, lines = 'EXPORT QUALIFIED', []
    for i, n in enumerate(names):
        word = n + (',' if i < len(names) - 1 else ';')
        if len(line) + len(word) + 1 > 98:
            lines.append(line)
            line = '   '
        line += ' ' + word
    return '\n'.join([*lines, line])


def text_of(text, h):
    """A procedure's heading."""
    part, depth, i = text[h.start :], 0, 0
    while not (part[i] == ';' and depth == 0):
        depth += (part[i] == '(') - (part[i] == ')')
        i += 1
    return part[: i + 1]


if __name__ == '__main__':
    if sys.argv[1] == '--more':
        for n in sys.argv[2:]:
            add_private(n)
    else:
        for n in sys.argv[1:]:
            write(n)
