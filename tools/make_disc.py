"""make_disc.py DISC: put the source on a hard disc that has the compiler, with command files to build it.

In Panos, `.obey adfs::0.$.P14.Build` compiles and assembles everything, and links it to
$.P14._rif.PanData. That is Panos: on a disc to start from, it is $.PanosLib.PanosData. DISC is changed."""

import pathlib
import re
import subprocess
import sys
import tempfile

import link
import m2
from newer_linker import newer
from m2 import (
    ASSEMBLER,
    COMPILER,
    FOLDER,
    HERE,
    IN_LIBRARY,
    LIBRARY,
    SHORT,
    SWITCHES,
    disc,
    in_order,
    put,
)

PARTS = (
    '',
    '._def',
    '._mod',
    '._asm',
    '._sym',
    '._aof',
    '._key',
    '._lnk',
    '._map',
    '._rif',
    '._cmd',
)


# The compiler fails with "Assertion failed" on these modules if it has compiled some others before them
# since Panos started. By themselves they compile.
EARLY = ('File', 'GlobalString')


def begin(folder):
    """Commands that go to a directory, and let the compiler look in the other one."""
    other = FOLDER if folder == LIBRARY else LIBRARY
    return [f'.swd adfs::0.{folder}', f'set var m2$Path "|adfs::0.{other}"']


def put_linker(image):
    """The linker with its change goes beside the source."""
    with tempfile.TemporaryDirectory() as temporary:
        disc('get', image, link.OLD_LINKER, temporary)
        path = pathlib.Path(temporary) / 'Link'
        path.write_bytes(newer(path.read_bytes()))
        disc('put', image, path, FOLDER + '._rif', '--replace')


def main(image):
    definitions = {p.stem: p.read_text('latin1') for p in sorted((HERE / 'def').glob('*.def'))}
    modules = {p.stem: p.read_text('latin1') for p in sorted((HERE / 'mod').glob('*.mod'))}
    assembled = {p.stem: p.read_text('latin1') for p in sorted((HERE / 'asm').glob('*.asm'))}
    first, second = ['set date 17-Feb-86 11:00'], []
    for folder in (LIBRARY, FOLDER):

        def here(names):
            return {n: t for n, t in names.items() if (n in IN_LIBRARY) == (folder == LIBRARY)}

        for part in PARTS:
            subprocess.run([m2.ACORNDW, 'mkdir', image, folder + part], capture_output=True)
        put(image, here(definitions), folder + '._def')
        put(image, here(modules), folder + '._mod')
        put(image, here(assembled), folder + '._asm')
        first += begin(folder) + [f'{COMPILER} {n} -def' for n in in_order(here(definitions))]
        second += begin(folder)
        for n, text in sorted(here(modules).items(), key=lambda m: m[0] not in EARLY):
            marked = re.search(r'Compiled with: "(.*?)"', text)
            second.append(f'{COMPILER} {n} -switches "{marked[1] if marked else SWITCHES}"')
        second += [f'{ASSEMBLER} {n[:SHORT]}' for n in sorted(here(assembled))]
    put_linker(image)
    put(image, {'PanData': link.link_list(link.in_link_order())}, FOLDER + '._lnk')
    second.append(link.COMMAND)
    text = ''.join(f'$ {line}\n' for line in first + second)
    (HERE / 'Build-cmd').write_text(text, 'latin1', newline='\n')
    (HERE / 'PanData-lnk').write_text(link.link_list(link.in_link_order()), 'latin1', newline='\n')
    put(image, {'Build': text}, FOLDER + '._cmd')


if __name__ == '__main__':
    main(sys.argv[1])
