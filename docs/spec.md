# Lockbox specification

Lockbox is an APB peripheral that stores a 128-bit key which software can use but never read.
This document describes behaviour. Register offsets, fields and access conditions are in
[register_map.md](register_map.md), ports and timing in [interfaces.md](interfaces.md), the unlock
FSM in [fsm.md](fsm.md), and the requirements SR-01 to SR-12 in
[security_requirements.md](security_requirements.md). Constants come from
[`rtl/lbx_pkg.sv`](../rtl/lbx_pkg.sv).

## Features

- Password unlock against a 32-bit reference supplied from OTP, compared full width in one cycle.
- Write-only key registers `KEY0` to `KEY3`, frozen by the sticky `KEY_LOCK` bit until reset.
- Lockout after `MAX_FAILS` = 3 failed password attempts; only reset leaves `LOCKOUT`.
- Stream cipher with fixed latency: `DATA_OUT` = `DATA_IN` XOR a key-derived keystream.
- Zeroise on `CLEAR`, on entry to `LOCKOUT` and on a rising edge of `lc_debug_en_i`.
- Read-only debug port that returns non-secret status only while `lc_debug_en_i` is high.
- One clock, one asynchronous active-low reset, no wait states.

## Operating flow

| Step | Who | Register writes | Result |
| --- | --- | --- | --- |
| Unlock | Privileged firmware | `PASSWORD` = reference value | `AUTH_STATE` goes `LOCKED` → `CHECK` → `UNLOCKED` |
| Load | Privileged firmware | `KEY0` to `KEY3` | `KEY_VALID` sets once all four words are written |
| Lock | Privileged firmware | `CTRL.KEY_LOCK` = 1 | `KEY_LOCK` sets; `AUTH_STATE` returns to `LOCKED` |
| Use | Any software | `DATA_IN`, then `CTRL.START` = 1; poll `STATUS.DONE`; read `DATA_OUT` | Cipher result |

A worked boot sequence with expected `STATUS` values is in
[integration_guide.md](integration_guide.md).

## Access rules

An APB access takes effect on the clock edge that ends its access cycle (`psel_i & penable_i`).
Every write is checked against its condition in [register_map.md](register_map.md) in that cycle.
A rejected write raises `pslverr_o` and changes no state. Reads never need privilege and never
change state.

`CTRL` writes:

- The write is accepted only if the condition of every bit written as 1 holds. Otherwise the whole
  write is rejected. A write with bits 2:0 all zero is accepted and does nothing.
- Several bits in one accepted write act together. `CLEAR` wins over `START`: a write of `0x5`
  zeroises and starts no operation.
- An accepted `KEY_LOCK` or `CLEAR` returns the FSM from `UNLOCKED` to `LOCKED`. In any other state
  it leaves the FSM unchanged.

Key words:

- A key write stores the word and sets its written flag. Rewriting a word replaces it and keeps the
  flag set. `KEY_VALID` is the AND of the four flags.
- A key write during an operation does not affect that operation; the keystream was loaded at
  `START`.
- After `KEY_LOCK` is set, firmware can unlock again with the password, but key writes stay
  rejected until reset. If the key is zeroised while `KEY_LOCK` is set, no new key can be loaded
  before reset.

Password:

- A `PASSWORD` write is accepted only in `LOCKED`. The FSM stores one match bit, never the
  password. `CHECK` lasts exactly one cycle: the FSM leaves it on the edge after the one that
  accepts the write, whatever the value.
- A match moves to `UNLOCKED` and clears `FAIL_COUNT`. A mismatch increments `FAIL_COUNT` and
  moves to `LOCKED`, or to `LOCKOUT` on the third consecutive failure. `FAIL_COUNT` clears only on
  reset or success, so in `LOCKOUT` it reads 3.

## Cipher operation

The keystream comes from a 32-bit Galois LFSR. One step is:

```
lfsr = (lfsr >> 1) ^ (lfsr[0] ? LFSR_TAPS : 0)
```

An operation computes:

```
seed     = KEY0 ^ KEY1 ^ KEY2 ^ KEY3
lfsr     = (seed != 0) ? seed : LFSR_SEED
repeat LFSR_STEPS times: step lfsr
DATA_OUT = DATA_IN ^ lfsr
```

