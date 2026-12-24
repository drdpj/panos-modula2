"""status.py: write STATUS.md, a table of all 56 modules of Panos 1.40 and how far each is."""

import acorn
from acorn import HERE
from compare import Module, sources
from compare_asm import Everything, differences
from m2 import OUT

SURVIVED = {'Strings', 'SystemTypes', 'CharCodes', 'Slist', 'Sort', 'Debug'}
IN_012 = set(
    'BBC Command Convert DecodeArg Error File GlobalString Handler IO IOSupport Loader Panos Program Random '
    'Storage Store TimeAndDate TKCalls Utils MOD2_INIT LinkTable TrapHandler'.split()
)
LIBRARY_SOURCE = {'SYSTEM'}  # nearly the same in the library of the compiler


def origin(name):
    if name in SURVIVED:
        return "Acorn's own source"
    if name in LIBRARY_SOURCE:
        return "Acorn's library"
    return '0.12' if name in IN_012 else 'the binary'


def modula2_row(source, everything):
    """(row, how many procedures are the same, how many there are)"""
    module = Module(source, everything)
    good = sum(
        module.same(p, ours, theirs)
        for p, ours, theirs in module.pairs()
        if ours in module.ours and theirs in module.theirs
    )
    count = len(module.theirs)
    state = 'identical' if good == count else f'{good} the same, {count - good} differ'
    return (source.number, source.name, count, state, origin(source.name)), good, count


def main():
    everything = sources()
    rows, exact, total = [], 0, 0
    for source in everything.values():
        if (HERE / 'mod' / f'{source.name}.mod').exists() and (OUT / f'{source.name}.aof').exists():
            row, good, count = modula2_row(source, everything)
            rows.append(row)
            exact += good
            total += count
    assembled = Everything()
    for name, it in assembled.assembled.items():
        if it.number:  # MOD2_DATA has none: it isn't a module
            found = differences(it, assembled)
            state = f'{len(found)} differences' if found else 'identical'
            rows.append((it.number, name, 'assembler', state, origin(name)))
    whole = sum(r[3] == 'identical' for r in rows)
    out = [
        '# How far each module is',
        '',
        'Made by `python tools/status.py`.',
        '',
        f'- **All 56 modules are written, and {whole} are identical to Acorn\'s.**',
        f"- {exact} of the {total} procedures in Modula-2 are the same as Acorn's.",
        '',
        '| No. | Module | Procedures | State | Begun from |',
        '|---|---|---|---|---|',
    ]
    missing = sorted(set(range(1, 57)) - {r[0] for r in rows})
    if missing:
        raise SystemExit(f'not compiled: modules {missing}')
    out += [f'| {" | ".join(map(str, r))} |' for r in sorted(rows)]
    (HERE / 'STATUS.md').write_text('\n'.join(out) + '\n', 'latin1', newline='\n')
    print('\n'.join(out[4:6]))


if __name__ == '__main__':
    main()
