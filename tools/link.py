"""link.py: link all the modules with Acorn's linker, and compare the program with Acorn's PanData.

The object files are those that m2.py has left in OUT, and the image goes beside them as PanData."""

import pathlib
import shutil
import sys
import tempfile

import acorn
import m2
from compare import sources
from compare_asm import Assembled
from newer_linker import newer
from m2 import FOLDER, HERE, IN_LIBRARY, LIBRARY, OUT, SHORT, disc, put
from rif import Rif

OLD_LINKER = '$.PanosLib._rif.Link'
LINKER = f'adfs::0.{FOLDER}.Link'  # with newer_linker.py's change
COMMAND = f'{LINKER} -via PanData -image PanData -map PanData'
IMAGE = OUT.parent / 'PanData'
MAP = OUT.parent / 'PanData.map'


def in_link_order():
    """The modules by number, which is the order in which Acorn linked them. What has only data comes first:
    it has no number."""
    numbers = {s.number: s.name for s in sources().values()}
    for path in (HERE / 'asm').glob('*.asm'):
        numbers[Assembled(path.stem).number] = path.stem
    return [numbers[n] for n in sorted(numbers)]


def folder_of(name):
    return LIBRARY if name in IN_LIBRARY else FOLDER


def link_list(names):
    """The linker's list of files. Each line but the last ends with a comma."""
    files = [f'adfs::0.{folder_of(n)}.{n[:SHORT]}-aof' for n in names]
    return '-object ' + ',\n'.join(files) + '\n'


def link(ready):
    names = in_link_order()
    with tempfile.TemporaryDirectory() as temporary:
        folder = pathlib.Path(temporary)
        image = folder / 'disc.dat'
        shutil.copy(ready, image)
        for part in ('._lnk', '._map', '._rif'):
            disc('mkdir', image, FOLDER + part)
        put(image, {'PanData': link_list(names)}, FOLDER + '._lnk')
        disc('get', image, OLD_LINKER, temporary)
        linker = folder / 'Link'
        linker.write_bytes(newer(linker.read_bytes()))
        disc('put', image, linker, FOLDER + '._rif', '--replace')
        for place in (LIBRARY, FOLDER):
            objects = []
            for name in names:
                if folder_of(name) == place:
                    objects.append(folder / name[:SHORT])
                    shutil.copy(OUT / f'{name}.aof', objects[-1])
            disc('put', image, *objects, place + '._aof', '--replace')
        said = m2.panos(image, [COMMAND])[0]
        if 'rror' in said:
            raise SystemExit(said)
        print(said.strip())
        for part, to in (('_rif', IMAGE), ('_map', MAP)):
            disc('get', image, f'{FOLDER}.{part}.PanData', temporary, '--replace')
            shutil.copy(folder / 'PanData', to)


def compare():
    """Says how each part of our program differs from Acorn's."""
    ours, theirs = Rif(IMAGE.read_bytes()), acorn.image()
    for key, value in theirs.h.items():
        if ours.h[key] != value:
            print(f'{key}: {value}, ours {ours.h[key]}')
    names = in_link_order()
    same = 0
    for number, name in enumerate(names[1:], 1):
        sizes = [size_of_code(r, number) for r in (theirs, ours)]
        places = [r.mods[number - 1]['code'] for r in (theirs, ours)]
        code = [bytes(r.mem[at : at + n]) for r, at, n in zip((theirs, ours), places, sizes)]
        same += code[0] == code[1]
        if code[0] != code[1]:
            print(f'{number} {name}: code of {sizes[0]} bytes, ours {sizes[1]}')
    print(f'{same} of {len(names) - 1} modules have the same code')
    return bytes(ours.mem) == bytes(theirs.mem)


def size_of_code(r, number):
    start = r.mods[number - 1]['code']
    limit = r.pure if start < r.pure else r.linktab
    return (
        min([m['code'] for m in r.mods if m['code'] > start and m['code'] <= limit] + [limit])
        - start
    )


if __name__ == '__main__':
    link(m2.with_definitions())
    compare()
