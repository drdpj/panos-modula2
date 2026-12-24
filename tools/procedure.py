"""One of Acorn's procedures, with the names that our declarations give to what it uses."""

import re
import sys

import acorn
from declarations import BASIC, WORD, Declarations, Heading, Type, Var, global_layout, target
from expressions import NIL, Place, X, const, place_text, place_type
from simulate import Pseudo, With, operands

SAVED = ('R4', 'R5', 'R6', 'R7')


class Program:
    """All that is known of the names in Acorn's program."""

    def __init__(self, sources, public):
        self.modules, self.at = {}, {}
        self.numbers = {}
        for path in sources:
            try:
                d = Declarations(path)
            except (SyntaxError, TypeError) as e:
                print(f'{path.name}: {e}', file=sys.stderr)
                continue
            number = re.search(r'module (\d+)', d.text)
            d.number = int(number[1]) if number else None
            self.modules[d.name] = d
            self.numbers[d.number] = d
            for h in d.procedures.values():
                if h.address is not None:
                    self.at[h.address] = (d.name, h)
        self.public = public

    def heading(self, address):
        """(module, name, heading) of the procedure at an address."""
        if address in self.at:
            module, h = self.at[address]
            return module, h.name, h
        if address in self.public:
            module, name = self.public[address]
            d = Declarations.definition(module)
            return module, name, d.procedures.get(name) if d else None
        return None, f'P{address:05X}', None


def module_sources():
    """The implementation modules, and the definitions of those that were written in assembler."""
    out = sorted((acorn.HERE / 'mod').glob('*.mod'))
    done = {p.stem for p in out}
    for p in sorted((acorn.HERE / 'def').glob('*.def')):
        if p.stem not in done and re.search(r'module \d+\s+of', p.read_text('latin1')):
            out.append(p)
    return out


def words_taken(address):
    """How many words of arguments a procedure takes off the stack."""
    r = acorn.image()
    body = acorn.listing_until_return(r, address, address + 9000)
    last = body[-1][2]
    nested = last.startswith('RET')  # its last word is the frame of the procedure that it is in
    return (
        int(last.split()[1].split(':')[0]) // WORD - nested
        if nested or last.startswith('RXP')
        else 0
    )


