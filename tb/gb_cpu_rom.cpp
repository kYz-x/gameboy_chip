// Runs test ROMs on gb_cpu and reads their result from the serial port.
// Written by Claude.
//
// Usage: gb_cpu_rom ROM.gb|DIRECTORY [TRACE_FILE]
//   A directory runs every .gb file in it, several at a time.
//   TRACE_FILE (one ROM only) gets one line before each instruction, in the format of
//   goldenboy_run --trace-instr, to compare with goldenboy's tools/trace_diff.py. pc is
//   the address after the opcode, as PC is after the fetch.
//
// A ROM passes when it prints "Passed" on the serial port. It fails when it prints "Failed",
// when an RTL $error fires, or when it prints neither in time.
//
// Around the CPU, this file models only what these ROMs need: ROM (with MBC1 banks), RAM, the
// serial data register and LY counting lines. The timer is the RTL one, gb_timer, connected in
// tb/gb_cpu_sst_top.sv. It starts at 0100 with the registers the DMG boot ROM leaves, but DIV
// starts at 0.
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "Vgb_cpu_sst_top.h"
#include "verilated.h"

namespace fs = std::filesystem;

// $error in the RTL: end this ROM, not the whole run
static thread_local bool rtl_error = false;
void vl_stop(const char*, int, const char*) VL_MT_UNSAFE { rtl_error = true; }

/* ---- One ROM ---- */
class Bench {
public:
    explicit Bench(std::vector<uint8_t> rom) : rom_(std::move(rom)), ram_(65536, 0) {
        if (rom_.size() < 0x8000) rom_.resize(0x8000, 0xff);
        top_ = std::make_unique<Vgb_cpu_sst_top>(&ctx_, "top");
    }
    ~Bench() { top_->final(); }

