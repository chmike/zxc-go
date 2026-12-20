# Builds Go assembly from a function of the C reference compiled by clang
# for x86-64 (an ELF object, position independent, one section per
# function, no jump tables). The machine code is copied byte for byte into
# one TEXT symbol: the entry function first, then the functions of the
# object it calls, then the constants they load, each at its alignment.
# The bytes keep their order, so the branches inside a function keep their
# targets; the generator only fills in the 32-bit displacements that the
# relocations leave to the linker (R_X86_64_PC32, R_X86_64_PLT32): calls to
# the copied functions and RIP-relative addresses of the copied constants.
# Anything else, a call out of the object included, stops it.
#
# The C code wants a stack aligned to 16 bytes, which Go does not keep:
# the TEXT symbol has a frame as large as the code's deepest call chain,
# which its prologue grows the stack for, aligns the stack pointer at the
# frame's top and calls the code there, a TEXT symbol of its own; RBX,
# which the code saves, keeps the frame's stack pointer. Registers need no care: the ABI0 wrapper of
# the Go caller reloads R14 (g) and X15 (zero) after the call.
#
# Usage: gen_c_amd64.py object symbol goname argname argtype header > out.s
import os, subprocess, sys, re

OBJDUMP = os.environ.get('LLVM_OBJDUMP', 'llvm-objdump-18')

obj, sym, goname, arg, argtype, header = sys.argv[1:7]


def run(*args):
    return subprocess.run([OBJDUMP] + list(args) + [obj],
                          capture_output=True, text=True, check=True).stdout


def die(msg):
    sys.exit('gen_c_amd64.py: ' + msg)


def sbytes(sec):
    # The bytes of a section.
    b = bytearray()
    for line in run('-s', '-j', sec).splitlines():
        m = re.match(r'\s([0-9a-f]{4,}) ((?:[0-9a-f]{2,8} ?){1,4})', line)
        if m:
            b += bytes.fromhex(m.group(2).replace(' ', ''))
    return bytes(b)


def insns(sec):
    # [(offset, text)] of a text section.
    out = []
    for line in run('-d', '--no-show-raw-insn', '--section=' + sec).splitlines():
        m = re.match(r'\s*([0-9a-f]+):\s+(.*)$', line)
        if m:
            out.append((int(m.group(1), 16), re.sub(r'\s+', ' ', m.group(2)).strip()))
    return out


# Sections: name -> (size, alignment, kind).
sections = {}
for line in run('-h').splitlines():
    m = re.match(r'\s*\d+ (\S+)\s+([0-9a-f]+) [0-9a-f]+ (TEXT|DATA|BSS)?', line)
    if m:
        sections[m.group(1)] = (int(m.group(2), 16), m.group(3))
align = {}
for line in subprocess.run([os.environ.get('READELF', 'readelf'), '-SW', obj], capture_output=True, text=True,
                           check=True).stdout.splitlines():
    if re.match(r'\s*\[\s*\d+\] ', line):
        f = line.split(']', 1)[1].split()
        if f and f[-1].isdigit():
            align[f[0]] = int(f[-1])
for p in sections:
    if p.startswith('.rodata') and p not in align:
        die('no alignment for ' + p)

# Symbols: name -> (section, value).
symbols = {}
for line in run('-t').splitlines():
    m = re.match(r'([0-9a-f]{16}) .{7} (\S+)\s+[0-9a-f]+ (?:\.hidden )?(\S+)$', line)
    if m:
        symbols[m.group(3)] = (m.group(2), int(m.group(1), 16))

relocs = {}
cur = None
for line in run('-r').splitlines():
    m = re.match(r'RELOCATION RECORDS FOR \[(\S+)\]:', line)
    if m:
        cur = relocs.setdefault(m.group(1), [])
        continue
    m = re.match(r'([0-9a-f]{16}) (R_X86_64_\S+)\s+(\S+?)(?:([+-])0x([0-9a-f]+))?$', line.strip())
    if m and cur is not None:
        add = int(m.group(5) or '0', 16) * (-1 if m.group(4) == '-' else 1)
        cur.append((int(m.group(1), 16), m.group(2), m.group(3), add))


def resolve(target):
    # (section, offset) of a relocation target.
    if target in sections:
        return target, 0
    if target in symbols:
        return symbols[target]
    die('unknown target ' + target)


# Functions reachable by calls, in order of discovery; then the constants.
funcs = ['.text.' + sym]
pools = []
i = 0
while i < len(funcs):
    for off, typ, target, add in relocs.get(funcs[i], []):
        if typ not in ('R_X86_64_PC32', 'R_X86_64_PLT32'):
            die('relocation %s in %s' % (typ, funcs[i]))
        sec, _ = resolve(target)
        if sec.startswith('.text.'):
            if sec not in funcs:
                funcs.append(sec)
        elif sec.startswith('.rodata'):
            if sec not in pools:
                pools.append(sec)
        else:
            die('reference to %s (%s) in %s' % (target, sec, funcs[i]))
    i += 1
