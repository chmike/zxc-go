# Builds Go assembly from a function of the C reference compiled by clang
# (an ELF object for aarch64 with one section per function and per constant
# pool). The machine code is copied word for word into one TEXT symbol:
# the entry function first, then the functions of the object it calls,
# then the constants it loads. The words keep their order, so the branches
# inside a function keep their targets; the generator only fills in what
# the relocations leave to the linker:
#   - a call (R_AARCH64_CALL26) to a function of the object becomes a BL to
#     its copy;
#   - an address (adrp + lo12, R_AARCH64_ADR_PREL_PG_HI21 then *_LO12*)
#     becomes an ADR to the copy of the constant, and its lo12 instruction
#     the same instruction with an offset of 0.
# Anything else, a call out of the object included, stops it. The code
# must leave x18 and x28 alone (-ffixed-x18 -ffixed-x28): the platform
# register and Go's g.
#
# Usage: gen_c_arm64.py object symbol goname argname argtype header > out.s
import os, subprocess, sys, re

OBJDUMP = os.environ.get('LLVM_OBJDUMP', 'llvm-objdump-18')

obj, sym, goname, arg, argtype, header = sys.argv[1:7]


def run(*args):
    return subprocess.run([OBJDUMP] + list(args) + [obj],
                          capture_output=True, text=True, check=True).stdout


def die(msg):
    sys.exit('gen_c_arm64.py: ' + msg)


def code(sec):
    # [(offset, word, text)] of a text section.
    out = []
    for line in run('-d', '--section=' + sec).splitlines():
        m = re.match(r'\s*([0-9a-f]+):\s+([0-9a-f]{8})\s+(.*)$', line)
        if m:
            out.append((int(m.group(1), 16), int(m.group(2), 16),
                        re.sub(r'\s+', ' ', m.group(3)).strip()))
    return out


def data(sec):
    # The bytes of a data section.
    b = bytearray()
    for line in run('-s', '-j', sec).splitlines():
        m = re.match(r'\s([0-9a-f]{4,}) ((?:[0-9a-f]{2,8} ?){1,4})', line)
        if m:
            b += bytes.fromhex(m.group(2).replace(' ', ''))
    return bytes(b)


relocs = {}
cur = None
for line in run('-r').splitlines():
    m = re.match(r'RELOCATION RECORDS FOR \[\.rela(\S+)\]:', line) or \
        re.match(r'RELOCATION RECORDS FOR \[(\S+)\]:', line)
    if m:
        cur = relocs.setdefault(m.group(1), [])
        continue
    m = re.match(r'([0-9a-f]{16}) (R_AARCH64_\S+)\s+(\S+?)(?:\+0x([0-9a-f]+))?$', line.strip())
    if m and cur is not None:
        cur.append((int(m.group(1), 16), m.group(2), m.group(3), int(m.group(4) or '0', 16)))

# Functions reachable by calls, in order of discovery; then the constants.
funcs = ['.text.' + sym]
pools = []
i = 0
while i < len(funcs):
    for off, typ, target, add in relocs.get(funcs[i], []):
        if typ == 'R_AARCH64_CALL26':
            t = target if target.startswith('.text.') else '.text.' + target
            if t not in relocs and not code(t):
                die('call out of the object: ' + target)
            if add != 0:
                die('call with an addend: ' + target)
            if t not in funcs:
                funcs.append(t)
        elif typ == 'R_AARCH64_ADR_PREL_PG_HI21' or 'LO12' in typ:
            if not target.startswith('.rodata'):
                die('address of something else than a constant: ' + target)
            if target not in pools:
                pools.append(target)
        else:
            die('relocation ' + typ + ' in ' + funcs[i])
    i += 1

# Layout, in bytes from the first word.
base, words, at = {}, [], 0
for f in funcs:
    base[f] = at
    body = code(f)
    if not body:
        die('no code in ' + f)
    for off, w, txt in body:
        words.append([at + off, w, txt, f if off == 0 and f != funcs[0] else None])
    at += body[-1][0] + 4
pool_at = {}
for p in pools:
    while at % 16:
        words.append([at, 0, 'padding', None])
        at += 4
    pool_at[p] = at
    b = data(p)
    b += bytes(-len(b) % 4)
    for k in range(0, len(b), 4):
        words.append([at + k, int.from_bytes(b[k:k + 4], 'little'), p + '+0x%x' % k,
                      p if k == 0 else None])
    at += len(b)
index = {w[0]: w for w in words}

