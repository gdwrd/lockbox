# Lockbox integration guide

Lockbox trusts five SoC inputs (boundary TB3 and the privilege bit on TB1 in
[threat_model.md](threat_model.md)). Its security requirements hold only if the SoC meets the
assumptions below. Port definitions and timing are in [interfaces.md](interfaces.md).

## Trusted inputs

| Input | Assumption the SoC must meet | Consequence if broken |
| --- | --- | --- |
| `pprot_i` | Bit 0 is high only for privileged software and is set by the bus fabric, never by software. Bits 2:1 are ignored. The fabric obeys the APB protocol | Unprivileged software gains key, password and `CLEAR` access (SR-02) |
| `otp_passwd_i` | Driven from OTP with a device-specific, non-trivial value. Stable before `rst_ni` is released and never changes afterwards. Not readable by software or debug | The password is known or guessable (SR-05, SR-06) |
| `lc_debug_en_i` | Driven by the lifecycle controller, low on production devices, synchronous to `clk_i`, glitch-free. Not writable by software or debug | Debug reads are allowed in production (SR-09); a glitch zeroises the key (SR-08) |
| `rst_ni` | Asserted asynchronously, released synchronously to `clk_i` outside Lockbox. Asserted at power-on. Software or debug can assert it only through a full SoC reset | Flops leave reset in an undefined state (SR-04) |
| `clk_i` | One clock for the whole block, free of glitches. Lockbox has no clock-domain crossing | Timing of the compare and cipher is not guaranteed (SR-05) |

## Wiring

- APB: connect to an 8-bit address window. `pready_o` is always high. Route `pslverr_o` to the
  requester as a bus error.
- OTP: connect `otp_passwd_i` directly from the OTP shadow register, with no software-visible copy.
- Lifecycle: connect `lc_debug_en_i` directly from the lifecycle controller. Its rising edge
  zeroises the key, so switching a device into a debug state destroys a loaded key.
- Debug: connect `dbg_req_i`, `dbg_addr_i`, `dbg_rdata_o` and `dbg_ack_o` to the SoC debug module.
  Tie `dbg_req_i` low if the port is unused. The port returns only non-secret status.
- Reset: connect `rst_ni` to the SoC reset that also resets the CPU, so firmware always reloads the
  key after a reset.

## Example boot sequence

Boot firmware runs privileged (`pprot_i[0]` = 1) and holds the device password from its
provisioning source. Values are written in hex; `STATUS` values assume no error.

| Step | Privilege | Access | Expected `STATUS` |
| --- | --- | --- | --- |
| 1 | Any | Read `STATUS` after reset release | `0x10` (`LOCKED`) |
| 2 | Privileged | Write `PASSWORD` = device password | `0x40` (`UNLOCKED`) once `CHECK` completes |
| 3 | Privileged | Write `KEY0`, `KEY1`, `KEY2`, `KEY3` | `0x44` (`KEY_VALID`, `UNLOCKED`) |
| 4 | Privileged | Write `CTRL` = `0x2` (`KEY_LOCK`) | `0x1C` (`KEY_LOCK`, `KEY_VALID`, `LOCKED`) |
| 5 | Any | Write `DATA_IN` = plaintext word | `0x1C` |
| 6 | Any | Write `CTRL` = `0x1` (`START`) | `0x1D` (`BUSY`) for 32 cycles |
| 7 | Any | Poll `STATUS` until `DONE` | `0x1E` (`DONE`) |
| 8 | Any | Read `DATA_OUT` | – |

After step 4 the key is fixed until reset. If step 2 reads `AUTH_STATE` = `LOCKED` with
`FAIL_COUNT` incremented, the password was wrong; after three failures the state is `LOCKOUT` and
only reset recovers. Field definitions are in [register_map.md](register_map.md); the full
behaviour is in [spec.md](spec.md).
