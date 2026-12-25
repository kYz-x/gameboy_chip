# gameboy_chip

[![CI](https://github.com/kYz-x/gameboy_chip/actions/workflows/ci.yml/badge.svg)](https://github.com/kYz-x/gameboy_chip/actions/workflows/ci.yml)

The original Game Boy (DMG) in SystemVerilog, built for hobby purposes. The SM83 CPU, its interrupt controller and the timer work today (see gb_cpu.sv for current top level, gameboy_chip.sv is just a placeholder at the moment). Graphics, sound, joypad and cartridge support are not there yet.

## Results

| Test | What it checks | Result |
|---|---|---|
| [SingleStepTests](https://github.com/SingleStepTests/sm83) | 498 opcodes, about 1000 random cases each: registers, memory and every bus cycle | all pass |
| Blargg's `cpu_instrs` | 11 test ROMs, run on the CPU and the timer | 11 of 11 pass |
| ALU vectors | 1.2 million vectors from a Python reference model | all pass |
| Module testbenches | each module alone, plus interrupts and `HALT` on the whole CPU | all pass |

Verilator has no `X` value, so it can hide a bug that depends on one. SingleStepTests, the ROMs and the SystemVerilog testbenches therefore run twice, with every `'x` replaced by 0 and then by 1.

## Architecture

![Block diagram of the CPU](docs/gb_cpu_architecture.svg)

| Module | Role |
|---|---|
| [gb_decode](rtl/gb_cpu/gb_decode.sv) | turns an opcode into an instruction family and its operands |
| [gb_ctrl](rtl/gb_cpu/gb_ctrl.sv) | sequences each family, one M-cycle at a time, and starts interrupts |
| [gb_reg_file](rtl/gb_cpu/gb_reg_file.sv) | registers, operand selection and bus interface |
| [gb_alu](rtl/gb_cpu/gb_alu.sv) | 8-bit arithmetic, logic, rotates and bit operations |
| [gb_idu](rtl/gb_cpu/gb_idu.sv) | 16-bit increment and decrement, on the address bus |
| [gb_irq](rtl/gb_cpu/gb_irq.sv) | `IF` and `IE` registers, interrupt edge detection |
| [gb_mcycle](rtl/gb_cpu/gb_mcycle.sv) | M-cycle enable |

Everything runs on one clock. An M-cycle is 4 clocks, and an enable that is high for one clock in four updates the state. As on the real CPU, the last M-cycle of an instruction also fetches the next opcode.

## Design decisions

**The decoder says what, the sequencer says when.** The decoder is purely combinational and groups opcodes into families that share the same M-cycle sequence. `LD r,r`, `ADD A,r` and `RLCA` are one family, for example. A new opcode often needs only a decoder entry.

**One shared fetch block.** An instruction never fetches by itself: it raises a request in its last M-cycle. The block that answers it also checks for interrupts, so no instruction can skip that check.

**A separate 16-bit increment unit.** In one M-cycle, the ALU can compute a result while the IDU moves `PC` to the next opcode. It also gives `INC rr`, `DEC rr` and the stack pointer updates without using the ALU.

## Place and route

Out of curiosity, I ran gb_cpu (without the timer) through place and route with Claude's help, using LibreLane's default settings and no RTL tuning for speed or area. I selected gb_cpu, taken from RTL to GDS on the open SkyWater 130 nm process (sky130) with [LibreLane](https://github.com/librelane/librelane) 3.1.1. The configuration is in [pnr/](pnr/config.yaml).

<img src="pnr/gb_cpu_layout.png" alt="Layout of gb_cpu on sky130" width="500">

| | |
|---|---|
| Clock | 45 MHz, setup and hold met in all 9 timing corners (the DMG runs at 4.19 MHz) |
| Standard cells | 3,301, including 163 flip-flops |
| Die area | 0.047 mm² (210 × 221 µm) |
| DRC, LVS, antenna | clean |

The 45 MHz is conservative: every path is timed as if it had one clock, although most have a whole M-cycle. Some slew, capacitance and fanout limits are still exceeded, so this is not ready for tapeout.

## Running it

You need Verilator (developed with 5.054), a C++17 compiler, Python 3 and make.

```sh
make                          # lint every module
make test-all                 # run every module's testbench
make test DUT_NAME=gb_alu     # lint and test one module
```

`make run` and `make test` write a waveform for the SystemVerilog testbenches, in `build/<module>/tb/`.

The two CPU test suites need data that is not in this repo:

```sh
mkdir -p build/sm83 build/roms

# SingleStepTests
curl -fL https://codeload.github.com/SingleStepTests/sm83/tar.gz/f9c30210245dd691661db39f5ace022c465ecc2f \
    | tar -xz -C build/sm83 --strip-components=1
make sst SST_DIR=build/sm83/v1

# Blargg's cpu_instrs
curl -fL -o build/roms.zip https://github.com/c-sp/game-boy-test-roms/releases/download/v7.0/game-boy-test-roms-v7.0.zip
unzip -q build/roms.zip 'blargg/cpu_instrs/*' -d build/roms
make roms ROM_DIR=build/roms/blargg/cpu_instrs/individual
```

## Known limitations

- **`HALT` with an interrupt already pending:** the `HALT` bug of the real CPU is not modelled.
- **`STOP`:** not handled (until the joypad is implemented), treated as a NOP: the CPU goes on to the next instruction.
- **`Timer`:** some cycle-level behaviour is not exact yet, so Blargg's instr_timing and mem_timing do not pass.

## Who did what

I designed the architecture and wrote the RTL. I used Claude (AI) for verification, scripting, review and P&R.

## Next steps

- [ ] Graphics (PPU)
- [ ] Joypad, and waking from `STOP`
- [ ] Cartridge and memory map

## References

- [Pan Docs](https://gbdev.io/pandocs/)
- [Game Boy: Complete Technical Reference](https://gekkio.fi/files/gb-docs/gbctr.pdf), by Gekkio
- [SingleStepTests/sm83](https://github.com/SingleStepTests/sm83)
- [game-boy-test-roms](https://github.com/c-sp/game-boy-test-roms), which includes Blargg's ROMs
