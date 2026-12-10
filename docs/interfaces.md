# Interfaces

Lockbox has three interfaces: an APB slave for software, a read-only debug port, and two trusted
sideband inputs. What the SoC must guarantee on each input is in
[integration_guide.md](integration_guide.md).

## Top-level ports (`lbx_top`)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk_i` | in | 1 | Single clock |
| `rst_ni` | in | 1 | Asynchronous reset, active low |
| `psel_i` | in | 1 | APB select |
| `penable_i` | in | 1 | APB enable |
| `pwrite_i` | in | 1 | APB direction, high for write |
| `pprot_i` | in | 3 | APB protection. Bit 0 high means privileged access |
| `paddr_i` | in | 8 | APB byte address |
| `pwdata_i` | in | 32 | APB write data |
| `prdata_o` | out | 32 | APB read data |
| `pready_o` | out | 1 | Always high, no wait states |
| `pslverr_o` | out | 1 | High on any rejected or unmapped access |
| `otp_passwd_i` | in | 32 | Reference password from OTP. Trusted, static after reset |
| `lc_debug_en_i` | in | 1 | Lifecycle controller allows debug. Trusted |
| `dbg_req_i` | in | 1 | Debug read request |
| `dbg_addr_i` | in | 4 | Debug read address |
| `dbg_rdata_o` | out | 32 | Debug read data |
| `dbg_ack_o` | out | 1 | Debug read answered |

## APB transfer timing

- The access cycle is the cycle in which `psel_i & penable_i` is high. A setup cycle (`psel_i`
  high, `penable_i` low) has no effect.
- `pready_o` is tied high, so every transfer completes in its first access cycle.
- `prdata_o` and `pslverr_o` are combinational from the address, direction, write data, privilege and current
  state. Both are zero outside the access cycle.
- Register updates, and the pulses to the other modules, take effect on the clock edge that ends the
  access cycle. A rejected access changes nothing on that edge (SR-11).

Register contents, access conditions and error cases are in [register_map.md](register_map.md).

## Privilege signalling

`pprot_i[0]` high marks a privileged access; `pprot_i[2:1]` are ignored. Reads never need
privilege. Writes to `PASSWORD`, `KEY0` to `KEY3`, `CTRL.KEY_LOCK` and `CTRL.CLEAR` need it.

## Debug port protocol

- The answer is registered. On each clock edge it captures `dbg_req_i & lc_debug_en_i` as the
  acknowledge and the selected value as the data, or zero without an accepted request. The answer
  therefore appears one cycle after `dbg_req_i`.
- Both outputs are also gated with `lc_debug_en_i`: while it is low, `dbg_ack_o` and `dbg_rdata_o`
  are zero, even in the cycle after an accepted request (SR-09).
- The port has no write path into any other module (SR-10).
- A rising edge of `lc_debug_en_i` zeroises the key and cipher state (SR-08).

| `dbg_addr_i` | Content |
|--------------|---------|
| `0x0` | Copy of `STATUS` |
| `0x1` | Cipher step count, zero-extended to 32 bits |
| `0x2` | `DESIGN_ID` (`0x4C420100`) |
| Others | Zero |

## Internal signals

Each leaf module port is the signal name with an `_i` or `_o` suffix. `lbx_top` also routes
`otp_passwd_i` to `lbx_auth_fsm`, and `lc_debug_en_i` to both `lbx_debug` and `lbx_cipher`.

| Signal | From | To | Width | Meaning |
|--------|------|----|-------|---------|
| `pw_valid` | `lbx_regs` | `lbx_auth_fsm` | 1 | Pulse on an accepted `PASSWORD` write |
| `pw_data` | `lbx_regs` | `lbx_auth_fsm` | 32 | Password word, valid with `pw_valid` |
| `relock` | `lbx_regs` | `lbx_auth_fsm` | 1 | Pulse when `KEY_LOCK` is set or `CLEAR` is accepted |
| `auth_state` | `lbx_auth_fsm` | `lbx_regs` | 3 | Current FSM state |
| `fail_count` | `lbx_auth_fsm` | `lbx_regs` | 2 | Failed attempts since reset or last success |
| `lockout_pulse` | `lbx_auth_fsm` | `lbx_cipher` | 1 | Pulse on entry to `LOCKOUT` |
| `key_we` | `lbx_regs` | `lbx_cipher` | 4 | One write enable per key word |
| `key_wdata` | `lbx_regs` | `lbx_cipher` | 32 | Key word to write |
| `data_in` | `lbx_regs` | `lbx_cipher` | 32 | Value of the `DATA_IN` register |
| `start` | `lbx_regs` | `lbx_cipher` | 1 | Pulse on an accepted `START` |
| `clear` | `lbx_regs` | `lbx_cipher` | 1 | Pulse on an accepted `CLEAR` |
| `data_out` | `lbx_cipher` | `lbx_regs` | 32 | Cipher result, zero unless `done` |
| `busy` | `lbx_cipher` | `lbx_regs` | 1 | Operation running |
| `done` | `lbx_cipher` | `lbx_regs` | 1 | Result valid |
| `key_valid` | `lbx_cipher` | `lbx_regs` | 1 | All four key words written since last zeroise |
| `step_count` | `lbx_cipher` | `lbx_debug` | 6 | LFSR steps completed in the current operation |
| `status` | `lbx_regs` | `lbx_debug` | 32 | Value of the `STATUS` register |

The pulses (`pw_valid`, `relock`, `key_we`, `start`, `clear`) are combinational and high only in
the accepted access cycle. `pw_data` and `key_wdata` equal `pwdata_i`.
