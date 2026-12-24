"""Acorn's Panos 1.40 itself: its modules, and the procedures in each of them in order."""

import functools
import os
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent.parent
from procs import ins, target  # noqa: E402
from rif import Rif  # noqa: E402

IMAGE = os.environ.get('PANDATA', str(HERE.parent / 'build' / 'PanData14'))
ENTER, CXP, RXP = 0x82, 0x22, 'RXP'


@functools.cache
def image():
    return Rif(open(IMAGE, 'rb').read())


@functools.cache
def module_range(number):
    """Where the code of a module begins and ends."""
    r = image()
    start = r.mods[number - 1]['code']
    return start, min([m['code'] for m in r.mods if m['code'] > start], default=r.pure)


def data_range(number):
    """Where the data of a module begins and ends."""
    r = image()
    start = r.mods[number - 1]['sb']
    return start, min([m['sb'] for m in r.mods if m['sb'] > start], default=r.base[5])


def listing(mem_image, start, end):
    """The instructions of one procedure: [(address, length, text)]."""
    out, at = [], start
    while at < end:
        found = ins(mem_image, at)[0]
        out.append(found)
        at += found[1]
        if found[2].startswith('CASE'):
            out += case_table(mem_image, at, found, end)
            at = out[-1][0] + out[-1][1]
    return out


def case_table(mem_image, at, case, end):
    """The table after a CASE instruction, as one entry for each word."""
    size = {'B': 1, 'W': 2, 'D': 4}[case[2][4]]
    out, lowest = [], end
    table = target(case[2])
    if table is None or table != at:
        return []
    while at < lowest:
        value = int.from_bytes(mem_image.mem[at : at + size], 'little', signed=True)
        lowest = min(lowest, case[0] + value) if value > 0 else lowest
        out.append((at, size, f"DCW *  ; H'{case[0] + value:06X}"))
        at += size
    return out


def split(mem_image, start, end):
    """Divides code into procedures, each from its ENTER to its RXP. What follows the last is left."""
    out, at = {}, start
    while at < end and mem_image.mem[at] == ENTER:
        body = listing_until_return(mem_image, at, end)
        out[at] = body
        at = body[-1][0] + body[-1][1]
        while at < end and mem_image.mem[at] == CXP:  # the calls for failed checks
            body.append(ins(mem_image, at)[0])
            at += body[-1][1]
    return out


def listing_until_return(mem_image, at, end):
    out = []
    while at < end:
        found = ins(mem_image, at)[0]
        out.append(found)
        at += found[1]
        if found[2].startswith('CASE'):
            out += case_table(mem_image, at, found, end)
            at = out[-1][0] + out[-1][1]
        if found[2].startswith((RXP, 'RET ')):
            break
    return out


def link(number, index):
    """An entry of a module's link table: ('code', address) or (kind, value)."""
    r = image()
    kind, value = r.links[(r.mods[number - 1]['link'] - r.linktab) // 4 + index]
    return ('code', r.proc(value)) if kind == 1 and value & 0xFFFF else (kind, value)
