// Runs the SingleStepTests SM83 suite on gb_cpu.
// Written by Claude.
// Usage: gb_cpu_sst DATA_DIR OPCODE_LIST_FILE [OPCODES...]
//        OPCODES (same syntax as the file, e.g. 06 80-87 cb00) replace the file's list.
//
// Each case gives a random initial state, the final state, and every bus cycle.
//
// Fetch overlap: the suite counts an instruction from its own opcode fetch and stops before
// the next one. The DUT comes out of reset with a NOP in IR, whose fetch is the suite's cycle
// 0. The DUT's last M-cycle is not in the suite: it must fetch from the expected final PC,
// and the registers are compared after it.
//
// Skipped (and counted): cases that access FF0F or FFFF, including the overlapped fetch. The
// suite sees plain RAM there, the DUT has the real IF and IE registers.
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <map>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "Vgb_cpu_sst_top.h"
#include "verilated.h"

// Replaces Verilator's handler, which aborts: an RTL $error only fails the current opcode.
static bool rtl_error = false;
void vl_stop(const char*, int, const char*) VL_MT_UNSAFE { rtl_error = true; }

namespace {

/* ---- Just enough JSON for the suite: objects, arrays, strings, integers, null ---- */
struct Json {
    long num = 0;
    std::string str;
    std::vector<Json> arr;
    std::map<std::string, Json> obj;
    long operator[](const char* key) const { return obj.at(key).num; }
};

class Parser {
public:
    explicit Parser(const std::string& s) : s_(s) {}
    Json value() {
        Json v;
        const char c = peek();
        if (c == '{') {
            list('}', [&] {
                const std::string key = text();
                expect(':');
                v.obj[key] = value();
            });
        } else if (c == '[') {
            list(']', [&] { v.arr.push_back(value()); });
        } else if (c == '"') {
            v.str = text();
        } else if (s_.compare(i_, 4, "null") == 0) {
            i_ += 4;
        } else {
            char* end = nullptr;
            v.num = std::strtol(s_.c_str() + i_, &end, 10);
            const size_t stop = static_cast<size_t>(end - s_.c_str());
            if (stop == i_) throw std::runtime_error("bad JSON value");
            i_ = stop;
        }
        return v;
    }

private:
    char peek() {
        while (i_ < s_.size() && std::isspace(static_cast<unsigned char>(s_[i_]))) i_++;
        if (i_ >= s_.size()) throw std::runtime_error("unexpected end of JSON");
        return s_[i_];
    }
    void expect(char c) {
        if (peek() != c) throw std::runtime_error(std::string("JSON: expected ") + c);
        i_++;
    }
    std::string text() {
        expect('"');
        const size_t end = s_.find('"', i_);
        if (end == std::string::npos) throw std::runtime_error("unterminated JSON string");
        const std::string out = s_.substr(i_, end - i_);
        i_ = end + 1;
        return out;
    }
    template <class F>
    void list(char close, F item) {
        i_++;
        if (peek() == close) { i_++; return; }
        for (;;) {
            item();
            if (peek() == close) { i_++; return; }
            expect(',');
        }
    }
    const std::string& s_;
    size_t i_ = 0;
};

template <class... Args>
std::string fmt(const char* f, Args... args) {
    char buf[200];
    std::snprintf(buf, sizeof buf, f, args...);
    return buf;
}

/* ---- DUT ---- */
class Bench {
public:
    explicit Bench(VerilatedContext* ctx) : top_(ctx, "top"), mem_(65536, 0) {
        top_.clk = 0;
        top_.rst_n = 1;
        top_.rdata = 0;
        top_.load = 0;
        top_.eval();
    }
    ~Bench() { top_.final(); }

    // Returns an empty string if the case passes, otherwise the first difference.
    std::string run(const Json& test) {
        const Json& init = test.obj.at("initial");
        const Json& want = test.obj.at("final");
        const std::vector<Json>& cycles = test.obj.at("cycles").arr;

        load(init);
        std::string error = compare(want, cycles);
        for (const Json& cell : init.obj.at("ram").arr) mem_[cell.arr[0].num] = 0;
        for (const Json& cell : want.obj.at("ram").arr) mem_[cell.arr[0].num] = 0;
        for (const uint16_t addr : written_) mem_[addr] = 0;
        written_.clear();
        if (rtl_error) return "an RTL $error fired (message above)";
        return error;
    }

private:
    void clock() {
        top_.clk = 1;
        top_.eval();
        top_.clk = 0;
        top_.eval();
    }

