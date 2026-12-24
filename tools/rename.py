"""rename.py MODULE < list: name the variables that draft.py invented.

Each line has a procedure and its names, as `PutDigits r7=number r6=base:INTEGER`. A type after the
name replaces the one that was guessed. A line that begins with * is for the whole module."""

import re
import sys

from acorn import HERE


def procedure_range(text, name):
    start = re.search(rf'(?m)^[ \t]*PROCEDURE {name}\b', text).start()
    return start, re.compile(rf'(?m)^[ \t]*END {name}\s*;').search(text, start).end()


def main(module):
    path = HERE / 'mod' / f'{module}.mod'
    text = path.read_text('latin1')
    for line in sys.stdin.read().split('\n'):
        words = line.split()
        if not words:
            continue
        start, end = (0, len(text)) if words[0] == '*' else procedure_range(text, words[0])
        part = text[start:end]
        for w in words[1:]:
            old, new = w.split('=')
            new, _, type_ = new.partition(':')
            if type_:
                part = re.sub(rf'(?m)^(\s+){old} : [^;]*;', rf'\1{old} : {type_};', part, count=1)
            if not re.search(rf'\b{old}\b', part):
                print(f'{words[0]}: there is no {old}')
            part = re.sub(rf'\b{old}\b', new, part)
        text = text[:start] + part + text[end:]
    path.write_text(text, 'latin1', newline='\n')


if __name__ == '__main__':
    main(sys.argv[1])
