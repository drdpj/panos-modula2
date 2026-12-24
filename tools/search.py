"""search.py MODULE...: find the order of local variables that gives Acorn's code.

The compiler gives registers to the variables that are used most, and the order of declaration decides
between those that are used as much. This tries orders for each procedure that differs, all in the same
runs, and keeps those that make one the same but for the numbers of its links. Variables in the frame
stay where they are."""

import concurrent.futures
import itertools
import pathlib
import random
import re
import sys

import m2
from acorn import HERE
from compare import Module, sources

RUNS = 96
LOCAL = re.compile(r'(?m)^([ \t]+)(\w+) : ([^;\n]+);([^\n]*)$')


def locals_of(text, name):
    """(start, end, [lines]) of the declarations of a procedure's local variables."""
    start = re.search(rf'(?m)^[ \t]*PROCEDURE {name}\b', text)
    depth, i = 0, start.end()
    while not (text[i] == ';' and depth == 0):
        depth += (text[i] == '(') - (text[i] == ')')
        i += 1
    found = re.compile(r'\s*(?:\(\*(?:(?!\*\)).)*\*\)\s*)*VAR\n', re.S).match(text, i + 1)
    if not found:
        return None
    lines, at = [], found.end()
    while m := re.compile(r'[ \t]+\w+ : [^;\n]+;[^\n]*\n').match(text, at):
        lines.append(m[0])
        at = m.end()
    return found.end(), at, lines


