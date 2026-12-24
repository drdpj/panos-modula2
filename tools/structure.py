"""Find the IFs, loops and CASEs in one of Acorn's procedures. The compiler keeps them in order."""

import re

from expressions import X, both, const, is_const, negate, signed
from procs import target
from simulate import Statement, State, number, operands, pseudo

BRANCH = re.compile(r'B(R|EQ|NE|GT|HI|LE|LS|GE|HS|LT|LO|FC|FS) ')


# A test of a CASE, which has its value in a register: CMPD R0, 45 or CMPQD 3, R0
CASE_TEST = re.compile(
    r"CMPQ?D (?:(R[0-3]), (-?\d+|H'[0-9A-F]+)|(-?\d+|H'[0-9A-F]+), (R[0-3]))\s*$"
)


class Node:
    """A condition, and where it leads."""

    def __init__(self, start, end, x, taken, follows):
        self.start, self.end, self.x, self.true, self.false = start, end, x, taken, follows


class Context:
    def __init__(self, loop_end=None, repeat=None):
        self.loop_end, self.repeat = loop_end, repeat


class Structure:
    def __init__(self, procedure):
        self.p = procedure
        self.code, self.order = procedure.code, procedure.order
        self.remove_islands()
        self.position = {at: i for i, at in enumerate(self.order)}
        last = len(self.order) - 1
        while last > 0 and not self.code[self.order[last]][1].startswith('EXIT'):
            last -= 1
        if last and self.code[self.order[last - 1]][1].startswith('LPRD SP'):
            last -= 1
        self.exit = self.order[last]
        targets = {target(self.code[a][1]) for a in self.order if BRANCH.match(self.code[a][1])}
        # A VAR parameter may live in a register, and be stored at the end.
        while last > procedure.first:
            at = self.order[last - 1]
            m = re.match(r'MOV[BWD] (R[4-7]), 0\((\d+)\(FP\)\)\s*$', self.code[at][1])
            if (
                not m
                or int(m[2]) not in procedure.slots
                or not (
                    at in targets
                    or m[1] in procedure.cached
                    or self.exit in targets
                    and self.exit != self.order[last]
                )
            ):
                break
            procedure.cache(m[1], int(m[2]))
            last -= 1
            if at in targets:
                self.exit = at
        for register, (_, i) in procedure.cached.items():
            if register not in procedure.bound:
                procedure.first = min(procedure.first, i)
        self.back = {}
        for at in self.order:
            to = self.branch(at)
            if to is not None and to <= at:
                self.back.setdefault(to, []).append(at)
        self.done, self.dispatches = set(), {}
        self.function = procedure.heading.result is not None or self.sets_result()

    def remove_islands(self):
        """A branch that can't reach far enough goes to another one, which the compiler puts between two
        instructions with a branch around it. Leads the first straight to where it is going."""
        gone = {}
        for i in range(len(self.order) - 2):
            a, b, c = self.order[i : i + 3]
            around, island = self.code[a][1], self.code[b][1]
            if not (
                around.startswith('BR ')
                and island.startswith('BR ')
                and target(around) == c
                and self.code[a][0] == self.code[b][0] == 2
                and target(island) > c
            ):
                continue
            to = target(island)
            users = [
                x
                for x in self.order
                if BRANCH.match(self.code[x][1]) and target(self.code[x][1]) == b
            ]
            if not users:
                continue
            for x in users:
                size, text = self.code[x]
                self.code[x] = size, re.sub(r"H'[0-9A-F]+\s*$", f"H'{to:06X}", text)
            gone[a], gone[b] = c, to
            for x in (a, b):
                self.code[x] = self.code[x][0], 'NOP'
            for x in self.order:  # what went to the branch around goes on to what it led to
                size, text = self.code[x]
                if BRANCH.match(text) and target(text) == a:
                    self.code[x] = size, re.sub(r"H'[0-9A-F]+\s*$", f"H'{c:06X}", text)
        for x in self.order:
            size, text = self.code[x]
            if text.startswith('SVC'):
                i = self.order.index(x)
                after = [self.code[y][1] for y in self.order[i + 1 : i + 4]]
                if (
                    after[0].startswith('MOVQD 0, R0')
                    and after[1].startswith('BFC')
                    and after[2].startswith('COMD')
                ):
                    for y in self.order[i + 1 : i + 4]:
                        self.code[y] = self.code[y][0], 'NOP'
        for x in self.order:
            size, text = self.code[x]
            while (BRANCH.match(text) or text.startswith('DCW')) and target(text) in gone:
                text = re.sub(r"H'[0-9A-F]+\s*$", f"H'{gone[target(text)]:06X}", text)
            self.code[x] = size, text
        first = self.order[self.p.first] if self.p.first < len(self.order) else None
        self.order = [x for x in self.order if self.code[x][1] != 'NOP']
        if first in self.order:
            self.p.first = self.order.index(first)

    def sets_result(self):
        """Whether an undeclared procedure seems to return something."""
        if not getattr(self.p.heading, 'guessed', False):
            return False
        before = self.code[self.order[self.position[self.exit] - 1]][1]
        return bool(re.search(r', R0$', before.strip()))

    def branch(self, at):
        """Where a branch leads, or None."""
        text = self.code[at][1]
        return target(text) if BRANCH.match(text) else None

    def after(self, at):
        i = self.position[at] + 1
        return self.order[i] if i < len(self.order) else at + self.code[at][0]

    def before(self, at):
        return self.order[self.position[at] - 1]

    def statements(self):
        state = State(self.p)
        start = self.order[self.p.first] if self.p.first < len(self.order) else self.exit
        self.block(start, self.exit, state, Context())
        self.leave(state, self.exit, True)
        return state.statements

    # ---- one list of statements ----

    def block(self, at, end, state, context):
        last = -1
        while at < end:
            if at <= last:
                raise ValueError(f'going back from {last:05X} to {at:05X}')
            last = at
            if at in self.back and at not in self.done:
                following = self.loop(at, end, state)
                if following:
                    at = following
                    continue
            text = self.code[at][1]
            if self.is_trap(at):
                at = self.after(at)
                continue
            if text.startswith('BR '):
                at = self.jump(at, end, state, context)
                continue
            if BRANCH.match(text) or text.startswith('CASE'):
                at = self.choose(at, end, state, context)
                continue
            if text.startswith('LPRD SP'):
                at = self.after(at)
                continue
            if self.starts_case(at):
                at = self.case(at, end, state, context)
                continue
            state.step(at, text)
            at = self.after(at)
        if end != self.exit:
            state.flush()
        return at

    def is_trap(self, at):
        """A call for a failed check, which has no procedure at the other end."""
        text = self.code[at][1]
        if not text.startswith('BSR'):
            return False
        to = target(text)
        import acorn

        return acorn.image().mem[to] != acorn.ENTER

    def leave(self, state, at, last=False):
        """RETURN, or the end of the procedure."""
        if last and self.has_left(state.statements):
            state.flush()
        elif self.function and 'R0' in state.registers:
            state.emit('return', state.use(state.registers['R0']), at=at)
        elif not last:
            state.emit('return', None, at=at)
        else:
            state.flush()

    def has_left(self, statements):
        """Whether every way through some statements ends with RETURN."""
        if not statements:
            return False
        s = statements[-1]
        if s.kind == 'if':
            return (
                s.args[1] is not None
                and self.has_left(s.args[1])
                and all(self.has_left(b) for _, b in s.args[0])
            )
        return s.kind == 'return'

    def jump(self, at, end, state, context):
        to, following = target(self.code[at][1]), self.after(at)
        if loop := self.for_loop(at, to, following):
            return self.counted(at, loop, state)
        if to == context.loop_end:
            state.emit('exit', at=at)
        elif to == self.exit and not (self.exit == end and not self.function and following == end):
            self.leave(state, at)
        elif to != following and not (to >= end and following == end):
            state.emit('goto', to, at=at)
        else:
            state.flush()
        return following

    # ---- loops ----

    def for_loop(self, at, to, following):
        """(where the test begins, the branch back), if a jump begins a FOR."""
        for back in self.back.get(following, []):
            if back >= to and not self.code[back][1].startswith('BR ') and back not in self.done:
                if (
                    self.position[back] - self.position.get(to, 0) == 1
                    or to in self.position
                    and self.position[back] - self.position[to] < 4
                ):
                    return to, back
        return None

    def counted(self, at, loop, state):
        test, back = loop
        self.done.add(back)
        state.flush()
        compare = self.code[self.before(back)][1]
        limit_text, variable_text = operands(compare.partition(' ')[2].split(';')[0])
        step_at = self.before(test)
        step_text = self.code[step_at][1]
        name, _, rest = step_text.partition(' ')
        by = number(operands(rest)[0]) if re.match(r"-?\d|H'", operands(rest)[0]) else None
        first = (
            state.statements.pop()
            if state.statements and state.statements[-1].kind == 'assign'
            else None
        )
        limit = state.read(limit_text)
        variable = state.read(variable_text)
        if pseudo(variable) and self.code[back][1].startswith(('BGE', 'BLE')):
            pseudo(variable).signed = True
        inner = state.copy()
        self.block(self.after(at), step_at, inner, Context())
        state.emit(
            'for',
            variable,
            first.args[1] if first else X('name', '?'),
            limit,
            by,
            inner.statements,
            at=at,
        )
        for r in ('R0', 'R1', 'R2', 'R3'):
            state.registers.pop(r, None)
        return self.after(back)

    def loop(self, at, end, state):
        """A loop that begins here. Returns what follows it."""
        ends = [b for b in self.back[at] if b < end and b not in self.done]
        if not ends:
            return None
        last = max(ends)
        self.done.add(last)
        stop = self.after(last)
        state.flush()
        inner = state.copy()
        for r in ('R0', 'R1', 'R2', 'R3'):
            inner.registers.pop(r, None)
        if not self.code[last][1].startswith('BR '):
            self.block(at, stop, inner, Context(repeat=at))
            until = (
                inner.statements.pop()
                if inner.statements and inner.statements[-1].kind == 'until'
                else Statement('until', X('name', '?'))
            )
            state.emit('repeat', until.args[0], inner.statements, at=at)
        else:
            node = self.while_test(at, stop, inner)
            if node:
                self.block(node.end, last, inner, Context())
                state.emit('while', state.use(node.x), inner.statements, at=at)
            else:
                self.block(at, last, inner, Context(loop_end=stop))
                state.emit('loop', inner.statements, at=at)
        if self.code[last][1].startswith('BR '):
            state.registers = {
                k: v for k, v in state.registers.items() if k in ('R4', 'R5', 'R6', 'R7')
            }
        else:
            state.registers = dict(inner.registers)
        if stop <= at:
            raise ValueError(f'loop at {at:05X} goes back')
        return stop

    def while_test(self, at, stop, state):
        saved, statements = state.copy(), len(state.statements)
        node = self.condition_at(at, state)
        if (
            node
            and node.false == stop
            and node.true == node.end
            and len(state.statements) == statements
        ):
            return node
        if (
            node
            and node.true == stop
            and node.false == node.end
            and len(state.statements) == statements
        ):
            return Node(node.start, node.end, negate(node.x), node.end, stop)
        state.__dict__.update(saved.__dict__)
        return None

    # ---- conditions ----

    def condition_at(self, at, state):
        """Follows instructions to a conditional branch, and joins it to those after it. None if
        something else comes first."""
        while not BRANCH.match(self.code[at][1]):
            text = self.code[at][1]
            if text.startswith(('EXIT', 'CASE', 'RXP')) or self.starts_case(at):
                return None
            if self.is_trap(at):
                at = self.after(at)
                continue
            state.step(at, text)
            at = self.after(at)
            if at not in self.code:
                return None
        if self.code[at][1].startswith('BR '):
            return None
        node, joined = self.join(at, state)
        if joined:
            return self.condition_at(node, state)
        return node

    def simple(self, at, state):
        text = self.code[at][1]
        x = state.condition(text.split()[0])
        state.use(x)
        return Node(at, self.after(at), x, target(text), self.after(at))

    def join(self, at, state):
        """The longest condition that begins with the branch at `at`. If it only makes a TRUE or FALSE in
        a register, does that, and returns (what follows, True)."""
        nodes = [self.simple(at, state)]
        best, best_state = nodes[0], None
        trial = state.copy()
        if after := self.made_value(nodes[0], state):
            return after, True
        while len(nodes) < 40:
            start = nodes[-1].end
            count = len(trial.statements)
            following = self.next_test(start, trial)
            if following is None or len(trial.statements) != count:
                break
            node = self.simple(following, trial)
            node.start = start
            nodes.append(node)
            joined = self.reduce(list(nodes))
            if len(joined) == 1:
                best, best_state = joined[0], trial.copy()
                keep = state.copy()
                state.registers, state.calls = dict(trial.registers), list(trial.calls)
                if after := self.made_value(best, state):
                    return after, True
                state.registers, state.calls = keep.registers, keep.calls
        if best_state:
            state.registers, state.calls = best_state.registers, best_state.calls
            state.flag, state.left = best_state.flag, best_state.left
        return best, False

    def next_test(self, at, state):
        """Follows instructions that have no effect, to the next conditional branch."""
        for _ in range(60):
            if at not in self.code or at in self.back and at not in self.done:
                return None
            text = self.code[at][1]
            if text.startswith(('BR ', 'CASE', 'EXIT', 'LPRD', 'RXP')) or self.starts_case(at):
                return None
            if self.is_trap(at):
                at = self.after(at)
                continue
            if BRANCH.match(text):
                trial = state.copy()
                node, joined = self.join(at, trial) if self.may_make_value(at) else (None, False)
                if joined:
                    state.registers, state.calls, state.fresh = (
                        trial.registers,
                        trial.calls,
                        trial.fresh,
                    )
                    at = node
                    continue
                return at
            count = len(state.statements)
            state.step(at, text)
            if len(state.statements) != count:
                return None
            at = self.after(at)
        return None

    def may_make_value(self, at):
        """Whether a TRUE is put in a register soon after a branch."""
        i = self.position[at]
        for b in self.order[i + 1 : i + 14]:
            if re.match(r'MOVQD 1, R\d', self.code[b][1]) and self.is_diamond(b):
                return True
        return False

    def is_diamond(self, at):
        i = self.position[at]
        texts = [self.code[b][1] if b in self.code else '' for b in self.order[i : i + 3]]
        if len(texts) < 3:
            return False
        m = re.match(r'MOVQD 1, (R\d)', texts[0])
        return bool(
            m
            and texts[1].startswith('BR ')
            and re.match(rf'MOVQD 0, {m[1]}', texts[2])
            and target(texts[1]) == self.after(self.order[i + 2])
        )

    def made_value(self, node, state):
        """IF x THEN R := 1 ELSE R := 0 is how a Boolean is made. Returns what follows, or None."""
        at = node.end
        if not self.is_diamond(at):
            return None
        zero = self.order[self.position[at] + 2]
        if (node.true, node.false) == (at, zero):
            x = node.x
        elif (node.true, node.false) == (zero, at):
            x = negate(node.x)
        else:
            return None
        others = [
            a
            for a in self.order
            if BRANCH.match(self.code[a][1]) and target(self.code[a][1]) in (at, zero)
        ]
        if any(not node.start <= a < node.end for a in others):
            return None
        register = operands(self.code[at][1].partition(' ')[2])[1]
        state.use(x)
        if x.type is None or x.type.kind != 'BOOLEAN':
            from declarations import BASIC

            x = X(x.kind, *x.args, type=BASIC['BOOLEAN'])
        if register in self.p.bound or not register in 'R0R1R2R3':
            state.store(register, x, None, at)
        else:
            state.registers[register] = x
            state.fresh.add(register)
        return self.after(zero)

    def reduce(self, nodes):
        """Joins neighbouring conditions with AND and OR."""
        changed = True
        while changed and len(nodes) > 1:
            changed = False
            for i in range(len(nodes) - 1):
                a, b = nodes[i], nodes[i + 1]
                if any(b.start in (n.true, n.false) for n in nodes if n is not a):
                    continue
                new = None
                if a.true == b.start and a.false == b.false:
                    new = both('AND', a.x, b.x)
                elif a.true == b.start and a.false == b.true:
                    new = both('OR', negate(a.x), b.x)
                elif a.false == b.start and a.true == b.true:
                    new = both('OR', a.x, b.x)
                elif a.false == b.start and a.true == b.false:
                    new = both('AND', negate(a.x), b.x)
                if new:
                    nodes[i : i + 2] = [Node(a.start, b.end, new, b.true, b.false)]
                    changed = True
                    break
        return nodes

    def choose(self, at, end, state, context):
        """IF, or the test at the end of a REPEAT."""
        node, joined = self.join(at, state)
        if joined:
            return node
        state.flush()
        if context.repeat in (node.true, node.false) and context.repeat is not None:
            x = node.x if node.false == context.repeat else negate(node.x)
            state.emit('until', x, at=at)
            return node.end
        if node.true == node.false:
            state.emit('if', [(negate(node.x), [])], None, at=at)
            return node.end
        if node.true == node.end:
            x, otherwise = node.x, node.false
        elif node.false == node.end:
            x, otherwise = negate(node.x), node.true
        else:
            state.emit(
                'note', f'?? condition at {at:05X}: {node.x!r} {node.true:05X} {node.false:05X}'
            )
            return node.end
        if (
            otherwise == self.exit
            and end != self.exit
            or otherwise == context.loop_end
            or otherwise > end
            or otherwise < at
        ):
            state.emit('if', [(negate(x), [Statement('goto', otherwise)])], None, at=at)
            return node.end
        return self.alternatives(x, node.end, otherwise, end, state, context, at)

    def alternatives(self, x, start, otherwise, end, state, context, at):
        inner = state.copy()
        last = self.before(otherwise) if otherwise in self.position else None
        stop, final = None, otherwise
        if last is not None and last >= start and self.code[last][1].startswith('BR '):
            to = target(self.code[last][1])
            returns = to == self.exit and (self.function or end != self.exit)
            if to > otherwise and to <= end and to != context.loop_end and not returns:
                stop, final = to, last
        self.finish(start, final, inner, context)
        leaves = inner.statements and inner.statements[-1].kind in ('return', 'exit')
        if (
            stop is None
            and leaves
            and otherwise < end
            and context.repeat is None
            and (
                self.reads_first(otherwise)
                or self.is_long(last)
                and not self.has_forgotten(otherwise, state)
            )
        ):
            stop = end  # the compiler forgets what registers have after an IF, but not in its ELSE
        if stop is None:
            state.emit('if', [(x, inner.statements)], None, at=at)
            return otherwise
        other = state.copy()
        other.registers = dict(state.registers)
        self.finish(otherwise, stop, other, context)
        arms, rest = [(x, inner.statements)], other.statements
        if len(rest) == 1 and rest[0].kind == 'if':
            arms += rest[0].args[0]
            rest = rest[0].args[1]
        state.emit('if', arms, rest, at=at)
        self.merge(state, inner, other)
        return stop

    def is_long(self, at):
        """Whether a branch forward has two bytes for its distance, though one would do. The compiler
        does that when it goes over an ELSE."""
        return self.code[at][0] == 3 and target(self.code[at][1]) - at < 64

    def has_forgotten(self, at, state):
        """Whether what follows gets a variable from the frame that R0 to R3 have already."""
        held = [state.registers.get(f'R{i}') for i in range(4)]
        for a in self.order[self.position[at] :]:
            text = self.code[a][1].split(';')[0].strip()
            for slot in re.findall(r'(?:^|[ ,])(-?\d+)\((FP|SB)\)', text):
                if (
                    not text.endswith(f', {slot[0]}({slot[1]})')
                    and state.cell(slot[1], int(slot[0])) in held
                ):
                    return True
            if text.startswith(('CXP', 'BSR', 'CASE', 'EXIT', 'LPRD', 'BR ')):
                return False
        return False

    def reads_first(self, at):
        """Whether what follows uses something that is in R0 to R3 already."""
        written = set()
        for a in self.order[self.position[at] :]:
            if a == self.exit:
                return self.function and 'R0' not in written
            text = self.code[a][1].split(';')[0].strip()
            if BRANCH.match(text) or text.startswith(
                ('CXP', 'BSR', 'CASE', 'EXIT', 'LPRD', 'SVC', 'MOVS')
            ):
                return False
            name, _, rest = text.partition(' ')
            ops = operands(rest)
            only_written = (
                ops[-1]
                if ops
                and name.startswith(('MOV', 'ADDR', 'SPRD', 'NEG', 'COM', 'ABS'))
                and re.match(r'R\d$', ops[-1])
                else None
            )
            read = re.findall(r'\bR[0-3]\b', ' '.join(ops[:-1] if only_written else ops))
            if any(r not in written for r in read):
                return True
            if only_written:
                written.add(only_written)
        return False

    def finish(self, start, end, state, context):
        """A list of statements that may be the last in the procedure."""
        at = self.block(start, end, state, context)
        last = state.statements[-1].kind if state.statements else None
        if (
            at == self.exit == end
            and self.function
            and 'R0' in state.registers
            and not self.has_left(state.statements)
        ):
            self.leave(state, end, True)
        state.flush()

    def merge(self, state, a, b):
        for r in ('R0', 'R1', 'R2', 'R3'):
            if (
                r in a.registers
                and r in b.registers
                and a.registers[r] is not state.registers.get(r)
            ):
                state.registers[r] = a.registers[r]
                if a.registers[r] != b.registers[r]:
                    state.registers[r] = X('name', f'?({a.registers[r]!r} | {b.registers[r]!r})')

    # ---- CASE ----

    def starts_case(self, at):
        """Whether the test here chooses between more than two things."""
        return self.dispatch(at) is not None

    def dispatch(self, at):
        """If a CASE begins here, ({value: where its statements are}, where those for other values are).

        The compiler has several ways to choose: one test for each value, tests that halve what is left,
        a table, or some of each. This runs the instructions for each value that they mention."""
        if at in self.dispatches:
            return self.dispatches[at]
        self.dispatches[at] = found = self.find_dispatch(at)
        return found

    def find_dispatch(self, at):
        first = CASE_TEST.match(self.code[at][1])
        if not first:
            return None
        register = first[1] or first[4]
        region = self.dispatch_region(at, register)
        if region is None:
            return None
        values, tables = region
        labels, other = {}, None
        for v in sorted(values):
            to, chosen = self.run_dispatch(at, register, v)
            if chosen:
                labels[v] = to
            else:
                other = to
        labels = {v: a for v, a in labels.items() if a != other}
        return (
            (labels, other)
            if other is not None and labels and (tables or len(labels) > 1)
            else None
        )

    def dispatch_region(self, at, register):
        """(the values that a CASE's instructions mention, whether it has a table), or None if they
        aren't those of a CASE."""
        todo, seen, values, table, added = [at], set(), set(), False, 0
        while todo:
            a = todo.pop()
            while a not in seen and a in self.position:
                seen.add(a)
                text = self.code[a][1]
                if m := CASE_TEST.match(text):
                    if (m[1] or m[4]) != register:
                        return None
                    v = signed(number(m[2] or m[3]))
                    values |= {v - 1, v, v + 1}
                    following = self.code[self.after(a)][1]
                    if not re.match(r'B(EQ|HI|HS|LO|LS|GT|GE|LT|LE) ', following):
                        return None
                elif text.startswith('BEQ '):
                    pass
                elif text.startswith('BR '):
                    break
                elif BRANCH.match(text):
                    todo.append(target(text))
                elif m := re.match(rf"(ADDQD|ADDD|SUBD) (-?\d+|H'[0-9A-F]+), {register}\s*$", text):
                    added = signed(number(m[2])) * (-1 if m[1] == 'SUBD' else 1)
                elif text.startswith('CASE') and f'[{register}:' in text:
                    table, n = True, 0
                    i = self.position[a] + 1
                    while i + n < len(self.order) and self.code[self.order[i + n]][1].startswith(
                        'DCW'
                    ):
                        values.add(n - added)
                        n += 1
                    break
                else:
                    return None
                a = self.after(a)
        return values, table

    def run_dispatch(self, at, register, v):
        """Where a CASE goes with a value, and whether that is because of a label."""
        while True:
            text = self.code[at][1]
            if m := CASE_TEST.match(text):
                n = signed(number(m[2] or m[3]))
                # what BHI tests: whether the first operand is greater
                a, b = (v, n) if m[1] else (n, v)
                self.pair = a, b
            elif text.startswith('CASE'):
                return target(self.code[self.order[self.position[at] + 1 + v]][1]), True
            elif text.startswith('BR '):
                return target(text), False
            elif BRANCH.match(text):
                a, b = self.pair
                if text[1:3] in ('HI', 'LO', 'HS', 'LS'):
                    a, b = a & 0xFFFFFFFF, b & 0xFFFFFFFF
                taken = {
                    'EQ': a == b,
                    'HI': a > b,
                    'GT': a > b,
                    'HS': a >= b,
                    'GE': a >= b,
                    'LO': a < b,
                    'LT': a < b,
                    'LS': a <= b,
                    'LE': a <= b,
                }[text[1:3]]
                if taken and text.startswith('BEQ'):
                    return target(text), True
                if taken:
                    at = target(text)
                    continue
            else:
                m = re.match(r"(\w+) (-?\d+|H'[0-9A-F]+), ", text)
                v += signed(number(m[2])) * (-1 if m[1] == 'SUBD' else 1)
            at = self.after(at)

    def case(self, at, end, state, context):
        labels, other = self.dispatch(at)
        first = CASE_TEST.match(self.code[at][1])
        variable = state.read(first[1] or first[4])
        state.use(variable)
        state.flush()
        arms = sorted(set(labels.values()))
        stop = None
        for start in arms[1:] + [other]:
            if start not in self.position:
                continue
            last = self.before(start)
            if self.code[last][1].startswith('BR '):
                to = target(self.code[last][1])
                if (
                    to >= max(arms)
                    and to != self.exit
                    and to != context.loop_end
                    or to == self.exit == end
                    and not self.function
                ):
                    stop = (
                        to if stop is None or to == stop else max(stop, to) if to <= end else stop
                    )
        if stop is None or stop < other:
            stop = max(other, stop or 0)
        out = []
        for i, start in enumerate(arms):
            limit = arms[i + 1] if i + 1 < len(arms) else other if other > start else stop
            limit = min([limit] + ([other] if other > start else []))
            inner = state.copy()
            last = self.before(limit)
            final = (
                last
                if self.code[last][1].startswith('BR ') and target(self.code[last][1]) == stop
                else limit
            )
            self.finish(start, final, inner, context)
            out.append(([v for v, a in labels.items() if a == start], inner.statements))
        rest = None
        if other < stop:
            inner = state.copy()
            self.finish(other, stop, inner, context)
            rest = inner.statements
        state.emit('case', variable, out, rest, at=at)
        for r in ('R0', 'R1', 'R2', 'R3'):
            state.registers.pop(r, None)
        return stop