class Procedure:
    strings = {}  # {offset of a string: the places that use it}

    def __init__(self, program, module_number, start, body, heading=None):
        self.program, self.number, self.start, self.body = program, module_number, start, body
        self.module = program.numbers.get(module_number)
        self.heading = heading or self.guess()
        self.static_start = acorn.data_range(module_number)[0]
        variables = self.module.variables if self.module else []
        self.cells, self.data, _ = global_layout(variables)
        self.bound, self.extra, self.slots = {}, {}, self.heading.slots()
        self.code = {at: (size, text) for at, size, text in body}
        self.order = [at for at, _, _ in body]
        self.withs, self.unknown, self.cached = [], {}, {}
        self.now = 0  # the address of the instruction that is being followed
        self.first = self.prologue()

    def guess(self):
        """Invents parameters for a procedure that hasn't been declared."""
        words = words_taken(self.start)
        h = Heading(f'P{self.start:05X}', [Pseudo(f'p{12 + 4 * i}') for i in range(words)], None)
        h.guessed, h.guesses = True, {}
        return h

    # ---- the beginning ----

    def prologue(self):
        """Binds registers to parameters and to big variables. Returns where the statements start."""
        i, big = 1, [v for v in self.heading.locals if v.big]
        self.big_locals, self.big_places = {}, []
        for v in self.heading.locals:
            if m := re.search(r'\b[rR]([4-7])\b', v.note):
                self.bound[f'R{m[1]}'] = self.variable(v)
        pending = None
        while i < len(self.body):
            at, _, text = self.body[i]
            name, _, rest = text.partition(' ')
            ops = operands(rest.split(';')[0])
            if pending is not None and (copied := self.copied_record(i)):
                pending = None
                i += copied[0]
                if copied[1] in SAVED:
                    self.bound[copied[1]] = self.frame_cell(copied[2])
                continue
            if fixed := self.copied_fixed_array(i):
                i += 6
                if fixed[0] in SAVED:
                    self.bound[fixed[0]] = self.frame_cell(fixed[1])
                continue
            if name == 'SPRD' and ops[0] == 'SP' and pending is None:
                self.saved_stack = ops[1]
            elif name == 'SPRD' and ops[0] == 'SP':
                v = big.pop(0) if big else self.invented(pending)
                self.big_places.append((v, ops[1]))
                x = X('adr', Place(('var', v)))
                if ops[1] in SAVED:
                    self.bound[ops[1]] = x
                else:
                    self.big_locals[int(ops[1].split('(')[0])] = x
                pending = None
            elif name.startswith('ADJSP') and re.match(r"-?\d|H'", ops[0]):
                t = ops[0]
                pending = int(t[2:], 16) if t.startswith("H'") else int(t)
            elif copied := self.copied_array(i):
                i += 6
                if copied in SAVED:
                    self.bound[copied] = self.frame_cell(
                        int(operands(self.body[i - 3][2][5:])[0].split('(')[0])
                    )
            elif cached := self.is_cached(name, ops):
                self.cached[ops[1]] = cached, i
            elif self.is_parameter(name, ops):
                self.bound[ops[1]] = self.frame_cell(int(ops[0].split('(')[0]), name)
            else:
                break
            i += 1
        return i

    def invented(self, size):
        """A big variable that hasn't been declared."""
        name = f'big{size}'
        while name in self.unknown:
            name += 'x'
        known = self.told(name) or self.heading.guesses.get(name)
        v = self.unknown[name] = Pseudo(name, known)
        v.big_size, v.big = size, True
        return v

    def is_cached(self, name, ops):
        """Whether an instruction gets what a VAR parameter leads to, for a register to keep."""
        m = re.match(r'0\((\d+)\(FP\)\)$', ops[0]) if ops else None
        good = (
            m
            and name in ('MOVD', 'MOVZBD')
            and ops[1] in SAVED
            and ops[1] not in self.bound
            and int(m[1]) in self.slots
        )
        end = ';'.join(t.strip() for _, _, t in self.body[-6:])
        return (
            int(m[1]) if good and re.search(rf'MOV[BD] {ops[1]}, 0\({m[1]}\(FP\)\)', end) else None
        )

    def cache(self, register, offset):
        v, _ = self.slots[offset]
        self.bound[register] = X('place', Place(('var', v)), type=v.type)

    def copied_record(self, i):
        """A record that isn't VAR is copied too. Returns (instructions, where the copy's address is kept,
        the parameter), or None."""
        text = ';'.join(t for _, _, t in self.body[i : i + 6])
        for count, pattern in (
            (5, r'MOVD (\d+)\(FP\), R1;SPRD SP, R2;MOV\w+ \S+, R0;MOVS\w[^;]*;SPRD SP, (\S+)'),
            (3, r"SPRD SP, R0;[^;]*; MOVM\w 0\((\d+)\(FP\)\), 0\(R0\)[^;]*;SPRD SP, (\S+)"),
        ):
            if m := re.match(pattern, text):
                return count, m[2], int(m[1])
        return None

    def copied_fixed_array(self, i):
        """An array of a known size is copied in much the same way. Returns (where the copy's address is
        kept, the parameter), or None."""
        text = ';'.join(t for _, _, t in self.body[i : i + 6])
        pattern = r"MOV\w+ [^,]+, R0;ADJSP\w [^;]+;MOVD (\d+)\(FP\), R1;SPRD SP, R2;MOVS\w[^;]*;SPRD SP, (\S+)"
        m = re.match(pattern, text)
        return (m[2], int(m[1])) if m else None

    def copied_array(self, i):
        """An open array that isn't VAR is copied to the stack if the procedure changes it. Returns where
        the address of the copy is kept, or None."""
        texts = [t for _, _, t in self.body[i : i + 8]]
        pattern = r'MOVD \d+\(FP\), R0;ADDQD 1, R0;ADJSPD R0;MOVD (\d+)\(FP\), R1;SPRD SP, R2;MOVS\w.*;SPRD SP, (\S+)'
        m = re.match(pattern, ';'.join(texts))
        return m[2] if m else None

    def is_parameter(self, name, ops):
        if (
            name not in ('MOVD', 'MOVZBD')
            or ops[1] not in SAVED
            or ops[1] in self.bound
            or ops[1] in self.cached
        ):
            return False
        m = re.match(r'(\d+)\(FP\)$', ops[0])
        again = sum(
            bool(re.search(rf'(^| |\(){re.escape(ops[0])}', t.split(';')[0]))
            for _, _, t in self.body
        )
        if not m or int(m[1]) not in self.slots or self.local_copy(self.frame_cell(int(m[1]))):
            return False
        return again == 1  # or else it is for a WITH

    # ---- names ----

    def variable(self, v):
        if v.big or getattr(v, 'open', False) or v.by_var:
            return X('adr', Place(('var', v)))
        return X('place', Place(('var', v)), type=v.type)

    def frame_cell(self, offset, _=None):
        if offset == 8:
            return X('static')
        if offset > 0:
            if offset not in self.slots:
                return X('name', f'?frame{offset}')
            v, is_count = self.slots[offset]
            return X('count', v, type=BASIC['CARDINAL']) if is_count else self.variable(v)
        if offset in self.big_locals:
            return self.big_locals[offset]
        if offset in self.extra:
            return self.extra[offset]
        k = -offset // WORD - 1
        if offset % WORD == 0 and k < len(self.heading.locals):
            return self.variable(self.heading.locals[k])
        return self.pseudo(f'v{-offset}')

    def follows_itself(self, register):
        """Whether a register goes along a list, so that it must be a variable."""
        pattern = rf'MOVD -?\d+\({register}\), {register}\s*$|CMPQ?D [^,]+, {register}\b|CMPD {register}, '
        return any(re.match(pattern, t) for _, _, t in self.body)

    def is_base(self, register, at):
        """Whether something is reached through a register, before it gets another value."""
        i = next((i for i, x in enumerate(self.body) if x[0] == at), 0)
        for _, _, t in self.body[i + 1 :]:
            text = t.split(';')[0].strip()
            if re.search(rf'\({register}\)|\b{register}\[', text):
                return True
            if re.search(rf', {register}$', text) and not text.startswith('CMP'):
                return False
        return False

    def told(self, name):
        """The type that a module gives to an invented variable, in (*type Procedure.r7=Type*)."""
        text = self.module.text if self.module else ''
        m = re.search(rf'\(\*type {self.heading.name}\.{re.escape(name)}=(\w+)\*\)', text)
        if not m:
            return None
        for path in (
            sorted((acorn.HERE / 'def').glob('*.def')) if m[1] not in self.module.types else ()
        ):
            d = Declarations.definition(path.stem)
            if d and m[1] in d.types:
                return d.types[m[1]]
        return self.module.types.get(m[1])

    def outer_cell(self, offset):
        """A variable of the procedure that this one is in."""
        outer = self.heading.outer
        slots = outer.slots() if outer else {}
        if offset in slots:
            v, is_count = slots[offset]
            return X('count', v, type=BASIC['CARDINAL']) if is_count else self.variable(v)
        if offset == 8:
            return X('static')
        k = -offset // WORD - 1
        if outer and 0 <= k < len(outer.locals):
            return self.variable(outer.locals[k])
        if offset > 0:
            return self.pseudo(f'?outer{offset}')
        # A variable of the outer procedure that has no name yet. It isn't to be declared here.
        key = f'outer {-offset}'
        v = self.unknown.setdefault(key, Pseudo(f'v{-offset}', self.heading.guesses.get(key)))
        return X('place', Place(('var', v)), type=v.type)

    def pseudo(self, name):
        v = self.unknown.get(name)
        if v is None:
            v = self.unknown[name] = Pseudo(name, self.told(name) or self.heading.guesses.get(name))
        return X('place', Place(('var', v)), type=v.type)

    def is_extra(self, offset):
        """Whether a word of the frame is only the limit of a FOR, which the compiler keeps there."""
        slot = f'{offset}(FP)'
        texts = [t.split(';')[0].strip() for _, _, t in self.body]
        users = [i for i, t in enumerate(texts) if slot in t]
        if (
            users
            and len(users) % 2 == 0
            and all(self.is_spill(slot, texts, a, b) for a, b in zip(users[::2], users[1::2]))
        ):
            return True
        reads = [
            i for i in users if not re.match(rf'MOV\w+ \S+( |.*, ){re.escape(slot)}$', texts[i])
        ]
        return (
            bool(reads)
            and len(users) > len(reads)
            and all(
                re.match(rf'CMPD {re.escape(slot)}, ', texts[i])
                and re.match(r'B(HS|GE|LS|LE) \*-', texts[i + 1])
                for i in reads
            )
        )

    def is_spill(self, slot, texts, first, second):
        """Whether a word of the frame only holds one operand while a call works out the other."""
        if (
            not re.match(rf'MOV[BD] R[0-3], {re.escape(slot)}$', texts[first])
            or second - first > 14
        ):
            return False
        between = texts[first + 1 : second]
        calls = [t for t in between if t.startswith(('CXP', 'BSR'))]
        return len(calls) == 1 and all(
            t.startswith(('CXP', 'BSR'))
            or re.search(r', (TOS|R[0-3])$', t)
            or t.startswith('ADDQD')
            for t in between
        )

    def is_extra_text(self, text):
        m = re.match(r'(-\d+)\(FP\)$', text)
        return bool(m)

    def static_cell(self, offset):
        if offset == 4:
            return X('str', b'', 0)
        if offset == 8:
            return const(NIL)
        if offset in self.cells:
            return self.variable(self.cells[offset])
        for start, v in self.data.items():
            if start <= offset < start + v.type.size:
                p = Place(('var', v), offset - start)
                return X('place', p, type=place_type(p))
        return self.pseudo(f'g{offset}')

    def string(self, offset):
        r = acorn.image()
        at = r.u32(self.static_start + 4) + offset
        end = r.mem.index(0, at)
        text = bytes(r.mem[at:end])
        if len(text) > 1:
            self.strings.setdefault(offset, set()).add((self.start, self.now))
        return X('str', text, offset)

    def external(self, index, offset, step):
        kind, value = acorn.link(self.number, index)
        if kind == 'code':
            return (
                X('proc', self.call_name(value)[0])
                if offset == 0
                else X('name', f'?P{value:X}+{offset}')
            )
        return self.foreign(value + offset, step)

    def foreign(self, address, step):
        """A variable of another module."""
        number = max(
            (
                m
                for m in acorn.image().mods
                if m['sb'] <= address and m['sb'] >= acorn.image().base[4]
            ),
            key=lambda m: m['sb'],
        )['no']
        d, offset = self.program.numbers.get(number), address - acorn.data_range(number)[0]
        if d:
            cells, data, _ = global_layout(d.variables)
            v = cells.get(offset)
            if v:
                shown = Var(v.name, v.type)
                if v.name not in self.module.imported if self.module else True:
                    shown.name = f'{d.name}.{v.name}'
                return self.variable(shown)
        name = f'{d.name if d else "M" + str(number)}.g{offset}'
        return self.pseudo(name)

    def call_name(self, address):
        module, name, heading = self.program.heading(address)
        if module and self.module and module != self.module.name:
            if self.module.imported.get(name, (None,))[0] != module:
                name = f'{module}.{name}'
        return name, heading

    def linked(self, index):
        kind, value = acorn.link(self.number, index)
        if kind != 'code':
            return f'?link{index}', None, 0
        name, heading = self.call_name(value)
        return name, heading, words_taken(value)

    def local(self, at):
        from procs import target as branch

        to = branch(self.code[at][1])
        name, heading = self.call_name(to)
        r = acorn.image()
        last = acorn.listing_until_return(r, to, to + 9000)[-1][2]
        return (
            name,
            heading,
            int(last.split()[1].split(':')[0]) // WORD if last.startswith('RET') else 0,
        )

    def becomes_address(self, register, at):
        """Whether the instructions after this make the register into the address of an element."""
        i = next((i for i, x in enumerate(self.body) if x[0] == at), None)
        if i is None:
            return False
        for _, _, text in self.body[i + 1 : i + 6]:
            if re.match(rf'ADDR \S+\[{register}:[BWDQ]\], {register}\b', text):
                return True
            if not re.match(
                rf"(ADDQD|ADDD|SUBD|LSHD|MULD|MEID) [^,]+, {register}\s*$", text.split(';')[0]
            ):
                return False
        return False

    def cast(self, x):
        """The pointer type that a module says a number stands for, in (*cast Name=Type*)."""
        if (
            x.kind != 'place'
            or x.args[0].root[0] != 'var'
            or x.args[0].offset
            or x.args[0].indexes
            or not self.module
        ):
            return None
        v = x.args[0].root[1]
        m = re.search(rf'\(\*cast {v.name}=(\w+)\*\)', self.module.text)
        return (
            self.module.types.get(m[1])
            if m and v.type and v.type.kind in ('CARDINAL', 'INTEGER', 'WORD')
            else None
        )

    def local_copy(self, value):
        """(name, type) of the variable that a module says a parameter is copied to, in
        (*local StreamNumber=stream:StreamBlockPtr*)."""
        if (
            value.kind != 'place'
            or value.args[0].root[0] != 'var'
            or value.args[0].offset
            or not self.module
        ):
            return None
        v = value.args[0].root[1]
        if v not in self.heading.parameters:
            return None
        m = re.search(rf'\(\*local {v.name}=(\w+):(\w+)\*\)', self.module.text)
        return (m[1], self.module.types.get(m[2])) if m else None

    def keep(self, register, value, state, at):
        """A register that no variable is bound to is the subject of a WITH, or a variable."""
        if self.becomes_address(register, at):
            state.registers[register] = value
            state.temporary.add(register)
            return True
        state.temporary.discard(register)
        if copy := self.local_copy(value):
            v = self.unknown.setdefault(register.lower(), Pseudo(copy[0], copy[1]))
            v.name = copy[0]
            x = X('place', Place(('var', v)), type=v.type)
            state.emit('assign', x, value, at=at)
            state.registers[register] = x
            return True
        type_ = None
        if self.heading.name.startswith('_') and value.kind != 'adr':
            return False  # the start of a module has no variables of its own
        if value.kind == 'call' or self.follows_itself(register) or not self.is_base(register, at):
            pass  # there can't be a WITH of what a function returns
        elif value.kind == 'adr':
            type_ = place_text(value.args[0], stop=True)[1]
        elif value.type and value.type.kind == 'pointer':
            type_ = target(value.type)
        if type_ and type_.kind == 'record':
            w = With(type_, value)
            state.registers[register] = X('adr', Place(('with', w)))
            state.emit('with', w, at=at)
            return True
        x = self.pseudo(register.lower())
        state.learn(x, value)
        x = self.pseudo(register.lower())
        state.emit('assign', x, value, at=at)
        state.registers[register] = x
        return True
