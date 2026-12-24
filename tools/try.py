"""try.py FOLDER MODULE: compile a test module kept elsewhere, and list its code"""

import sys, pathlib, m2, acorn
from aof import Aof
from compare import Memory
import re

folder, name = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
m2.HERE, m2.OUT = folder, folder / 'aof'
m2.BUILD = folder
(folder / 'cache').mkdir(exist_ok=True)
sw = sys.argv[3] if len(sys.argv) > 3 else m2.SWITCHES
said = m2.compile_module(name, m2.with_definitions(), sw)
if said:
    sys.exit(said)
a = Aof((folder / 'aof' / f'{name}.aof').read_bytes())
code = bytes(a.areas[1])
names = {v: k for k, v in a.symbols.items()}


def lk(i):
    l = a.links[i]
    return names.get(l[1], str(l)) if l[0] == 'local' else str(l[1:])


for at, body in acorn.split(Memory(code + bytes(32)), 0, len(code)).items():
    print(f'\n{names.get(at)}:')
    for x, _, t in body:
        t = re.sub(r'EXT\((\d+)\)', lambda m: 'EXT(' + lk(int(m[1])) + ')', t)
        print(f' {x:05X} {t}')
print(code[-12:].hex(), {k: v for k, v in a.addresses.items()}, bytes(a.areas[2])[:400].hex())