    void load(const Json& init) {
        for (const Json& cell : init.obj.at("ram").arr)
            mem_[cell.arr[0].num] = static_cast<uint8_t>(cell.arr[1].num);
        top_.rst_n = 0;
        top_.eval();
        clock();
        top_.rst_n = 1;
        top_.eval();
        top_.a_i = init["a"];
        top_.f_i = init["f"];
        top_.b_i = init["b"];
        top_.c_i = init["c"];
        top_.d_i = init["d"];
        top_.e_i = init["e"];
        top_.h_i = init["h"];
        top_.l_i = init["l"];
        top_.sp_i = init["sp"];
        top_.pc_i = init["pc"];
        top_.ime_i = init["ime"];
        top_.load = 1;
        top_.eval();
        top_.load = 0;
        top_.eval();
    }

    std::string compare(const Json& want, const std::vector<Json>& cycles) {
        const size_t n = cycles.size();
        const bool cb = cycles[0].arr[1].num == 0xcb;   // the 2nd M-cycle fetches the 2nd opcode byte
        for (size_t i = 0; i <= n; i++) {
            // Go to the clock that ends this M-cycle
            for (int k = 0; !top_.mcycle_en; k++) {
                if (k == 8) return "mcycle_en never goes high";
                clock();
            }
            const unsigned addr = top_.addr;

            if (i == n) {               // overlapped fetch of the next opcode
                if (!top_.fetch) return fmt("no opcode fetch after %zu M-cycles", n);
                if (!top_.rd) return "the next opcode fetch does not read the bus";
                if (addr != want["pc"])
                    return fmt("next opcode fetched from %04x, expected %04lx", addr, want["pc"]);
                top_.rdata = 0;         // NOP: the next instruction does not matter
            } else {
                if (cb && i == 1 && !top_.fetch) return "the opcode after the CB prefix is not fetched into IR";
                if (i > (cb ? 1 : 0) && top_.fetch)
                    return fmt("instruction ends after %zu M-cycles, expected %zu", i, n);
                const std::string& pins = cycles[i].arr[2].str;
                const bool rd = pins[0] == 'r', wr = pins[1] == 'w';
                const char* name[] = {"idle", "read", "write"};
                const int got_op = top_.rd ? 1 : top_.wr ? 2 : 0, exp_op = rd ? 1 : wr ? 2 : 0;
                if (got_op != exp_op)
                    return fmt("M-cycle %zu: bus %s, expected %s", i + 1, name[got_op], name[exp_op]);
                if ((rd || wr) && addr != cycles[i].arr[0].num)
                    return fmt("M-cycle %zu: %s at %04x, expected %04lx", i + 1, name[got_op], addr,
                               cycles[i].arr[0].num);
                if (wr && top_.wdata != cycles[i].arr[1].num)
                    return fmt("M-cycle %zu: writes %02x, expected %02lx", i + 1,
                               unsigned(top_.wdata), cycles[i].arr[1].num);
                if (wr) {
                    mem_[addr] = top_.wdata;
                    written_.push_back(addr);
                }
                top_.rdata = mem_[addr];
            }
            top_.eval();
            clock();
            if (rtl_error) return {};
        }

        // EI: the suite reports the delayed enable as "ei". The DUT sets ime at the end of EI's
        // last M-cycle, after the interrupt check of that same M-cycle.
        const long ime = want["ime"] || (want.obj.count("ei") && want["ei"]);
        const struct { const char* name; long got, exp; } regs[] = {
            {"A", top_.a, want["a"]},    {"F", top_.f, want["f"]},    {"B", top_.b, want["b"]},
            {"C", top_.c, want["c"]},    {"D", top_.d, want["d"]},    {"E", top_.e, want["e"]},
            {"H", top_.h, want["h"]},    {"L", top_.l, want["l"]},    {"SP", top_.sp, want["sp"]},
            {"PC (after the next fetch)", top_.pc, (want["pc"] + 1) & 0xffff},
            {"IME", top_.ime, ime}};
        for (const auto& r : regs)
            if (r.got != r.exp) return fmt("%s = %02lx, expected %02lx", r.name, r.got, r.exp);
        for (const Json& cell : want.obj.at("ram").arr)
            if (mem_[cell.arr[0].num] != cell.arr[1].num)
                return fmt("mem[%04lx] = %02x, expected %02lx", cell.arr[0].num,
                           unsigned(mem_[cell.arr[0].num]), cell.arr[1].num);
        return {};
    }

