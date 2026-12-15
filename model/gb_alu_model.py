"""Reference (golden) model of the SM83 8-bit ALU.

Flags are packed as {Z, N, H, C} = bits 3..0, same as the RTL.
Op codes are read from rtl/gb_cpu/gb_cpu_pkg.sv, so the numbering always
matches the RTL package.
"""
import os
import re

_PKG = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                    "..", "rtl", "gb_cpu", "gb_cpu_pkg.sv")


def _load_ops(path=_PKG):
    with open(path) as fh:
        text = fh.read()
    ops = {m.group(1): int(m.group(2))
           for m in re.finditer(r"\bALU_(\w+)\s*=\s*(?:\d*)'d(\d+)", text)}
    if not ops:
        raise RuntimeError(f"no ALU_* op codes found in {path}")
    return ops


OP = _load_ops()
OPS = {code: name for name, code in OP.items()}


def pack(z, n, h, c):
    return (int(z) << 3) | (int(n) << 2) | (int(h) << 1) | int(c)


def alu(op, a, b, f):
    """Return (result, flags_out) for op on 8-bit a, b and flags_in f."""
    name = OPS.get(op)
    z0, n0, h0, c0 = (f >> 3) & 1, (f >> 2) & 1, (f >> 1) & 1, f & 1

    if name in ("ADD", "ADC"):
        cin = c0 if name == "ADC" else 0
        s = a + b + cin
        res = s & 0xFF
        return res, pack(res == 0, 0, (a & 0xF) + (b & 0xF) + cin > 0xF, s > 0xFF)

    if name in ("SUB", "SBC", "CP"):  # CP result is the SUB result
        cin = c0 if name == "SBC" else 0
        d = a - b - cin
        res = d & 0xFF
        return res, pack(res == 0, 1, (a & 0xF) - (b & 0xF) - cin < 0, d < 0)

    if name == "AND":
        res = a & b
        return res, pack(res == 0, 0, 1, 0)
    if name == "XOR":
        res = a ^ b
        return res, pack(res == 0, 0, 0, 0)
    if name == "OR":
        res = a | b
        return res, pack(res == 0, 0, 0, 0)

    if name == "INC":
        res = (a + 1) & 0xFF
        return res, pack(res == 0, 0, (a & 0xF) == 0xF, c0)
    if name == "DEC":
        res = (a - 1) & 0xFF
        return res, pack(res == 0, 1, (a & 0xF) == 0x0, c0)

    if name == "DAA":
        res, c = a, c0
        if not n0:
            adj = 0
            if h0 or (a & 0xF) > 9:
                adj |= 0x06
            if c0 or a > 0x99:
                adj |= 0x60
                c = 1
            res = (a + adj) & 0xFF
        else:
            adj = (0x06 if h0 else 0) | (0x60 if c0 else 0)
            res = (a - adj) & 0xFF
        return res, pack(res == 0, n0, 0, c)

    if name == "CPL":
        return (~a) & 0xFF, pack(z0, 1, 1, c0)
    if name == "SCF":
        return a, pack(z0, 0, 0, 1)
    if name == "CCF":
        return a, pack(z0, 0, 0, c0 ^ 1)

    if name == "RLC":
        res, c = ((a << 1) | (a >> 7)) & 0xFF, a >> 7
    elif name == "RRC":
        res, c = ((a >> 1) | ((a & 1) << 7)) & 0xFF, a & 1
    elif name == "RL":
        res, c = ((a << 1) | c0) & 0xFF, a >> 7
    elif name == "RR":
        res, c = (a >> 1) | (c0 << 7), a & 1
    elif name == "SLA":
        res, c = (a << 1) & 0xFF, a >> 7
    elif name == "SRA":
        res, c = (a >> 1) | (a & 0x80), a & 1
    elif name == "SWAP":
        res, c = ((a << 4) | (a >> 4)) & 0xFF, 0
    elif name == "SRL":
        res, c = a >> 1, a & 1
    elif name == "BIT":
        return a, pack(((a >> (b & 7)) & 1) == 0, 0, 1, c0)
    elif name == "RES":
        return a & ~(1 << (b & 7)) & 0xFF, f
    elif name == "SET":
        return a | (1 << (b & 7)), f
    else:
        raise ValueError(f"unknown op {op}")
    return res, pack(res == 0, 0, 0, c)


def _selftest():
    # Hand-checked cases from the SM83 behavior.
    assert alu(OP["ADD"], 0x0F, 0x01, 0) == (0x10, pack(0, 0, 1, 0))
    assert alu(OP["ADD"], 0xFF, 0x01, 0) == (0x00, pack(1, 0, 1, 1))
    assert alu(OP["SUB"], 0x10, 0x01, 0) == (0x0F, pack(0, 1, 1, 0))
    assert alu(OP["SUB"], 0x00, 0x01, 0) == (0xFF, pack(0, 1, 1, 1))
    assert alu(OP["ADC"], 0xFF, 0x00, 1) == (0x00, pack(1, 0, 1, 1))
    assert alu(OP["INC"], 0xFF, 0, pack(0, 0, 0, 1)) == (0x00, pack(1, 0, 1, 1))
    assert alu(OP["DAA"], 0x3C, 0, 0) == (0x42, pack(0, 0, 0, 0))   # 15 + 27 in BCD
    assert alu(OP["DAA"], 0x9A, 0, 0) == (0x00, pack(1, 0, 0, 1))   # 99 + 01 in BCD
    assert alu(OP["BIT"], 0x80, 7, 0) == (0x80, pack(0, 0, 1, 0))
    assert alu(OP["SWAP"], 0xF0, 0, 0) == (0x0F, pack(0, 0, 0, 0))


if __name__ == "__main__":
    _selftest()
    print("gb_alu_model self-test OK")