for p in pools:
    if relocs.get(p):
        die('relocations inside the constants ' + p)

# Layout, in bytes from the start of the copied code, a TEXT symbol of its
# own, which the linker puts on a 32-byte boundary.
base, data, at = {}, bytearray(), 0
for f in funcs:
    base[f] = at
    b = sbytes(f)
    if not b:
        die('no code in ' + f)
    data += b
    at += len(b)
for p in pools:
    a = max(align[p], 1)
    if a > 32:
        die('constants aligned to %d bytes' % a)
    while at % a:
        data.append(0xCC)
        at += 1
    base[p] = at
    data += sbytes(p)
    at = len(data)

for f in funcs:
    for off, typ, target, add in relocs.get(f, []):
        sec, val = resolve(target)
        p = base[f] + off
        v = base[sec] + val + add - p
        data[p:p + 4] = (v & 0xFFFFFFFF).to_bytes(4, 'little')

# Checks: no instruction that leaves the copied code but the calls fixed
# above, and no system call.
for f in funcs:
    for off, txt in insns(f):
        if re.match(r'(syscall|int\b|jmpq?\s+\*|callq?\s+\*)', txt):
            die('unsupported instruction in %s: %s' % (f, txt))
        if re.match(r'callq?\b', txt) and not any(
                r[0] == off + 1 for r in relocs.get(f, [])):
            die('call without relocation in %s: %s' % (f, txt))


# The stack the code needs: the frames of its functions, deepest call chain
# first, plus a return address per call. A frame is taken as every push and
# every decrement of the stack pointer anywhere in the function, aligning
# ones included, which can only overestimate it.
def frame(f):
    n = 8
    for off, txt in insns(f):
        if re.match(r'pushq? ', txt):
            n += 8
        m = re.match(r'subq? \$0x([0-9a-f]+), %rsp', txt)
        if m:
            n += int(m.group(1), 16)
        m = re.match(r'andq? \$-(\d+), %rsp', txt)
        if m:
            n += int(m.group(1))
    return n


def callees(f):
    return [resolve(t)[0] for o, typ, t, a in relocs.get(f, [])
            if resolve(t)[0].startswith('.text.')]


def depth(f, seen=()):
    if f in seen:
        die('recursion through ' + f)
    return frame(f) + max([depth(c, seen + (f,)) for c in callees(f)] or [0])


need = depth(funcs[0])
size = (need + 16 + 256 + 15) // 16 * 16

if header:
    print(header.rstrip('\n') + '\n')
print('#include "textflag.h"\n')
print('// func %s(%s *%s)' % (goname, arg, argtype))
print('// The C code needs %d bytes of stack: it runs in the frame.' % need)
print('TEXT ·%s(SB), $%d-8' % (goname, size))
print('\tMOVQ\t%s+0(FP), DI' % arg)
print('\tMOVQ\tSP, BX')
print('\tLEAQ\t%d(SP), AX' % size)
print('\tANDQ\t$-16, AX')
print('\tMOVQ\tAX, SP')
print('\tCALL\t%s_code<>(SB)' % goname)
print('\tMOVQ\tBX, SP')
print('\tRET')
print()
print('// The C code, at a 32-byte boundary as every function.')
print('TEXT %s_code<>(SB), NOSPLIT, $0-0' % goname)
starts = {}
for f in funcs:
    for off, txt in insns(f):
        starts[base[f] + off] = (txt, f if off == 0 and f != funcs[0] else None)
ends = sorted(list(starts) + [base[funcs[-1]] + len(sbytes(funcs[-1]))])
for k in range(len(ends) - 1):
    a, b = ends[k], ends[k + 1]
    txt, start = starts[a]
    if start:
        print('\t// %s' % start[6:])
    txt = re.sub(r' <[^>]*\+0x([0-9a-f]+)>', r' <+0x\1>', txt)
    print('\t%s // %04x: %s' % ('; '.join('BYTE $0x%02x' % x for x in data[a:b]), a, txt))
code_end = ends[-1]
pos = code_end
for p in pools:
    if pos < base[p]:
        print('\t%s // padding' % '; '.join('BYTE $0x%02x' % x for x in data[pos:base[p]]))
    print('\t// %s' % p)
    end = base[p] + len(sbytes(p))
    for a in range(base[p], end, 16):
        print('\t%s' % '; '.join('BYTE $0x%02x' % x for x in data[a:min(a + 16, end)]))
    pos = end
print('\tRET // not reached: the C code returns itself')