for f in funcs:
    for off, typ, target, add in relocs.get(f, []):
        w = index[base[f] + off]
        pc = w[0]
        if typ == 'R_AARCH64_CALL26':
            t = target if target.startswith('.text.') else '.text.' + target
            d = (base[t] - pc) >> 2
            w[1] = 0x94000000 | (d & 0x3FFFFFF)
            w[2] += ' -> bl ' + t[6:]
        elif typ == 'R_AARCH64_ADR_PREL_PG_HI21':
            if w[1] & 0x9F000000 != 0x90000000:
                die('not an adrp at %x' % pc)
            d = pool_at[target] + add - pc
            if not -(1 << 20) <= d < 1 << 20:
                die('constant out of ADR reach')
            rd = w[1] & 31
            w[1] = 0x10000000 | (d & 3) << 29 | ((d >> 2) & 0x7FFFF) << 5 | rd
            w[2] += ' -> adr x%d, %s+0x%x' % (rd, target, add)
        else:  # the lo12 part: the ADR gives the full address, offset 0
            if (w[1] >> 10) & 0xFFF:
                die('lo12 instruction with an offset at %x' % pc)
            w[2] += ' -> offset 0'

for f, body in ((f, code(f)) for f in funcs):
    for off, w, txt in body:
        if re.match(r'(blr|br|svc)\b', txt):
            die('unsupported instruction: ' + txt)
        if re.search(r'\b[xw](18|28)\b', txt):
            die('reserved register: ' + txt)
        if re.match(r'bl\b', txt) and not any(r[0] == off and r[1] == 'R_AARCH64_CALL26'
                                               for r in relocs.get(f, [])):
            die('call without relocation: ' + txt)

# Every instruction must be one of ARMv8.0 with NEON, which Go requires
# and every arm64 CPU runs: LLVM's disassembler for a generic CPU refuses
# the others (-mcpu=apple-m2 may only choose among them, not add any).
code_words = ''.join('0x%02x 0x%02x 0x%02x 0x%02x\n' % tuple(w[1].to_bytes(4, 'little'))
                     for w in words if w[2] not in ('padding',) and not w[2].startswith('.rodata'))
dis = subprocess.run([os.environ.get('LLVM_MC', 'llvm-mc-18'), '-disassemble',
                      '-triple=aarch64', '-mcpu=generic'], input=code_words,
                     capture_output=True, text=True)
if 'invalid instruction encoding' in dis.stderr or dis.returncode != 0:
    die('instructions beyond ARMv8.0: ' + dis.stderr[:400])

if header:
    print(header.rstrip('\n') + '\n')
print('#include "textflag.h"\n')
# The stack the code needs: the frames of its functions, deepest call chain
# first. A frame is taken as every decrement of the stack pointer anywhere
# in the function, which can only overestimate it.
def frame(f):
    n = 0
    for off, w, txt in code(f):
        m = re.match(r'sub sp, sp, #0x([0-9a-f]+)(, lsl #12)?', txt)
        if m:
            n += int(m.group(1), 16) << (12 if m.group(2) else 0)
        m = re.search(r'\[sp, #-0x([0-9a-f]+)\]!', txt)
        if m:
            n += int(m.group(1), 16)
    return n


def callees(f):
    return [t if t.startswith('.text.') else '.text.' + t
            for off, typ, t, add in relocs.get(f, []) if typ == 'R_AARCH64_CALL26']


def depth(f, seen=()):
    if f in seen:
        die('recursion through ' + f)
    return frame(f) + max([depth(c, seen + (f,)) for c in callees(f)] or [0])


need = depth(funcs[0])
print('// func %s(%s *%s)' % (goname, arg, argtype))
if need <= 512:
    # Within the guard below a goroutine's stack that nosplit functions may
    # use: the code runs on the caller's stack and returns itself.
    print('TEXT ·%s(SB), NOSPLIT, $0-8' % goname)
    print('\tMOVD\t%s+0(FP), R0' % arg)
    body = None
else:
    # More: a frame of that size, which the prologue grows the stack for,
    # and the code runs in it, called by BL. R19, which the code saves,
    # keeps the frame's stack pointer.
    size = (need + 8 + 256 + 15) // 16 * 16
    print('// The C code needs %d bytes of stack: it runs in the frame.' % need)
    print('TEXT ·%s(SB), $%d-8' % (goname, size))
    print('\tMOVD\t%s+0(FP), R0' % arg)
    print('\tMOVD\tRSP, R19')
    print('\tADD\t$%d, R19, R1' % size)
    print('\tMOVD\tR1, RSP')
    print('\tBL\tccode')
    print('\tMOVD\tR19, RSP')
    print('\tRET')
    print('ccode:')
for pc, w, txt, start in words:
    if start:
        print('\t// %s' % start.split('.', 2)[2] if start.startswith('.text.') else '\t// ' + start)
    txt = re.sub(r' <[^>]*\+0x([0-9a-f]+)>', r' <+0x\1>', txt)
    print('\tWORD\t$0x%08x // %04x: %s' % (w, pc, txt))
print('\tRET // not reached: the C code returns itself')
