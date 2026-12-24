"""status.py: write STATUS.md, a table of all 56 modules of Panos 1.40 and how far each is."""

import re

import acorn
from acorn import HERE
from compare import Module, sources
from m2 import OUT

ASSEMBLER = {
    15: 'ModuleTable',
    17: 'Fields',
    18: 'Sets',
    29: 'TrapHandler',
    30: 'Blocks',
    52: '',
    56: 'SYSTEM',
}
LEFT = {11: 'Store', 19: 'Loader', 21: 'File', 24: 'HostFiles', 31: 'FileStream', 32: 'Handler', 35: 'DecodeArg',
        37: 'Program', 39: 'Command', 42: 'Econet', 43: 'Printer', 48: 'StoreDevice', 53: 'Dump'}  # fmt: skip
SURVIVED = {'Strings', 'SystemTypes', 'CharCodes', 'Slist', 'Sort', 'Debug'}
IN_012 = set('BBC Command Convert DecodeArg Error File GlobalString Handler IO IOSupport Loader Panos Program Random '
             'Storage Store TimeAndDate Utils'.split())  # fmt: skip


def main():
    everything = sources()
    done = {
        s.number: s
        for s in everything.values()
        if (OUT / f'{s.name}.aof').exists() and (HERE / 'mod' / f'{s.name}.mod').exists()
    }
    rows, exact, total, finished = [], 0, 0, 0
    for n in range(1, 57):
        count = (
            len(acorn.split(acorn.image(), *acorn.module_range(n)))
            if n not in (1, 29, 52, 56)
            else 0
        )
        if n == 1:
            rows.append((n, '', '', 'made by the linker', ''))
        elif n in ASSEMBLER:
            rows.append((n, ASSEMBLER[n], '', 'assembler: not Modula-2', ''))
        elif n in done:
            module = Module(done[n], everything)
            good = sum(
                module.same(p, o, t)
                for p, o, t in module.pairs()
                if o in module.ours and t in module.theirs
            )
            like = sum(
                module.like(o, t)
                for p, o, t in module.pairs()
                if o in module.ours and t in module.theirs
            )
            name = done[n].name
            origin = (
                "Acorn's own source"
                if name in SURVIVED
                else '0.12'
                if name in IN_012
                else 'the binary'
            )
            whole = good == len(module.theirs)
            state = 'identical' if whole else f'{good} the same, {len(module.theirs) - good} differ'
            rows.append((n, name, len(module.theirs), state, origin))
            exact += good
            total += len(module.theirs)
            finished += whole
        elif acorn.module_range(n)[1] - acorn.module_range(n)[0] < 16:
            rows.append((n, 'TKCalls', count, 'empty: only constants', '0.12'))
        else:
            name = LEFT.get(n, '')
            rows.append((n, name, count, 'not done', '0.12' if name in IN_012 else 'the binary'))
    left = sum(r[2] for r in rows if r[3] == 'not done')
    out = ['# How far each module is', '', 'Made by `python tools/status.py`.', '']
    out += [
        f'- **{exact} of the {total} procedures written so far are the same as Acorn\'s**, and {finished} modules are identical.'
    ]
    out += [
        f'- {left} procedures, in {sum(r[3] == "not done" for r in rows)} modules, are still to be written.',
        '',
    ]
    out += ['| No. | Module | Procedures | State | Begun from |', '|---|---|---|---|---|']
    out += [f'| {" | ".join(map(str, r))} |' for r in rows]
    (HERE / 'STATUS.md').write_text('\n'.join(out) + '\n', 'latin1', newline='\n')
    print('\n'.join(out[4:6]))


if __name__ == '__main__':
    main()
