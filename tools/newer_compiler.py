"""newer_compiler.py OLD NEW: a copy of Acorn's Modula-2 compiler of October 1985 that does what the one
that built Panos 1.4 must have done.

Acorn's compiler of that time isn't known to survive. Three things show that it wasn't this one, and each has a change:

- LABELS. This one has room for 1000 labels, and stops with "Label table overflow" on HostFiles.
- LINKS. If a procedure passes on a VAR parameter of the procedure outside it to one beside it, this
  one leaves out the static link, and the program goes wrong. It knows that the link is in a register
  already, and so writes nothing, where it should write an instruction to push it. In Panos 1.4 that
  instruction is there.
- REGISTERS. To put the address of an element of an array in a certain register, this one loads the
  address of the array into it, and works out the index. It doesn't say that the register is in use.
  So the index can be put in the same one, and spoil it.

It also has a mistake that stops the build at times, so there is a fourth change:

- ADR. The part that finds out which variables a procedure uses takes for granted that what ADR is
  used on is a plain variable. For ADR (x [i]) it reads a field that was never set. So what was in
  memory before decides whether it goes on, as it nearly always does, or stops with "Assertion
  failed". The new code looks first, as the compiler does for parameters a few lines below.

The new code for LINKS goes after the compiler's own. That for REGISTERS goes in the place of some code
that writes a log, for switch $A, which then has less in it."""

import struct
import sys

HEADER = 64
PURE_SIZE, WRITE_SIZE = 12 * 4, 14 * 4  # where the header has the sizes of the code and the data
OLD_CODE, CONSTANTS = 141008, 26560  # sizes, in sixteens
ROOM = 64  # for the new code
CODE = OLD_CODE  # where it begins

OLD_LIMIT, NEW_LIMIT = 1000, 2000
FIRST_LABEL, LAST_LABEL = 0x4084, 0x43D0  # the module that has the labels
TABLE_POINTER = 0x2A310 + 12  # its data has the address of the table here

NEEDS_LOADING = 0x50C1  # "is the frame's base not in a register yet?"
LOADING, LOADED = 0x50C6, 0x50E4  # what comes next if it isn't, and if it is
TO_PLACE, FROM_REGISTER, MOVE = (0x50D8, 3), (0x50CA, 3), (0x50D0, 6)  # code to copy: place, size

BEQ, BNE, BR, BSR, CXP = 0x0A, 0x1A, 0xEA, 0x02, 0x22  # the first bytes of instructions
LOGGING = (0x773D, 0x79C1, 0x7A27, 0x7C9C)  # "is there to be a log?"
LINK_OF_LOG = 0x42F4 + 3 * 4  # in the table of links: the procedure that writes an expression
MARK_AS_IN_USE = 0x3F0 << 16 | 34  # the one to have instead: how far it is into its module, 34
NEW_CODE = 0x7A29  # where the log was
LOAD_BASE = 0x7BC4  # a call that loads the address of the array, if it has to be loaded
DO_INDEX = 0x7BCC  # works out the index
SKIP_LOAD = 0x7BBD  # a branch for when it doesn't
LOADER = 0x79B2
PUSH_REGISTER = (0x7AF8, 3)  # code to copy

FIND_VARIABLE = 0x1BE04 + 0x2D5  # is this ADR, and of which variable? It loads some things twice
OLD_FIND = bytes.fromhex(
    '57781457481c5748109f0a1a804057781457481c5748189f081a8032e7c57c576004d74d1c'
)
NEW_FIND = bytes.fromhex(  # each thing once, and then: is it a variable?
    '57781457481c9f4a101a80429f48181a3c5760041f480c1a349f48101a2fe7c57cd74d1ca2'
)


def tables(data):
    """Where the numbers of the places to relocate are, how many there are, and where the code begins."""
    fields = struct.unpack('<16I', data[:HEADER])
    modules, links = fields[2], fields[3]
    count = sum(fields[4:11])
    places = 128 + (modules + 1) // 2 * 4 + (links + 7) // 8 * 4
    return places, count, places + 4 * count + fields[11] + 16 * modules


def branch(opcode, at, to):
    """A branch with a distance of four bytes."""
    return bytes([opcode]) + struct.pack('>I', (to - at) & 0x3FFFFFFF | 0xC0000000)


