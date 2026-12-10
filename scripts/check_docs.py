#!/usr/bin/env python3
"""Check that the Lockbox documents agree with each other, the RTL and the testbench."""
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
REQS, THREATS, VPLAN = "security_requirements.md", "threat_model.md", "verification_plan.md"
# ID pattern -> home document that defines it
HOMES = {r"A\d": REQS, r"SR-\d\d": REQS, r"T-\d\d": THREATS, r"TB\d": THREATS,
         r"ADV-\d": THREATS, r"[FS]\d\d": VPLAN}
ID_RE = re.compile(r"\b(?:" + "|".join(HOMES) + r")\b")
TEST_RE = re.compile(r"\b[FS]\d\d\b")
ATTRS = ("offset", "read", "write", "reset")
problems = []


def rows(text):
    """Table rows as lists of cells without backticks, skipping header separators."""
    for line in text.splitlines():
        if line.startswith("|") and not re.match(r"\|[\s|:-]+$", line):
            yield [c.strip().strip("`") for c in line.strip().strip("|").split("|")]


def num(value):
    try:
        return int(str(value), 0)
    except ValueError:
        return str(value)


def show(value):
    return f"{value:#x}" if isinstance(value, int) else repr(value)


def read(path):
    if path.exists():
        return path.read_text()
    problems.append(f"{path.relative_to(ROOT)}: file missing")
    return ""


docs = {p.name: p.read_text() for p in [ROOT / "README.md", *DOCS.glob("*.md")] if p.exists()}
for home in sorted(set(HOMES.values()) - docs.keys()):
    docs[home] = read(DOCS / home)
defined = {name: {r[0] for r in rows(text)} for name, text in docs.items()}

# (a) every cited ID is defined as the first cell of a table row in its home document
for name, text in docs.items():
    for ident in sorted(set(ID_RE.findall(text))):
        home = next(h for pat, h in HOMES.items() if re.fullmatch(pat, ident))
        if ident not in defined[home]:
            problems.append(f"{name}: cites {ident}, which {home} does not define")

# (b) every requirement is cited by a threat row and a test row
reqs = sorted(i for i in defined[REQS] if re.fullmatch(r"SR-\d\d", i))
for home, kind, pattern in [(THREATS, "threat", r"T-\d\d"), (VPLAN, "test", r"[FS]\d\d")]:
    cells = " ".join(" ".join(r) for r in rows(docs[home]) if re.fullmatch(pattern, r[0]))
    problems += [f"{home}: {sr} is not cited by any {kind}" for sr in reqs if sr not in cells]

# (c) register names, offsets, access and reset values agree; so do field names and bits
regmap = read(DOCS / "register_map.md")
summary = {r[1]: (num(r[0]), r[2].lower(), r[3].lower(), num(r[4]))
           for r in rows(regmap) if re.fullmatch(r"0x[0-9A-Fa-f]+", r[0])}
yregs = (yaml.safe_load(read(DOCS / "registers.yaml")) or {}).get("registers", [])
ysum = {r["name"]: (num(r["offset"]), r["read"].lower(), r["write"].lower(), num(r["reset"]))
        for r in yregs}
pkg = read(ROOT / "rtl" / "lbx_pkg.sv")
paddr = {m[0]: int(m[1].replace("_", ""), 16)
         for m in re.findall(r"\bADDR_(\w+)\s*=\s*\d*'h([0-9A-Fa-f_]+)", pkg)}
sources = {"register_map.md": summary, "registers.yaml": ysum, "lbx_pkg.sv": paddr}
for reg in sorted(summary.keys() | ysum.keys() | paddr.keys()):
    problems += [f"register {reg}: missing from {s}" for s, t in sources.items() if reg not in t]
    md, ym = summary.get(reg), ysum.get(reg)
    if md and ym:
        problems += [f"register {reg}: {a} is {show(x)} in register_map.md but {show(y)} in "
                     "registers.yaml" for a, x, y in zip(ATTRS, md, ym) if x != y]
    if reg in paddr and (md or ym) and paddr[reg] != (md or ym)[0]:
        problems.append(f"register {reg}: offset is {show(paddr[reg])} in lbx_pkg.sv but "
                        f"{show((md or ym)[0])} in the register map")
# A field table under "### NAME (...)" or "### FIRST to LAST (...)" covers those registers.
order, covered = list(summary), set()
yfields = {r["name"]: {(f["name"], str(f["bits"])) for f in r.get("fields", [])} for r in yregs}
for head, body in re.findall(r"^### ([^(\n]+?) \(.*\n((?:.*\n)*?)(?=^#|\Z)", regmap, re.M):
    first, _, last = head.partition(" to ")
    if first not in order or (last or first) not in order:
        problems.append(f"register_map.md: field table '{head}' names no register in the summary")
        continue
    regs = order[order.index(first):order.index(last or first) + 1]
    covered.update(regs)
    md = {(r[1], r[0]) for r in rows(body) if re.fullmatch(r"\d+(:\d+)?", r[0])}
    ym = set().union(*(yfields.get(r, set()) for r in regs))
    for name, bits in sorted(md ^ ym):
        where = "register_map.md" if (name, bits) in md else "registers.yaml"
        problems.append(f"register {head}: field {name} [{bits}] only in {where}")
problems += [f"register_map.md: no field table for {reg}" for reg in order if reg not in covered]

# (d) every requirement is tagged in the RTL
rtl = "\n".join(p.read_text() for p in sorted(ROOT.glob("rtl/*.sv")))
comments = " ".join(re.findall(r"//.*", rtl))
problems += [f"rtl/: no '// {sr}' tag" for sr in reqs if sr not in comments]

# (e) every relative Markdown link resolves
for name, text in docs.items():
    base = ROOT if name == "README.md" else DOCS
    for target in re.findall(r"\]\(([^)\s]+)\)", text):
        target = target.split("#")[0]
        if target and ":" not in target and not (base / target).exists():
            problems.append(f"{name}: broken link {target}")

# the testbench runs exactly the tests in the verification plan
tb = ROOT / "tb" / "lbx_tb.sv"
if tb.exists():
    planned = {i for i in defined[VPLAN] if TEST_RE.fullmatch(i)}
    for ident in sorted(planned ^ set(TEST_RE.findall(tb.read_text()))):
        where = VPLAN if ident in planned else "tb/lbx_tb.sv"
        problems.append(f"test {ident}: only in {where}")

print("\n".join(problems) or "docs-check: all checks passed")
sys.exit(1 if problems else 0)
