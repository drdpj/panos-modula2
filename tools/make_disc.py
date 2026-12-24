"""make_disc.py DISC: put the source on a hard disc that has the compiler, with a command file to build it.

In Panos, `.obey adfs::0.$.P14.Build` then compiles everything. DISC is changed."""

import re
import subprocess
import sys

import m2
from m2 import COMPILER, FOLDER, HERE, IN_LIBRARY, LIBRARY, SWITCHES, disc, in_order, put

PARTS = ('', '._def', '._mod', '._asm', '._sym', '._aof', '._key')


# The compiler fails with "Assertion failed" on these modules if it has compiled some others before them
# since Panos started. By themselves they compile.
EARLY = ('File', 'GlobalString')


def begin(folder):
    """Commands that go to a directory, and let the compiler look in the other one."""
    other = FOLDER if folder == LIBRARY else LIBRARY
    return [f'.swd adfs::0.{folder}', f'set var m2$Path "|adfs::0.{other}"']


def main(image):
    definitions = {p.stem: p.read_text('latin1') for p in sorted((HERE / 'def').glob('*.def'))}
    modules = {p.stem: p.read_text('latin1') for p in sorted((HERE / 'mod').glob('*.mod'))}
    first, second = ['set date 17-Feb-86 11:00'], []
    for folder in (LIBRARY, FOLDER):

        def here(names):
            return {n: t for n, t in names.items() if (n in IN_LIBRARY) == (folder == LIBRARY)}

        for part in PARTS:
            subprocess.run([m2.ACORNDW, 'mkdir', image, folder + part], capture_output=True)
        put(image, here(definitions), folder + '._def')
        put(image, here(modules), folder + '._mod')
        first += begin(folder) + [f'{COMPILER} {n} -def' for n in in_order(here(definitions))]
        second += begin(folder)
        for n, text in sorted(here(modules).items(), key=lambda m: m[0] not in EARLY):
            marked = re.search(r'Compiled with: "(.*?)"', text)
            second.append(f'{COMPILER} {n} -switches "{marked[1] if marked else SWITCHES}"')
    text = ''.join(f'$ {line}\n' for line in first + second)
    (HERE / 'Build-cmd').write_text(text, 'latin1', newline='\n')
    subprocess.run([m2.ACORNDW, 'mkdir', image, FOLDER + '._cmd'], capture_output=True)
    put(image, {'Build': text}, FOLDER + '._cmd')


if __name__ == '__main__':
    main(sys.argv[1])