def short_branch(at, to, opcode=BR):
    """A branch with a distance of two bytes."""
    return bytes([opcode]) + struct.pack('>H', (to - at) & 0x3FFF | 0x8000)


def more_labels(data, start):
    changed = 0
    for limit, value in ((OLD_LIMIT, NEW_LIMIT), (OLD_LIMIT - 1, NEW_LIMIT - 1)):
        before, after = struct.pack('>I', limit), struct.pack('>I', value)
        at = data.find(before, start + FIRST_LABEL, start + LAST_LABEL)
        while at >= 0:
            data[at : at + 4] = after
            changed += 1
            at = data.find(before, at + 4, start + LAST_LABEL)
    if changed != 7:
        raise SystemExit(f'This is not the compiler of October 1985: {changed} limits, not 7')
    size = len(data) - start - OLD_CODE - CONSTANTS
    struct.pack_into('<I', data, start + TABLE_POINTER, size)
    struct.pack_into('<I', data, WRITE_SIZE, size + 4 * NEW_LIMIT)
    data += bytes(4 * NEW_LIMIT)


def push_link(data, start):
    """The new code for a frame's base that is in a register, R6, and is wanted in the place R5."""

    def old(at, size):
        return bytes(data[start + at : start + at + size])

    question = old(NEEDS_LOADING, 3)
    code = bytearray(question)
    code += branch(BNE, CODE + len(code), LOADING)
    code += bytes.fromhex('1f38')  # CMPQD 0, R7: is there another frame to go through?
    code += branch(BNE, CODE + len(code), LOADED)
    code += bytes.fromhex('8729')  # CMPD R5, R6: is it in the right place?
    code += branch(BEQ, CODE + len(code), LOADED)
    code += old(*TO_PLACE) + old(*FROM_REGISTER) + old(*MOVE)
    code += branch(BR, CODE + len(code), LOADED)
    data[start + NEEDS_LOADING : start + NEEDS_LOADING + 5] = branch(BR, NEEDS_LOADING, CODE)
    return bytes(code)


def mark_register(data, start, link_table):
    """Says that the register with the array's address is in use, before the index is worked out."""

    def old(at, size):
        return bytes(data[start + at : start + at + size])

    for at in LOGGING:
        if data[start + at] != BEQ:
            raise SystemExit('This is not the compiler of October 1985')
        data[start + at] = BR
    struct.pack_into('<I', data, link_table + LINK_OF_LOG, MARK_AS_IN_USE)
    code = short_branch(NEW_CODE, LOADER, BSR) + old(*PUSH_REGISTER) + bytes([CXP, 3])
    code += short_branch(NEW_CODE + len(code), DO_INDEX)
    data[start + NEW_CODE : start + NEW_CODE + len(code)] = code
    data[start + LOAD_BASE : start + LOAD_BASE + 3] = short_branch(LOAD_BASE, NEW_CODE)
    data[start + SKIP_LOAD + 1] = DO_INDEX - SKIP_LOAD


def check_variable(data, start):
    at = start + FIND_VARIABLE
    if data[at : at + len(OLD_FIND)] != OLD_FIND:
        raise SystemExit('This is not the compiler of October 1985')
    data[at : at + len(NEW_FIND)] = NEW_FIND


def insert_code(data, start, places, count, code):
    """Puts code after the compiler's own, and moves everything that comes later."""
    end = start + OLD_CODE
    for i in range(count):
        (place,) = struct.unpack_from('<I', data, places + 4 * i)
        if place >= end:
            struct.pack_into('<I', data, places + 4 * i, place + ROOM)
    struct.pack_into('<I', data, PURE_SIZE, OLD_CODE + ROOM)
    data[end:end] = code.ljust(ROOM, b'\0')


def main(old, new):
    data = bytearray(open(old, 'rb').read())
    places, count, start = tables(data)
    more_labels(data, start)
    check_variable(data, start)
    code = push_link(data, start)
    mark_register(data, start, start + OLD_CODE)
    insert_code(data, start, places, count, code)
    open(new, 'wb').write(data)


if __name__ == '__main__':
    main(*sys.argv[1:])