    Vgb_cpu_sst_top top_;
    std::vector<uint8_t> mem_;
    std::vector<uint16_t> written_;
};

/* ---- Opcode list ---- */
unsigned parse_opcode(const std::string& s) {
    char* end = nullptr;
    const unsigned long v = std::strtoul(s.c_str(), &end, 16);
    if (s.empty() || *end || (v > 0xff && (v >> 8) != 0xcb)) throw std::runtime_error("bad opcode '" + s + "'");
    if (v == 0x76 || v == 0x10) throw std::runtime_error("HALT and STOP are not supported by this testbench");
    if (v == 0xcb) throw std::runtime_error("write CB opcodes as cb00 to cbff");
    return static_cast<unsigned>(v);
}

void add_opcodes(std::vector<unsigned>& ops, const std::string& token) {
    const size_t dash = token.find('-');
    const unsigned lo = parse_opcode(token.substr(0, dash));
    const unsigned hi = dash == std::string::npos ? lo : parse_opcode(token.substr(dash + 1));
    if (hi < lo) throw std::runtime_error("bad range '" + token + "'");
    for (unsigned v = lo; v <= hi; v++) {
        parse_opcode(fmt("%x", v));     // a range must not contain an excluded opcode
        ops.push_back(v);
    }
}

bool touches_irq_regs(const Json& test) {
    const long next_pc = test.obj.at("final")["pc"];
    if (next_pc == 0xffff || next_pc == 0xff0f) return true;
    for (const Json& c : test.obj.at("cycles").arr)
        if (c.arr[2].str[0] == 'r' || c.arr[2].str[1] == 'w')
            if (c.arr[0].num == 0xffff || c.arr[0].num == 0xff0f) return true;
    return false;
}

int run_all(int argc, char** argv) {
    const std::string dir = argv[1];
    std::vector<unsigned> ops;
    for (int i = 3; i < argc; i++) add_opcodes(ops, argv[i]);
    if (ops.empty()) {
        std::ifstream list(argv[2]);
        if (!list) throw std::runtime_error(std::string("cannot open ") + argv[2]);
        for (std::string line; std::getline(list, line);) {
            std::istringstream words(line.substr(0, line.find('#')));
            for (std::string w; words >> w;) add_opcodes(ops, w);
        }
    }
    if (ops.empty()) throw std::runtime_error("no opcode to test");

    auto ctx = std::make_unique<VerilatedContext>();
    Bench bench(ctx.get());
    long ran = 0, skipped = 0, failed = 0, bad_ops = 0;
    for (const unsigned op : ops) {
        const std::string file = dir + (op > 0xff ? fmt("/cb %02x.json", op & 0xff) : fmt("/%02x.json", op));
        std::ifstream in(file, std::ios::binary);
        if (!in) throw std::runtime_error("cannot open " + file);
        const std::string text{std::istreambuf_iterator<char>(in), {}};
        const Json tests = Parser(text).value();

        long op_ran = 0, op_failed = 0;
        std::string first;
        for (const Json& test : tests.arr) {
            if (touches_irq_regs(test)) { skipped++; continue; }
            op_ran++;
            const std::string error = bench.run(test);
            if (!error.empty() && op_failed++ == 0) first = test.obj.at("name").str + ": " + error;
            if (rtl_error) break;       // the same message would repeat for every case
        }
        if (op_ran == 0) { op_failed++; first = "no case was run"; }
        if (op_failed) {
            bad_ops++;
            std::printf("FAIL opcode %02x: %ld of %ld cases%s, first is %s\n", op, op_failed, op_ran,
                        rtl_error ? " (stopped early)" : "", first.c_str());
        }
        rtl_error = false;
        ran += op_ran;
        failed += op_failed;
    }
    std::printf("gb_cpu_sst: %zu opcodes, %ld cases run, %ld skipped (IF/IE access): ", ops.size(), ran, skipped);
    if (failed) std::printf("%ld FAILED in %ld opcodes\n", failed, bad_ops);
    else std::printf("all passed\n");
    return failed ? 1 : 0;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 3) {
        std::fprintf(stderr, "usage: %s DATA_DIR OPCODE_LIST_FILE [OPCODES...]\n", argv[0]);
        return 2;
    }
    try {
        return run_all(argc, argv);
    } catch (const std::exception& e) {
        std::fprintf(stderr, "gb_cpu_sst: %s\n", e.what());
        return 2;
    }
}
