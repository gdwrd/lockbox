# Lockbox

![Lockbox seen through the chip: four modules inside one block of an example SoC](docs/lockbox_hero.svg)

Lockbox is a small APB peripheral that stores a 128-bit key which software can use but never read.
Privileged firmware unlocks it with a password checked against an OTP value, loads the key into
write-only registers and locks it with a sticky bit; any software can then run a fixed-latency
stream cipher with that key. Failed-attempt lockout, zeroisation and a lifecycle-gated read-only
debug port complete the block. It is written in synthesisable SystemVerilog with one clock and one
asynchronous active-low reset.

![Lockbox inside an example SoC, with a view into its four modules](docs/lockbox_overview.svg)

## Features

- APB slave, 8-bit address, no wait states, `pslverr_o` on every rejected or unmapped access.
- Privilege check on `pprot_i[0]` for password, key and `CLEAR` writes.
- Password unlock with a one-cycle full-width compare; lockout after three failures.
- Write-only key registers, frozen by `KEY_LOCK` until reset.
- Fixed 32-cycle LFSR stream cipher; `DATA_OUT` carries only finished results.
- Zeroise on `CLEAR`, on lockout and when debug is enabled.
- Read-only debug port returning non-secret status while `lc_debug_en_i` is high.

## Directory map

```
lockbox/
├── README.md
├── LICENSE
├── Makefile                 # lint, sim, synth, docs-check, all, clean
├── rtl/                     # lbx_pkg, lbx_top, lbx_regs, lbx_auth_fsm, lbx_cipher, lbx_debug
│   └── lockbox.f            # file list in compile order
├── tb/lbx_tb.sv             # self-checking testbench, 20 tests
├── docs/                    # specification, register map, requirements, threat model
├── scripts/check_docs.py    # documentation consistency checks
└── .github/workflows/ci.yml # CI running the make targets
```

## Quick start

Tools: Verilator 5 or later, Icarus Verilog, Yosys, Python 3 with PyYAML.

```sh
make lint                 # Verilator lint, all warnings
make sim                  # run all tests with Verilator
make sim SIM=iverilog     # run all tests with Icarus Verilog
make sim TEST=S03         # run one test
make synth                # Yosys synthesis and design checks
make docs-check           # documentation consistency checks
make all                  # lint, sim, synth, docs-check
make clean                # remove build output
```

## Documents

| Document | Content |
| --- | --- |
| [docs/spec.md](docs/spec.md) | Features, operating flow, cipher, zeroise, reset, limitations |
| [docs/architecture.md](docs/architecture.md) | Hierarchy, block diagram, module roles, asset storage |
| [docs/interfaces.md](docs/interfaces.md) | Ports, APB and debug timing, internal signals |
| [docs/register_map.md](docs/register_map.md) | Registers, fields, access conditions, reset values |
| [docs/registers.yaml](docs/registers.yaml) | Machine-readable register map |
| [docs/fsm.md](docs/fsm.md) | Unlock FSM states, encodings and transitions |
| [docs/security_requirements.md](docs/security_requirements.md) | Assets A1 to A5, requirements SR-01 to SR-12 |
| [docs/threat_model.md](docs/threat_model.md) | Trust boundaries, adversaries, threats T-01 to T-13 |
| [docs/integration_guide.md](docs/integration_guide.md) | SoC obligations and example boot sequence |
| [docs/verification_plan.md](docs/verification_plan.md) | Testbench, tests F01 to F08 and S01 to S12 |

## Licence

Lockbox is released under the MIT licence. See [LICENSE](LICENSE).
