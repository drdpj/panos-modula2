"""Our own Panos as an ordinary program, for quick tries. run (DISC, COMMANDS) is as in acorn_panos.py.

It takes a second or two where Acorn's takes a minute, but only Acorn's says what is right."""

import os
import pathlib
import subprocess

TOP = pathlib.Path(__file__).resolve().parent.parent.parent
RUN_TOOL = os.environ.get('RUN_TOOL', str(TOP / 'build/m2src/run_tool.exe'))
SECONDS = 100


def run(disc, commands):
    marked = [f'{c}\n' for c in commands]
    done = subprocess.run(
        [RUN_TOOL, str(disc)],
        input=''.join(marked).encode('latin1'),
        capture_output=True,
        timeout=SECONDS,
    )
    text = done.stdout.decode('latin1').replace('\r', '')
    said = []
    for command in marked:
        before, _, text = text.partition(command)
        said.append(before)
    said = said[1:] + [text]
    return ['\n'.join(l for l in s.splitlines() if l.strip() not in ('', '->')) for s in said]