    bool run(std::string& report, std::FILE* trace) {
        static constexpr uint64_t max_cycles = 40'000'000;      // about 38 s of Game Boy time
        rtl_error = false;
        boot();
        uint64_t end = max_cycles;
        bool done = false;
        for (cycle_ = 0; cycle_ < end && !rtl_error; cycle_++) {
            m_cycle(trace);
            if (!done && serial_changed_) {
                serial_changed_ = false;
                if (has("Passed")) break;
                if (has("Failed")) { done = true; end = cycle_ + 200'000; }     // let it print why
            }
        }
        const bool ok = has("Passed") && !rtl_error;
        char line[160];
        std::snprintf(line, sizeof line, "%s after %llu M-cycles", ok ? "passed" : "FAILED",
                      static_cast<unsigned long long>(cycle_));
        report = line;
        if (!ok) {
            if (rtl_error) report += ", an RTL $error fired (message above)";
            else if (!done) report += ", it printed neither Passed nor Failed";
            std::snprintf(line, sizeof line, "\n    last opcode fetched: %02x at %04x", op_, op_addr_);
            report += line;
            report += "\n    serial output: ";
            for (const char c : serial_) report += c == '\n' ? ' ' : c;
        }
        return ok;
    }

private:
    bool has(const char* s) const { return serial_.find(s) != std::string::npos; }

    void clock() {
        top_->clk = 1;
        top_->eval();
        top_->clk = 0;
        top_->eval();
    }

    void boot() {
        Vgb_cpu_sst_top& t = *top_;
        t.clk = 0; t.rst_n = 1; t.load = 0; t.rdata = 0;
        t.eval();
        t.rst_n = 0;
        t.eval();
        clock();
        t.rst_n = 1;
        t.eval();
        t.a_i = 0x01; t.f_i = 0xb0; t.b_i = 0x00; t.c_i = 0x13;
        t.d_i = 0x00; t.e_i = 0xd8; t.h_i = 0x01; t.l_i = 0x4d;
        t.sp_i = 0xfffe; t.pc_i = 0x0100; t.ime_i = 0;
        t.load = 1;
        t.eval();
        t.load = 0;
        t.eval();
    }

    void m_cycle(std::FILE* trace) {
        Vgb_cpu_sst_top& t = *top_;
        while (!t.mcycle_en) clock();
        const uint16_t addr = t.addr;
        const bool rd = t.rd, wr = t.wr, fetch = t.fetch && t.rd;
        const uint8_t wdata = t.wdata;
        if (rd) t.rdata = read(addr);
        t.eval();
        const uint8_t data = t.rdata;
        clock();
        if (wr) write(addr, wdata);
        if (fetch) {
            const bool cb_byte = prefix_;           // 2nd byte of a CB instruction
            prefix_ = !cb_byte && data == 0xcb;
            if (!cb_byte) {
                op_ = data;
                op_addr_ = addr;
                if (trace)
                    std::fprintf(trace, "%llu pc=%04x op=%02x af=%02x%02x bc=%02x%02x de=%02x%02x "
                                 "hl=%02x%02x sp=%04x ime=%d\n",
                                 static_cast<unsigned long long>(cycle_ + 1), t.pc, data, t.a, t.f,
                                 t.b, t.c, t.d, t.e, t.h, t.l, t.sp, t.ime);
            }
        }
    }

    uint8_t read(uint16_t a) const {
        if (a < 0x4000) return rom_[a];
        if (a < 0x8000) return rom_[(bank_ * 0x4000u + (a & 0x3fff)) % rom_.size()];
        if (a >= 0xe000 && a < 0xfe00) a -= 0x2000;             // echo RAM
        if (a == 0xff00) return 0xcf;                           // no button pressed
        if (a == 0xff02) return ram_[a] | 0x7e;
        if (a == 0xff44) return cycle_ / 114 % 154;             // LY
        return ram_[a];
    }

    void write(uint16_t a, uint8_t v) {
        if (a >= 0x2000 && a < 0x4000) bank_ = (v & 0x1f) ? v & 0x1f : 1;
        if (a < 0x8000) return;
        if (a >= 0xe000 && a < 0xfe00) a -= 0x2000;
        if (a == 0xff02 && (v & 0x81) == 0x81) {                // transfer: done at once
            serial_ += static_cast<char>(ram_[0xff01]);
            serial_changed_ = true;
            v &= 0x7f;
        }
        ram_[a] = v;
    }

    VerilatedContext ctx_;
    std::unique_ptr<Vgb_cpu_sst_top> top_;
    std::vector<uint8_t> rom_, ram_;
    unsigned bank_ = 1;
    std::string serial_;
    bool serial_changed_ = false, prefix_ = false;
    uint64_t cycle_ = 0;
    uint8_t op_ = 0;
    uint16_t op_addr_ = 0;
};

int main(int argc, char** argv) {
    if (argc != 2 && argc != 3) {
        std::fprintf(stderr, "usage: gb_cpu_rom ROM.gb|DIRECTORY [TRACE_FILE]\n");
        return 2;
    }
    std::vector<fs::path> roms;
    if (fs::is_directory(argv[1])) {
        for (const auto& e : fs::directory_iterator(argv[1]))
            if (e.path().extension() == ".gb") roms.push_back(e.path());
        std::sort(roms.begin(), roms.end());
    } else {
        roms.push_back(argv[1]);
    }
    if (roms.empty()) return std::fprintf(stderr, "no .gb file in %s\n", argv[1]), 2;
    std::FILE* trace = nullptr;
    if (argc == 3) {
        if (roms.size() != 1) return std::fprintf(stderr, "a trace needs a single ROM\n"), 2;
        trace = std::fopen(argv[2], "w");
        if (!trace) return std::fprintf(stderr, "cannot write %s\n", argv[2]), 2;
    }

    std::vector<std::string> reports(roms.size());
    std::vector<char> ok(roms.size(), 0);
    std::atomic<size_t> next{0};
    const auto worker = [&] {
        for (size_t i; (i = next++) < roms.size();) {
            std::ifstream f(roms[i], std::ios::binary);
            if (!f) { reports[i] = "FAILED: cannot read the file"; continue; }
            std::vector<uint8_t> rom{std::istreambuf_iterator<char>(f), {}};
            ok[i] = Bench(std::move(rom)).run(reports[i], trace);
        }
    };
    const size_t n = std::min<size_t>({4, roms.size(), std::max(1u, std::thread::hardware_concurrency())});
    std::vector<std::thread> pool;
    for (size_t i = 0; i < n; i++) pool.emplace_back(worker);
    for (auto& t : pool) t.join();
    if (trace) std::fclose(trace);

    size_t passed = 0;
    for (size_t i = 0; i < roms.size(); i++) {
        std::printf("%-28s %s\n", roms[i].filename().c_str(), reports[i].c_str());
        passed += ok[i];
    }
    std::printf("gb_cpu_rom: %zu of %zu ROMs passed\n", passed, roms.size());
    return passed == roms.size() ? 0 : 1;
}
