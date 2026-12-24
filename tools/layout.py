"""layout.py MODULE...: indent procedures that are inside others, and divide lines that are too long.

It is for what draft.py writes. Acorn's own modules are left as they are."""

import re
import sys
import textwrap

from acorn import HERE

WIDTH = 98
STEP = 4


def nested(lines):
    """Moves the procedures inside others to the right."""
    out, open_ = [], []
    waiting = False  # for the VAR or BEGIN after a heading
    for i, line in enumerate(lines):
        text = line.strip()
        m = re.match(r'(\s*)PROCEDURE (\w+)', line)
        if m:
            depth = len(open_) * STEP
            j = len(out) - 1  # its comment goes with it
            while depth and j >= 0 and not out[j].lstrip().startswith('(*'):
                j -= 1
            if depth and out[-1].rstrip().endswith('*)'):
                said = ' '.join(x.strip() for x in out[j:]).replace('Acorn: ', 'Acorn:\0')
                pad = ' ' * depth
                out[j:] = textwrap.wrap(
                    said, WIDTH, initial_indent=pad, subsequent_indent=pad + '   '
                )
                out = [x.replace('\0', ' ') for x in out]
            out.append(' ' * depth + line[len(m[1]) :])
            open_.append(m[2])
            waiting = not text.endswith(';') or text.count('(') > text.count(')')
            continue
        depth = max(len(open_) - 1, 0) * STEP
        if waiting:  # the rest of the heading
            out.append(line)
            waiting = not text.endswith(';') or text.endswith(',')
            waiting = waiting or not re.search(r'\)[^()]*;$', text)
            continue
        if open_ and text in ('VAR', 'BEGIN', f'END {open_[-1]};'):
            out.append(' ' * depth + text)
            if text.startswith('END'):
                open_.pop()
            continue
        out.append(' ' * depth + line if text and depth and not text.startswith('(*') else line)
    return out


def divide(line):
    """A line as several, if it is too long. The breaks are before AND and OR, or after commas."""
    if len(line) <= WIDTH or line.lstrip().startswith('(*'):
        return [line]
    pad = ' ' * (len(line) - len(line.lstrip()) + STEP)
    parts = re.findall(r'"[^"]*"|\'[^\']*\'|\(\*.*?\*\)|[^\s"\']+|\s+', line.strip())
    words, word = [], ''
    for p in parts:
        if p.isspace():
            words.append(word)
            word = ''
        else:
            word += p
    words.append(word)
    out, now = [], line[: len(line) - len(line.lstrip())]
    first = True
    for w in words:
        if len(now) + len(w) + 1 > WIDTH and now.strip():
            out.append(now.rstrip())
            now, first = pad, True
        now += w if first else ' ' + w
        first = False
    return [*out, now]


def main(name):
    path = HERE / 'mod' / f'{name}.mod'
    text = path.read_text('latin1')
    if "Acorn's own" in text[:400]:
        return
    lines = nested(text.split('\n'))
    path.write_text(
        '\n'.join(x for line in lines for x in divide(line.rstrip())), 'latin1', newline='\n'
    )


if __name__ == '__main__':
    for n in sys.argv[1:]:
        main(n)
