// Vector-driven testbench for gb_alu (vectors from model/gen_gb_alu_vectors.py).
// Usage: gb_alu_vec_tb <vector_file>
// Each non-comment line: op a b flags_in expected_result expected_flags (hex).
#include <cstdint>
#include <cstdio>

#include "Vgb_alu.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 2) {
        std::fprintf(stderr, "usage: %s <vector_file>\n", argv[0]);
        return 2;
    }
    FILE* f = std::fopen(argv[1], "r");
    if (!f) {
        std::fprintf(stderr, "cannot open %s\n", argv[1]);
        return 2;
    }

    Vgb_alu* dut = new Vgb_alu;
    char line[256];
    long total = 0, errors = 0, errs_per_op[32] = {0};
    long line_no = 0;
    const long max_print = 20;

    while (std::fgets(line, sizeof line, f)) {
        line_no++;
        if (line[0] == '#' || line[0] == '\n') continue;

        unsigned op, a, b, fin, exp_res, exp_fl;
        if (std::sscanf(line, "%x %x %x %x %x %x", &op, &a, &b, &fin, &exp_res,
                        &exp_fl) != 6) {
            std::fprintf(stderr, "bad vector at line %ld\n", line_no);
            return 2;
        }

        dut->op = op;
        dut->a = a;
        dut->b = b;
        dut->flags_in = fin;
        dut->eval();  // combinational DUT: one eval is enough
        total++;

        if (dut->result != exp_res || dut->flags_out != exp_fl) {
            if (errors < max_print) {
                std::printf(
                    "MISMATCH line %ld: op=%u a=%02x b=%02x fin=%x | "
                    "got res=%02x fl=%x | expected res=%02x fl=%x\n",
                    line_no, op, a, b, fin, (unsigned)dut->result,
                    (unsigned)dut->flags_out, exp_res, exp_fl);
            }
            errors++;
            errs_per_op[op & 31]++;
        }
    }
    std::fclose(f);
    delete dut;

    if (errors == 0) {
        std::printf("PASS: %ld vectors\n", total);
        return 0;
    }
    std::printf("FAIL: %ld of %ld vectors mismatched. Failures per op code:\n",
                errors, total);
    for (int i = 0; i < 32; i++)
        if (errs_per_op[i]) std::printf("  op %2d: %ld\n", i, errs_per_op[i]);
    return 1;
}
