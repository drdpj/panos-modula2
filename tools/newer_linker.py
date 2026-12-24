"""newer_linker.py OLD NEW: a copy of Acorn's linker (1986, V1.12/02) that accepts an empty area for tables.

An area that has nothing in it is a mistake if it can only be read. For code, the linker allows that when its
size is 0, but for data it doesn't. Panos 1.4 has such an area, of size 0, in its first module, before all the
other tables. Acorn's object file must have marked it as filled, but their assembler can't do that.

The change marks an empty area that can only be read as filled. The new code fits in the place of the old."""

import sys

from rif import Rif

CHECK = 0x3EA0  # where the linker has found that there is nothing in the area
OLD = bytes.fromhex('b4a2037c 9a13 1f5074 da0e e7ad19 e7ddc0006534 02bedb b4a2007c 9a0e')
NEW = bytes.fromhex(
    'b4a2007c 9a25'  # TBITB 0, flags; BFC done       (it can be written)
    '1f5074 ca09'  # CMPQD 0, size; BLT bad
    '4e88a2067c ea19'  # CBITB 6, flags; BR done      (it counts as filled)
    'e7ad1e e7ddc0006547 02bed4'  # bad: the old message, and what writes it
    'ea0b'  # BR done
)


def newer(data):
    at = Rif(data).start + CHECK
    if data[at : at + len(OLD)] != OLD:
        raise ValueError("this isn't the linker that is expected")
    return data[:at] + NEW + data[at + len(NEW) :]


if __name__ == '__main__':
    with open(sys.argv[1], 'rb') as old:
        changed = newer(old.read())
    with open(sys.argv[2], 'wb') as new:
        new.write(changed)
