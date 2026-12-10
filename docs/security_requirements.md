# Security requirements

Lockbox protects five assets with twelve requirements. Each requirement has an owning module and
one directed test in `tb/lbx_tb.sv`, described in [verification_plan.md](verification_plan.md).
The threats each requirement mitigates are listed in [threat_model.md](threat_model.md).

## Assets

| ID | Asset | Property protected |
|----|-------|--------------------|
| A1 | Key (`KEY0` to `KEY3`) | Confidentiality, integrity |
| A2 | Password and OTP reference | Confidentiality |
| A3 | Cipher internal state (LFSR) | Confidentiality |
| A4 | Lock and authentication state (`KEY_LOCK`, FSM state, fail counter) | Integrity |
| A5 | Debug gating | Integrity |

## Requirements

Register names and access conditions are defined in [register_map.md](register_map.md), states in
[fsm.md](fsm.md).

| ID | Requirement | Owner module | Verified by |
|----|-------------|--------------|-------------|
| SR-01 | Key registers are never readable. APB reads of `KEY0` to `KEY3` return zero in every state and at both privilege levels | `lbx_regs` | S01 |
| SR-02 | A key write takes effect only when it is privileged, the state is `UNLOCKED` and `KEY_LOCK` is clear | `lbx_regs` | S02 |
| SR-03 | `KEY_LOCK` is sticky. Once set, only reset clears it | `lbx_regs` | S03 |
| SR-04 | Every security-relevant flop has a secure reset value: state `LOCKED`, fail counter zero, `KEY_LOCK` clear, key, key flags, LFSR and `DATA_OUT` zero | All | S04 |
| SR-05 | The password compare is full width and takes one cycle, whatever the data. The password and the OTP reference are never readable | `lbx_auth_fsm` | S05 |
| SR-06 | Three consecutive failed attempts force `LOCKOUT`. Only reset leaves `LOCKOUT`. The fail counter clears only on reset or success | `lbx_auth_fsm` | S06 |
| SR-07 | Every unused FSM encoding moves to `LOCKOUT` on the next clock | `lbx_auth_fsm` | S07 |
| SR-08 | The key, the key flags and the cipher state are zeroised on an accepted `CLEAR`, on entry to `LOCKOUT`, and on a rising edge of `lc_debug_en_i` | `lbx_cipher` | S08 |
| SR-09 | The debug port returns data only while `lc_debug_en_i` is high, and never returns assets A1 to A3 | `lbx_debug` | S09 |
| SR-10 | The debug port is read-only. It cannot write any register or change lock and authentication state | `lbx_debug`, `lbx_top` | S10 |
| SR-11 | A rejected access raises `pslverr_o` and changes no state. The check completes in the access cycle, before any register is updated | `lbx_regs` | S11 |
| SR-12 | `DATA_OUT` carries only finished cipher output. It reads zero while `BUSY` and after zeroise. No other output carries key-dependent data | `lbx_cipher`, `lbx_regs` | S12 |
