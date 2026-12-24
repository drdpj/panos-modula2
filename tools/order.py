"""The order in which the modules are linked, from what their source says."""

import re

from m2 import FOLDER, HERE, IN_LIBRARY, LIBRARY, SHORT

NUMBER = re.compile(r'This\s+is\s+module\s+(\d+)\s+of')


def in_link_order():
    """The modules by number, which is the order in which Acorn linked them. What has only data comes
    first: it has no number."""
    numbers = {}
    for path in [*(HERE / 'mod').glob('*.mod'), *(HERE / 'asm').glob('*.asm')]:
        text = path.read_text('latin1')
        found = NUMBER.search(text) or re.search(r'module\s+(\d+)\s+of', text)
        if not found and path.suffix == '.mod':
            raise SystemExit(f'{path.name} does not say its number')
        number = int(found[1]) if found else 0
        if number in numbers:
            raise SystemExit(f'{path.name} and {numbers[number]} have the same number')
        numbers[number] = path.stem
    return [numbers[n] for n in sorted(numbers)]


def folder_of(name):
    return LIBRARY if name in IN_LIBRARY else FOLDER


def link_list(names):
    """The linker's list of files. Each line but the last ends with a comma."""
    files = [f'adfs::0.{folder_of(n)}.{n[:SHORT]}-aof' for n in names]
    return '-object ' + ',\n'.join(files) + '\n'
