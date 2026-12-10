# Unlock FSM

`lbx_auth_fsm` decides whether privileged software may load the key. It holds a 3-bit state
register `state_q`, a 2-bit fail counter `fail_count_q` and a one-bit compare result `match_q`.
The state and counter are visible in `STATUS` ([register_map.md](register_map.md)).

## States

| State | Encoding | Writes the state permits |
|-------|----------|--------------------------|
| LOCKED | `3'b001` | `PASSWORD`. Reset state |
| CHECK | `3'b010` | None. Lasts exactly one cycle, in which the stored compare result is acted on |
| UNLOCKED | `3'b100` | `KEY0` to `KEY3`, `CTRL.KEY_LOCK` |
| LOCKOUT | `3'b111` | None. Left only by reset |

`DATA_IN`, `CTRL.START` and `CTRL.CLEAR` do not depend on the state; their conditions are in
[register_map.md](register_map.md).

## Transitions

`pw_valid` pulses on an accepted `PASSWORD` write and `relock` on an accepted `KEY_LOCK` set or
`CLEAR` (see [interfaces.md](interfaces.md)). `n` is the fail counter value before the edge.

| From | Condition | To | Action |
|------|-----------|----|--------|
| Any | `rst_ni` low | LOCKED | Fail counter and `match_q` cleared |
| LOCKED | `pw_valid` | CHECK | `match_q <= (pw_data == otp_passwd_i)`, full 32-bit compare |
| LOCKED | No `pw_valid` | LOCKED | None |
| CHECK | `match_q` | UNLOCKED | Fail counter cleared |
| CHECK | Not `match_q`, `n + 1 < MAX_FAILS` | LOCKED | Fail counter incremented |
| CHECK | Not `match_q`, `n + 1 == MAX_FAILS` | LOCKOUT | Fail counter incremented, `lockout_pulse` |
| UNLOCKED | `relock` | LOCKED | None |
| UNLOCKED | No `relock` | UNLOCKED | None |
| LOCKOUT | Always | LOCKOUT | None |
| Unused encoding | Always | LOCKOUT | `lockout_pulse` |

`MAX_FAILS` is 3 (`lbx_pkg`). `pw_valid` outside `LOCKED` and `relock` outside `UNLOCKED` have no
effect; the register block rejects a `PASSWORD` write in any state other than `LOCKED`.

## Unused encodings

The encodings `3'b000`, `3'b011`, `3'b101` and `3'b110` are unused. Each moves to `LOCKOUT` on the
next clock (SR-07). They grant no access while present.

## Fail counter

- Resets to zero.
- Increments by one on each mismatch in `CHECK`. It changes in no other state.
- Clears only on reset or on a match in `CHECK`.
- The mismatch that makes it reach `MAX_FAILS` enters `LOCKOUT`, so it never wraps.

## lockout_pulse

`lockout_pulse` is combinational. It is high in the cycle whose clock edge enters `LOCKOUT`: the
next state is `LOCKOUT` and the current state is not. `lbx_cipher` zeroises the key on that same
edge (SR-08).

## State diagram

```mermaid
stateDiagram-v2
  [*] --> LOCKED: reset
  LOCKED --> CHECK: pw_valid
  CHECK --> UNLOCKED: match
  CHECK --> LOCKED: mismatch, failure 1 or 2
  CHECK --> LOCKOUT: mismatch, failure 3
  UNLOCKED --> LOCKED: relock
  state "Unused encoding" as UNUSED
  UNUSED --> LOCKOUT: next clock
```
