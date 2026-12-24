"""annotate.py MODULE...: put Acorn's addresses above the procedures of a module that has none.

Our procedures are matched with Acorn's by their instructions, in order. It is a guess, for compare.py
to check."""

import re
import sys
from difflib import SequenceMatcher

import acorn
from acorn import HERE, image
from aof import Aof
from compare import NUMBER, Memory
from m2 import OUT


def words(body):
    return [t.split(';')[0].split()[0] for _, _, t in body]


def align(ours, theirs):
    """[(ours, theirs)], keeping both in order, with the greatest sum of likeness."""
    a, b = list(ours), list(theirs)
    like = {
        (x, y): SequenceMatcher(None, words(ours[x]), words(theirs[y]), autojunk=False).ratio()
        for x in a
        for y in b
    }
    best = [[(0, ())] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i, x in enumerate(a, 1):
        for j, y in enumerate(b, 1):
            score, path = best[i - 1][j - 1]
            both = (score + like[x, y] - 0.35, path + ((x, y),))
            best[i][j] = max(best[i - 1][j], best[i][j - 1], both, key=lambda s: s[0])
    return best[-1][-1][1]


def main(names):
    for name in names:
        path = HERE / 'mod' / f'{name}.mod'
        text = path.read_text('latin1')
        number = int(NUMBER.search(text)[1])
        aof = Aof((OUT / f'{name}.aof').read_bytes())
        code = bytes(aof.areas[1])
        ours = acorn.split(Memory(code + bytes(32)), 0, len(code))
        theirs = acorn.split(image(), *acorn.module_range(number))
        names_at = {at: n for n, at in aof.symbols.items()}
        for x, y in align(ours, theirs):
            n = names_at.get(x)
            if not n or n.startswith('_'):
                continue
            text = re.sub(
                rf'(?m)^([ \t]*)PROCEDURE {n}\b(?![^;]*;\s*FORWARD)',
                rf'\1(* Acorn: {y:05X} *)\n\1PROCEDURE {n}',
                text,
                count=1,
            )
        path.write_text(text, 'latin1', newline='\n')


if __name__ == '__main__':
    main(sys.argv[1:])
