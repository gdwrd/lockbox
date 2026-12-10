# Register map

Lockbox is an APB slave with nine 32-bit registers. Offsets are byte addresses on `paddr_i[7:0]`;
bus timing and privilege signalling are in [interfaces.md](interfaces.md). A machine-readable copy
of this map is [registers.yaml](registers.yaml).

## Summary

| Offset | Name | Read | Write | Reset |
|--------|------|------|-------|-------|
| 0x00 | CTRL | Zero | Each bit written as 1 meets its condition | 0x0 |
| 0x04 | STATUS | Data | None | 0x10 |
| 0x08 | PASSWORD | Zero | Privileged, state LOCKED | 0x0 |
| 0x0C | KEY0 | Zero | Privileged, state UNLOCKED, KEY_LOCK clear | 0x0 |
| 0x10 | KEY1 | Zero | Privileged, state UNLOCKED, KEY_LOCK clear | 0x0 |
| 0x14 | KEY2 | Zero | Privileged, state UNLOCKED, KEY_LOCK clear | 0x0 |
| 0x18 | KEY3 | Zero | Privileged, state UNLOCKED, KEY_LOCK clear | 0x0 |
| 0x1C | DATA_IN | Data | Any privilege, not BUSY | 0x0 |
| 0x20 | DATA_OUT | Data | None | 0x0 |

Reads never need privilege and never raise an error at a mapped offset. Bits not listed in a field
table read as zero and ignore writes.

## Fields

Access: `RO` read-only, `WO` write-only (reads return zero), `RW` read-write, `W1P` write 1 to pulse
(self-clearing, reads zero), `W1S` write 1 to set (sticky until reset, writing 0 has no effect).

### CTRL (0x00)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 0 | START | W1P | Starts one cipher operation. Condition: `KEY_VALID` set and not `BUSY` |
| 1 | KEY_LOCK | W1S | Freezes the key until reset and returns the state to `LOCKED`. Condition: privileged, state `UNLOCKED`. Visible as `STATUS.KEY_LOCK` |
| 2 | CLEAR | W1P | Zeroises the key and cipher state and returns the state from `UNLOCKED` to `LOCKED`. Condition: privileged |

### STATUS (0x04)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 0 | BUSY | RO | A cipher operation is running |
| 1 | DONE | RO | `DATA_OUT` holds a valid result |
| 2 | KEY_VALID | RO | All four key words were written since the last zeroise |
| 3 | KEY_LOCK | RO | Value of the sticky lock bit |
| 6:4 | AUTH_STATE | RO | Unlock FSM state encoding, see [fsm.md](fsm.md). Resets to `LOCKED` (`3'b001`) |
| 9:8 | FAIL_COUNT | RO | Failed password attempts since reset or the last success |

### PASSWORD (0x08)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 31:0 | PASSWORD | WO | Password attempt. An accepted write starts one compare against the OTP reference. Not stored |

### KEY0 to KEY3 (0x0C to 0x18)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 31:0 | KEY0 | WO | Key bits 31:0 |
| 31:0 | KEY1 | WO | Key bits 63:32 |
| 31:0 | KEY2 | WO | Key bits 95:64 |
| 31:0 | KEY3 | WO | Key bits 127:96 |

An accepted write stores the word and sets its written flag. `KEY_VALID` is set once all four
flags are set. Zeroise clears all four words and flags.

### DATA_IN (0x1C)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 31:0 | DATA_IN | RW | Data word for the next cipher operation |

### DATA_OUT (0x20)

| Bits | Name | Access | Description |
|------|------|--------|-------------|
| 31:0 | DATA_OUT | RO | Cipher result. Zero unless `DONE`; cleared on `START` and on zeroise |

## Access conditions

"Privileged" means `pprot_i[0]` is high. "State" is the unlock FSM state in [fsm.md](fsm.md).

| Access | Accepted when | Effect |
|--------|---------------|--------|
| Read of any mapped register | Always | Returns the value in the Read column |
| Write CTRL | Every bit written as 1 meets its condition | Each bit written as 1 takes effect; a write with bits 2:0 all zero does nothing |
| Write PASSWORD | Privileged, state `LOCKED` | Starts a compare, state moves to `CHECK` |
| Write KEY0 to KEY3 | Privileged, state `UNLOCKED`, `KEY_LOCK` clear | Stores the key word |
| Write DATA_IN | Not `BUSY` | Stores the data word |
| Write STATUS or DATA_OUT | Never | None |

A CTRL write is checked as a whole: if any bit written as 1 fails its condition, no bit takes
effect. When `CLEAR` and `START` are accepted together, zeroise takes priority and no operation runs.

## Error behaviour

`pslverr_o` is high in the access cycle of every access in the table below and low otherwise. An
access that raises `pslverr_o` changes no state (SR-11) and reads return zero.

| Access | `pslverr_o` |
|--------|-------------|
| Read or write of an offset not in the summary table | 1 |
| Write to STATUS or DATA_OUT | 1 |
| Write whose condition fails | 1 |
| Read of a mapped register | 0 |
| Accepted write | 0 |