def orders(lines, body):
    """Orders of the declarations that keep those that are used in the frame in their places."""
    used = {int(n) // 4 - 1 for _, _, t in body for n in re.findall(r'-(\d+)\((?:FP|8\(FP\))\)', t)}
    free = [i for i in range(len(lines)) if i not in used]
    unused = [i for i in free if re.match(r'\s+unused', lines[i])]
    out = []
    for dropped in ([], unused) if unused else ([],):
        places = [i for i in free if i not in dropped]
        chosen = list(itertools.islice(itertools.permutations(places), 5040))
        if len(chosen) > RUNS:
            chosen = chosen[:1] + random.Random(1).sample(chosen, RUNS - 1)
        for p in chosen:
            new = list(lines)
            for to, source in zip(places, p):
                new[to] = lines[source]
            out.append(''.join(x for i, x in enumerate(new) if i not in dropped))
    return out


def body_of(text, name):
    """(start, end) of the lines between a procedure's BEGIN and its END."""
    head = re.search(rf'(?m)^[ \t]*PROCEDURE {name}\b', text).start()
    end = re.compile(rf'(?m)^[ \t]*END {name};').search(text, head).start()
    start = [m.end() for m in re.compile(r'(?m)^[ \t]*BEGIN\n').finditer(text, head, end)][-1]
    return start, end


def leaving(lines):
    """The IFs that end with RETURN and have no ELSE: the places of their ENDs."""
    out = []
    for i, line in enumerate(lines[:-1]):
        d = len(line) - len(line.lstrip())
        if line.strip() != 'END;' or not re.match(r'\s*(RETURN|EXIT)\b', lines[i - 1]):
            continue
        for back in reversed(lines[:i]):
            if len(back) - len(back.lstrip()) == d and back.strip():
                if re.match(r'\s*(IF|ELSIF)\b', back):
                    out.append(i)
                break
    return out


def with_else(lines, place):
    """Puts what follows an IF in an ELSE."""
    d = len(lines[place]) - len(lines[place].lstrip())
    stop = place + 1
    while stop < len(lines) and (
        not lines[stop].strip() or len(lines[stop]) - len(lines[stop].lstrip()) >= d
    ):
        stop += 1
    pad = ' ' * d
    inside = ['    ' + x if x.strip() else x for x in lines[place + 1 : stop]]
    return lines[:place] + [pad + 'ELSE', *inside, pad + 'END'] + lines[stop:]


def shapes(lines):
    """The bodies that a procedure could have, with its IFs in one form or the other."""
    places = leaving(lines)[:6]
    out = [lines]
    for n in range(1, 2 ** len(places)):
        new = lines
        for k in reversed(range(len(places))):
            if n >> k & 1:
                new = with_else(new, places[k])
        out.append(new)
    return out


def try_one(name, text, ready, everything):
    """Compiles a variant of a module, and returns the procedures that are like Acorn's."""
    folder = pathlib.Path(m2.tempfile.mkdtemp(prefix='m2search'))
    try:
        (folder / f'{name}.mod').write_text(text, 'latin1', newline='\n')
        said = m2.compile_module(name, ready, source=folder / f'{name}.mod', out=folder)
        if said:
            return set()
        module = Module(everything[name], everything, folder)
        return {
            p
            for p, ours, theirs in module.pairs()
            if ours in module.ours and theirs in module.theirs and module.like(ours, theirs)
        }
    finally:
        m2.shutil.rmtree(folder)


def search_shapes(name, ready):
    """Like the search for orders, but for where the ELSEs are."""
    path = HERE / 'mod' / f'{name}.mod'
    text = path.read_text('latin1')
    everything = sources()
    module = Module(everything[name], everything)
    wanted = {}
    for p, ours, theirs in module.pairs():
        if (
            ours in module.ours
            and theirs in module.theirs
            and not module.like(ours, theirs)
            and not p.startswith('_')
        ):
            start, end = body_of(text, p)
            wanted[p] = shapes(text[start:end].rstrip('\n').split('\n'))

    def variant(i, chosen=None):
        out = text
        for p, all_shapes in sorted(wanted.items(), key=lambda x: -body_of(text, x[0])[0]):
            start, end = body_of(out, p)
            n = chosen.get(p) if chosen is not None else i
            if n is not None:
                out = (
                    out[:start]
                    + '\n'.join(all_shapes[min(n, len(all_shapes) - 1)])
                    + '\n'
                    + out[end:]
                )
        return out

    winners = {}
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        runs = range(1, max(map(len, wanted.values()), default=1))
        for i, good in zip(
            runs, pool.map(lambda i: try_one(name, variant(i), ready, everything), runs)
        ):
            for p in good & set(wanted):
                winners.setdefault(p, i)
    path.write_text(variant(0, winners), 'latin1', newline='\n')
    if wanted:
        print(f'{name}: the shape of {len(winners)} of {len(wanted)} found:', ' '.join(winners))
    m2.compile_module(name, ready)


def main(names):
    ready = m2.with_definitions()
    for name in names:
        search_shapes(name, ready)
        path = HERE / 'mod' / f'{name}.mod'
        text = path.read_text('latin1')
        everything = sources()
        module = Module(everything[name], everything)
        wanted = {}
        for p, ours, theirs in module.pairs():
            if (
                ours in module.ours
                and theirs in module.theirs
                and not module.like(ours, theirs)
                and not p.startswith('_')
            ):
                found = locals_of(text, p)
                if found and len(found[2]) > 1:
                    wanted[p] = orders(found[2], module.theirs[theirs])
        runs = max(map(len, wanted.values()), default=0)

        def variant(i, chosen=None):
            out = text
            for p, all_orders in sorted(wanted.items(), key=lambda x: -locals_of(text, x[0])[0]):
                start, end, _ = locals_of(out, p)
                n = chosen.get(p) if chosen is not None else i
                if n is not None:
                    out = out[:start] + all_orders[min(n, len(all_orders) - 1)] + out[end:]
            return out

        winners = {}
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            for i, good in enumerate(
                pool.map(lambda i: try_one(name, variant(i), ready, everything), range(runs))
            ):
                for p in good & set(wanted):
                    winners.setdefault(p, i)
        path.write_text(variant(0, winners), 'latin1', newline='\n')
        m2.compile_module(name, ready)
        if not wanted:
            continue
        print(f'{name}: {len(winners)} of {len(wanted)} found in {runs} runs:', ' '.join(winners))
        print('  not found:', ' '.join(p for p in wanted if p not in winners))


if __name__ == '__main__':
    main(sys.argv[1:])
