"""autoname.py MODULE...: names the variables that draft.py invented, where their use says what they are.

`r7 := Allocate (...); IF r7 < 0` is a result, what is an index and is counted is `i`, and so on. The
others keep their names, such as r7 and v12, for someone to name. compare.py then shows that the code
is still the same."""

import re
import sys

from acorn import HERE
from imports import plain
from rename import procedure_range

INVENTED = r'(?:r[4-7]|v\d+|big\d+x*|unused\d+)'
BY_TYPE = {
    'TimeStamp': ['stamp'], 'DevicePtr': ['device', 'before'], 'StreamBlockPtr': ['stream'], 'CapabilitiesPtr': ['capabilities'],
    'IOCapabilities': ['capabilities'], 'DevInterfaceR': ['request'], 'OSFileArray': ['block'], 'TIME': ['tim'], 'CHAR': ['ch'],
    'MatchRecord': ['match'], 'String': ['text'],
}  # fmt: skip


def guesses(name, type_, body):
    """Names that a variable could have, the best first."""
    out = []
    if name.startswith('unused'):
        return ['unused', 'unused2', 'unused3']
    call = re.search(rf'\bOSByte \((\w+), (\w+), (\w+),', body)
    if call and name in call.groups():
        return [('x', 'y', 'carry')[call.groups().index(name)]]
    if type_ == 'INTEGER' and re.search(rf'\b{name} := [A-Z][\w.]* ?(\(|;|$)', body, re.M):
        out.append('result')
    if re.search(rf'\b{name} := LengthC \(', body) and len(re.findall(rf'\b{name} := ', body)) == 1:
        out.append('length')
    if type_ == 'CARDINAL' and (
        re.search(rf'FOR {name} :=', body)
        or re.search(rf'\[{name}\b', body)
        and re.search(rf'(INC|DEC) \({name}\)', body)
    ):
        out += ['i', 'j', 'k']
    out += BY_TYPE.get(type_, [])
    if type_.startswith('ARRAY') and type_.endswith('OF CHAR'):
        out.append('buffer')
    return out


def main(module):
    path = HERE / 'mod' / f'{module}.mod'
    text = path.read_text('latin1')
    for name in re.findall(r'(?m)^[ \t]*PROCEDURE (\w+)', plain(text)):
        start, end = procedure_range(text, name)
        part = text[start:end]
        if len(re.findall(r'(?m)^[ \t]*PROCEDURE ', part)) > 1:
            continue  # the ones inside it share its variables
        used = set(re.findall(r'\w+', plain(part))) | set(
            re.findall(r'(?m)^    (\w+) :', text[: text.find('PROCEDURE ')])
        )
        for old, type_ in re.findall(rf'(?m)^\s+({INVENTED}) : ([^;]*);', part):
            new = next((g for g in guesses(old, type_, part) if g not in used), None)
            if new:
                used.add(new)
                part = re.sub(rf'\b{old}\b', new, part)
        text = text[:start] + part + text[end:]
    path.write_text(text, 'latin1', newline='\n')
    left = len(re.findall(rf'(?m)^\s+{INVENTED} : ', text))
    return left


if __name__ == '__main__':
    for n in sys.argv[1:]:
        print(n, 'has', main(n), 'variables left to name')
