# Lockbox threat model

This document names who attacks Lockbox, through which interface, and which requirement stops each
threat. Assets A1 to A5 and requirements SR-01 to SR-12 are defined in
[security_requirements.md](security_requirements.md); the modules are described in
[architecture.md](architecture.md).

## Context

Lockbox sits inside an SoC. A CPU reaches it over APB and runs both privileged firmware and
unprivileged software. The SoC debug module drives the debug port. OTP memory supplies the
reference password, and a lifecycle controller supplies `lc_debug_en_i`. The SoC obligations are in
[integration_guide.md](integration_guide.md).

## Trust boundaries

| ID | Boundary | What crosses it |
| --- | --- | --- |
| TB1 | APB bus | Requests from privileged and unprivileged software, told apart only by `pprot_i[0]` |
| TB2 | Debug port | Read requests from whoever controls the SoC debug module |
| TB3 | Sideband inputs | `otp_passwd_i`, `lc_debug_en_i`, clock and reset. Trusted by assumption |

## Adversaries

| ID | Adversary | Capabilities | Goal |
| --- | --- | --- | --- |
| ADV-1 | Unprivileged software | Any APB access with `pprot_i[0]` low. Observes responses, errors and timing | Read, replace or destroy the key. Gain privileged functions |
| ADV-2 | Compromised privileged firmware, after boot code set `KEY_LOCK` | Any APB access at any privilege | Read or replace the locked key. Guess the password |
| ADV-3 | Debug attacker on a production device | Drives `dbg_req_i` and `dbg_addr_i`. Cannot change `lc_debug_en_i` | Read secrets or weaken locks through debug |

## Assumptions

- OTP contents and the lifecycle controller are trusted and correct.
- Reset is trusted, and its release is synchronised outside Lockbox.
- The bus fabric sets `pprot_i` correctly and obeys the APB protocol.
- The design has a single clock domain.

## Threats

| ID | Threat | Adversary | Asset | Mitigation | Weakness class |
| --- | --- | --- | --- | --- | --- |
| T-01 | Key read back through APB | ADV-1, ADV-2 | A1 | SR-01 | CWE-1262 |
| T-02 | Key written without privilege or authentication | ADV-1 | A1 | SR-02 | CWE-1262 |
| T-03 | `KEY_LOCK` cleared or bypassed after it was set | ADV-2 | A4 | SR-03 | CWE-1231 |
| T-04 | Insecure state after reset, such as an unlocked FSM or a stale key | ADV-1 | A1, A4 | SR-04 | CWE-1221, CWE-1271 |
| T-05 | Password recovered through compare timing or partial compare | ADV-2 | A2 | SR-05 | CWE-1254 |
| T-06 | Password brute-forced because lockout fails | ADV-2 | A2, A4 | SR-06 | CWE-307 |
| T-07 | FSM pushed into an undefined state that grants access | ADV-1, ADV-2 | A4 | SR-07 | CWE-1245 |
| T-08 | Key or cipher state survives `CLEAR`, lockout or debug entry | ADV-2, ADV-3 | A1, A3 | SR-08 | CWE-1239, CWE-1272 |
| T-09 | Debug port exposes key, password or cipher state | ADV-3 | A1, A2, A3 | SR-09 | CWE-1244 |
| T-10 | Debug port answers on a production device | ADV-3 | A5 | SR-09 | CWE-1191 |
| T-11 | Debug logic overrides `KEY_LOCK` or the FSM state | ADV-3 | A4 | SR-10 | CWE-1234 |
| T-12 | Rejected write still takes effect before the error is raised | ADV-1 | A1, A4 | SR-11 | CWE-1280 |
| T-13 | Key-dependent data leaks through `DATA_OUT` or another output | ADV-1 | A1, A3 | SR-12 | CWE-1239 |

Weakness classes use the hardware design view of CWE (CWE-1194), except CWE-307, which comes from
the software view.

## Out of scope

- Physical side channels such as power and electromagnetic analysis.
- Fault injection, including clock and voltage glitching.
- Hardware Trojans and supply-chain tampering.
- Attacks on OTP, the lifecycle controller or the bus fabric.

## Accepted risks

- The cryptographic strength of the password and cipher, as stated under Limitations in
  [spec.md](spec.md).
- Reset clears the fail counter, so lockout limits password attempts per reset, not in total.
- Privileged firmware can zeroise the key at any time with `CLEAR`. This denial of service is
  accepted.
