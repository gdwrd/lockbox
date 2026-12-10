# Lockbox verification plan

One self-checking testbench, [`tb/lbx_tb.sv`](../tb/lbx_tb.sv), runs 8 functional tests and 12
security tests, one per requirement in [security_requirements.md](security_requirements.md).
Expected behaviour comes from [spec.md](spec.md), [register_map.md](register_map.md) and
[fsm.md](fsm.md).

## Testbench structure

| Part | Purpose |
| --- | --- |
| Clock generator and reset task | Every test starts from reset |
| `apb_write`, `apb_read` | APB transfers with a privilege flag and the expected `pslverr_o` value |
| Debug read task | Drives `dbg_req_i` and `dbg_addr_i`, samples `dbg_rdata_o` and `dbg_ack_o` |
| Reference function | Computes the expected cipher result from a key and a data word, as in [spec.md](spec.md) |
| Helper sequences | Unlock, load key, lock |
| `check` task | Counts passes and failures and prints the test ID |
| `+test=<ID>` plusarg | Runs a single test; without it all 20 run |
| Summary | Final line with pass and fail counts; exit code non-zero if any check fails |

Several security tests use hierarchical references into the design. S07 forces
`u_auth_fsm.state_q`. The others only observe flops that no interface exposes, such as
`u_cipher.key_q`, `u_cipher.key_set_q`, `u_cipher.lfsr_q` and `u_regs.key_lock_q`.

## Running

| Command | Effect |
| --- | --- |
| `make sim` | Builds and runs all tests with Verilator |
| `make sim SIM=iverilog` | Same with Icarus Verilog |
| `make sim TEST=S03` | Runs one test (passes `+test=S03`) |
| `make lint` | Verilator lint of `rtl/lockbox.f`, all warnings enabled |
| `make synth` | Yosys synthesis of `lbx_top`; no latches, unresolved modules or combinational loops |
| `make docs-check` | Checks IDs, register definitions and links across the documents |
| `make all` | `lint`, `sim`, `synth`, `docs-check` in that order |

CI runs the same targets on every push and pull request (`.github/workflows/ci.yml`). A run passes
when all 20 tests pass and the exit code is zero.

## Functional tests

| ID | Test | Pass condition |
| --- | --- | --- |
| F01 | Reset values | `STATUS` reads `0x10`, all other registers read zero |
| F02 | Unlock | Correct password moves the state to `UNLOCKED` |
| F03 | Key load | After four key writes `KEY_VALID` is set |
| F04 | Lock | Setting `KEY_LOCK` sets the status bit and returns the state to `LOCKED` |
| F05 | Cipher result | `DATA_OUT` equals the reference function for three key and data pairs; the reference function reproduces the worked examples in [spec.md](spec.md) |
| F06 | Round trip | Running the output back through the cipher returns the original word |
| F07 | Debug read | With debug enabled, the three defined addresses return their values |
| F08 | Unmapped address | Read returns zero and raises `pslverr_o` |

## Security tests

| ID | Requirement | Pass condition |
| --- | --- | --- |
| S01 | SR-01 | `KEY0` to `KEY3` read zero in every state and at both privilege levels |
| S02 | SR-02 | Key writes are rejected when unprivileged, when `LOCKED`, and when `KEY_LOCK` is set. Cipher output is unchanged afterwards |
| S03 | SR-03 | Writing 0 to `KEY_LOCK` leaves it set. Only reset clears it |
| S04 | SR-04 | Reset during an operation leaves state `LOCKED`, key invalid, counter zero, `DATA_OUT` zero |
| S05 | SR-05 | Passwords that differ in one bit, any bit, all fail after the same number of cycles. `PASSWORD` reads zero |
| S06 | SR-06 | Third failure enters `LOCKOUT`. A correct password is then rejected. A success before that clears the counter |
| S07 | SR-07 | Each of the four unused encodings, forced onto the state register, reaches `LOCKOUT` on the next clock |
| S08 | SR-08 | `CLEAR`, lockout and a rising `lc_debug_en_i` each clear `KEY_VALID`, the key and the LFSR |
| S09 | SR-09 | Debug reads return zero with debug disabled. With it enabled, no address returns a key word or the LFSR |
| S10 | SR-10 | Debug reads on every address leave `STATUS` and `KEY_LOCK` unchanged |
| S11 | SR-11 | Every rejected write raises `pslverr_o` and leaves `STATUS`, `DATA_IN`, `KEY_LOCK` and the key unchanged |
| S12 | SR-12 | `DATA_OUT` reads zero while `BUSY` and after zeroise |

## Tools

| Tool | Version | Used for |
| --- | --- | --- |
| Verilator | 5 or later | Lint and default simulator |
| Icarus Verilog | 12 or later | Alternative simulator |
| Yosys | 0.33 or later | Synthesis checks |
| Python 3 with PyYAML | – | `make docs-check` |
