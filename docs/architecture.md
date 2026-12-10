# Lockbox architecture

Lockbox is one wiring-only top level around four leaf modules and one package. Port and signal
timing are in [interfaces.md](interfaces.md), behaviour in [spec.md](spec.md), and the assets and
requirements cited here in [security_requirements.md](security_requirements.md).

## Hierarchy

| File | Module | Instance |
| --- | --- | --- |
| [`rtl/lbx_pkg.sv`](../rtl/lbx_pkg.sv) | `lbx_pkg` (package) | – |
| [`rtl/lbx_top.sv`](../rtl/lbx_top.sv) | `lbx_top` | top level |
| [`rtl/lbx_regs.sv`](../rtl/lbx_regs.sv) | `lbx_regs` | `u_regs` |
| [`rtl/lbx_auth_fsm.sv`](../rtl/lbx_auth_fsm.sv) | `lbx_auth_fsm` | `u_auth_fsm` |
| [`rtl/lbx_cipher.sv`](../rtl/lbx_cipher.sv) | `lbx_cipher` | `u_cipher` |
| [`rtl/lbx_debug.sv`](../rtl/lbx_debug.sv) | `lbx_debug` | `u_debug` |

[`rtl/lockbox.f`](../rtl/lockbox.f) lists the files in compile order, package first and `lbx_top`
last.

## Block diagram

```mermaid
flowchart LR
  apb["APB master"]
  otp["OTP"]
  lc["Lifecycle controller"]
  dbg["SoC debug module"]
  subgraph top["lbx_top"]
    regs["u_regs: lbx_regs"]
    fsm["u_auth_fsm: lbx_auth_fsm"]
    cip["u_cipher: lbx_cipher"]
    dm["u_debug: lbx_debug"]
  end
  apb <-->|"APB"| regs
  regs -->|"pw_valid, pw_data, relock"| fsm
  fsm -->|"auth_state, fail_count"| regs
  fsm -->|"lockout_pulse"| cip
  regs -->|"key_we, key_wdata, data_in, start, clear"| cip
  cip -->|"data_out, busy, done, key_valid"| regs
  cip -->|"step_count"| dm
  regs -->|"status"| dm
  otp -->|"otp_passwd_i"| fsm
  lc -->|"lc_debug_en_i"| dm
  lc -->|"lc_debug_en_i"| cip
  dbg <-->|"dbg_req_i, dbg_addr_i, dbg_rdata_o, dbg_ack_o"| dm
```

## Internal signals

| Signal | From | To | Width |
| --- | --- | --- | --- |
| `pw_valid` | `lbx_regs` | `lbx_auth_fsm` | 1 |
| `pw_data` | `lbx_regs` | `lbx_auth_fsm` | 32 |
| `relock` | `lbx_regs` | `lbx_auth_fsm` | 1 |
| `auth_state` | `lbx_auth_fsm` | `lbx_regs` | 3 |
| `fail_count` | `lbx_auth_fsm` | `lbx_regs` | 2 |
| `lockout_pulse` | `lbx_auth_fsm` | `lbx_cipher` | 1 |
| `key_we` | `lbx_regs` | `lbx_cipher` | 4 |
| `key_wdata` | `lbx_regs` | `lbx_cipher` | 32 |
| `data_in` | `lbx_regs` | `lbx_cipher` | 32 |
| `start` | `lbx_regs` | `lbx_cipher` | 1 |
| `clear` | `lbx_regs` | `lbx_cipher` | 1 |
| `data_out` | `lbx_cipher` | `lbx_regs` | 32 |
| `busy` | `lbx_cipher` | `lbx_regs` | 1 |
| `done` | `lbx_cipher` | `lbx_regs` | 1 |
| `key_valid` | `lbx_cipher` | `lbx_regs` | 1 |
| `step_count` | `lbx_cipher` | `lbx_debug` | 6 |
| `status` | `lbx_regs` | `lbx_debug` | 32 |

The meaning of each signal is in [interfaces.md](interfaces.md). Two top-level inputs fan out
inside `lbx_top`: `otp_passwd_i` goes to `lbx_auth_fsm` only, and `lc_debug_en_i` goes to
`lbx_debug` and `lbx_cipher`.

## Module responsibility

| Module | Responsibility | Requirements owned |
| --- | --- | --- |
| `lbx_pkg` | Register offsets, `CTRL` bit positions, `auth_state_e`, debug addresses, `DESIGN_ID`, `MAX_FAILS`, `LFSR_STEPS`, `LFSR_TAPS`, `LFSR_SEED` | – |
| `lbx_top` | Instances and wires only, no logic | SR-10 |
| `lbx_regs` | APB decode, per-register write-allowed terms, `pslverr_o`, `KEY_LOCK`, `DATA_IN`, `STATUS` packing, read mux, pulses to the other modules | SR-01, SR-02, SR-03, SR-11, SR-12 |
| `lbx_auth_fsm` | Unlock FSM, one-cycle full-width password compare, fail counter, lockout pulse | SR-05, SR-06, SR-07 |
| `lbx_cipher` | Key store, written flags, zeroise, LFSR keystream, `DATA_OUT`, `BUSY`, `DONE`, step count | SR-08, SR-12 |
| `lbx_debug` | Registered read-only debug mux, gated by `lc_debug_en_i` | SR-09, SR-10 |

SR-04 (secure reset values) applies to every module.

## Design rules

- The key is stored in one place, `lbx_cipher`. It enters through `key_we` and `key_wdata` and has
  no output port; the LFSR load is the only place it is read.
- All access decisions are made in `lbx_regs` in the access cycle, before any register changes.
  Every pulse to another module is gated by the same decision, so a rejected write reaches no module.
- `lbx_debug` has inputs from `lbx_regs` and `lbx_cipher` only, and no output except `dbg_rdata_o`
  and `dbg_ack_o`.
- `lbx_top` contains no logic, so every cross-module flow is visible in its port connections.
- One clock `clk_i` and one asynchronous active-low reset `rst_ni`; every flop has an explicit reset
  value.

## Asset storage

| Asset | Stored in | Notes |
| --- | --- | --- |
| A1 Key | `lbx_cipher`: `key_q` (128 bits), `key_set_q` (written flags) | Cleared by reset and zeroise |
| A2 Password and OTP reference | Not stored | `pw_data` and `otp_passwd_i` meet only in the compare in `lbx_auth_fsm`; only the match bit `match_q` is kept |
| A3 Cipher internal state | `lbx_cipher`: `lfsr_q` | Leaves the module only as `data_out` after the last step |
| A4 Lock and authentication state | `lbx_regs`: `key_lock_q`; `lbx_auth_fsm`: `state_q`, `fail_count_q` | Visible read-only through `STATUS` |
| A5 Debug gating | Top-level input `lc_debug_en_i`; `lbx_cipher` keeps one flop of its previous value for edge detection | Not writable by any Lockbox interface |
