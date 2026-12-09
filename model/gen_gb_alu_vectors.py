#!/usr/bin/env python3
"""Generate ALU test vectors: one line per test, all hex:

    op a b flags_in expected_result expected_flags

Coverage:
  * Binary ops (ADD ADC SUB SBC AND XOR OR CP): every (a, b) pair, for
    carry-in 0 and 1, other input flags random (seeded).
  * Unary ops: every a, every flags_in. b is random, since it must be ignored.
  * BIT/RES/SET: every a, every bit index (upper bits of b random: only
    b[2:0] may matter), every flags_in.
"""
import random
import sys

from gb_alu_model import OP, alu

SEED = 1
BINARY = ["ADD", "ADC", "SUB", "SBC", "AND", "XOR", "OR", "CP"]
UNARY = ["INC", "DEC", "DAA", "CPL", "SCF", "CCF",
         "RLC", "RRC", "RL", "RR", "SLA", "SRA", "SWAP", "SRL"]
BITOPS = ["BIT", "RES", "SET"]


def main(path):
    rnd = random.Random(SEED)
    n = 0
    with open(path, "w") as out:
        out.write(f"# gb_alu vectors, seed={SEED}: op a b flags_in result flags_out\n")

        def emit(op, a, b, f):
            nonlocal n
            res, fo = alu(op, a, b, f)
            out.write(f"{op:x} {a:x} {b:x} {f:x} {res:x} {fo:x}\n")
            n += 1

        for name in BINARY:
            for a in range(256):
                for b in range(256):
                    for cin in (0, 1):
                        emit(OP[name], a, b, (rnd.getrandbits(3) << 1) | cin)
        for name in UNARY:
            for a in range(256):
                for f in range(16):
                    emit(OP[name], a, rnd.getrandbits(8), f)
        for name in BITOPS:
            for a in range(256):
                for idx in range(8):
                    for f in range(16):
                        emit(OP[name], a, (rnd.getrandbits(5) << 3) | idx, f)
    print(f"wrote {n} vectors to {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: gen_gb_alu_vectors.py OUTPUT_FILE")
    main(sys.argv[1])