| Constant | Value | Meaning |
| --- | --- | --- |
| `LFSR_TAPS` | `32'h8020_0003` | Galois tap mask |
| `LFSR_SEED` | `32'h5A5A_A5A5` | Load value when the key words XOR to zero |
| `LFSR_STEPS` | 32 | Steps per operation |

The keystream depends only on the key, so running `DATA_OUT` back through the cipher with the same
key returns the original word.

| `KEY0` | `KEY1` | `KEY2` | `KEY3` | `DATA_IN` | `DATA_OUT` |
| --- | --- | --- | --- | --- | --- |
| `0x00000001` | `0x00000000` | `0x00000000` | `0x00000000` | `0xCAFEF00D` | `0x40F1CDB8` |
| `0x01234567` | `0x89ABCDEF` | `0xFEDCBA98` | `0x76543210` | `0x00000000` | `0x1935C0B4` |

The second row uses `LFSR_SEED`, because its key words XOR to zero.

Timing, counted in clock edges after edge E0 that ends the accepted `START` write:

| Edge | Effect |
| --- | --- |
| E0 | `DONE` and `DATA_OUT` clear; LFSR loads; step count 0; `BUSY` sets |
| E1 to E31 | One LFSR step each; step count increments |
| E32 | Last step; `DATA_OUT` = `DATA_IN` XOR LFSR; `DONE` sets; `BUSY` clears |

`BUSY` is high for exactly 32 cycles whatever the key and data. `DATA_OUT` reads zero while `BUSY`
is set. `DATA_IN` writes are rejected while `BUSY`, so the result always uses the `DATA_IN` value
present at `START`. After E32 the step count holds 32 and the LFSR holds its final value until the
next `START` or zeroise. `START` needs `KEY_VALID` and not `BUSY`; it is accepted again while `DONE`
is set and does not depend on the FSM state.

## Zeroise behaviour

Zeroise has three sources: an accepted `CLEAR`, entry to `LOCKOUT`, and a rising edge of
`lc_debug_en_i`. It acts on the same clock edge as its source and has priority over every other
update in the cipher. It clears:

- the four key words and their written flags, so `KEY_VALID` clears;
- the LFSR and the step count;
- `DATA_OUT`, `DONE` and `BUSY`, which aborts a running operation.

Zeroise leaves `DATA_IN`, `KEY_LOCK`, the FSM state and `FAIL_COUNT` unchanged, apart from the
relock that an accepted `CLEAR` causes in `UNLOCKED`. A falling edge of `lc_debug_en_i` does not
zeroise.

## Reset behaviour

`rst_ni` is asynchronous and active low. Every flop has an explicit reset value:

| Item | Reset value |
| --- | --- |
| FSM state | `LOCKED` |
| `FAIL_COUNT`, stored match bit | 0 |
| Key words, written flags, LFSR, step count | 0 |
| `DATA_IN`, `DATA_OUT`, `DONE`, `BUSY`, `KEY_LOCK` | 0 |
| Debug outputs, previous `lc_debug_en_i` value | 0 |

`STATUS` reads `0x10` after reset. Reset is the only way to clear `KEY_LOCK` and to leave `LOCKOUT`.
Because the previous `lc_debug_en_i` value resets to 0, a high `lc_debug_en_i` at reset release
causes one zeroise on the first clock edge, which leaves the already-zero key unchanged.

## Debug port

While `lc_debug_en_i` is high, a request on `dbg_req_i` returns on the next clock edge with
`dbg_ack_o` high and `dbg_rdata_o` set by `dbg_addr_i`: `0x0` the `STATUS` value, `0x1` the step
count, `0x2` `DESIGN_ID` = `32'h4C42_0100`, any other address zero. While `lc_debug_en_i` is low,
`dbg_ack_o` and `dbg_rdata_o` are zero. The port has no write path.

## Limitations

The 32-bit password and the LFSR cipher are placeholders for vetted primitives. They give the
access-control structure of a key store, not cryptographic strength; a production design replaces
the compare with a strong authentication scheme and the LFSR with a vetted cipher.
