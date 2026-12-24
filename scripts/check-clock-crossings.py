"""Fail when a fitted build has a clock crossing that nobody has reviewed.

check-clock-crossings.py PROJECT_DIR [--quartus-bin DIR] [--accept]
PROJECT_DIR holds ap_core.qpf and its fitted database. Paths are grouped by
clock pair, destination register and source register, without bit numbers or
the fitter's names, so the list does not depend on the seed. A group must be in
scripts/clock-crossings.txt with at least as many bit pairs. --accept rewrites
that file: use it only after checking each reported crossing in the RTL.

A crossing is safe when it is one bit into a synchronizer, or a bundle that is
held still while a synchronized event says to take it. It is not safe when one
unsynchronized bit reaches several state registers: they can disagree, as when
the display mode left the VRAM scheduler without a slot (Golden Sun, 0.6.0).
"""
import argparse
import collections
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
LIST = HERE / "clock-crossings.txt"
CLOCKS = (("general[0]", "video"), ("general[1]", "video90"), ("general[2]", "render"), ("general[3]", "cpu"),
          ("clk_74a", "host"), ("clk_74b", "hostb"), ("spiclk", "spi"))


def clock(name):
    return next((short for key, short in CLOCKS if key in name), name)


def plain(name):
    """The register's hierarchical name without entity types or fitter suffixes."""
    name = re.sub(r"~(DUPLICATE|_Duplicate(_\d+)?|_emulated|SCLR_LUT|feeder)\b", "", name.replace("core_top:ic|", ""))
    name = re.sub(r"(_rtl_\d+|auto_generated|altsyncram_\w+|dpram_\w+)", "*", name)
    name = re.sub(r"(ram_block\d+a|port[ab]_address_reg|port[ab]_datain_reg|lutrama)\d+", r"\1#", name)
    return re.sub(r"\b[\w.]+:", "", name)


def groups(path):
    lines = path.read_text().splitlines()
    if not lines or lines[-1] != "END":
        raise SystemExit("The crossing list is incomplete")
    pairs, depth = collections.defaultdict(set), collections.Counter()
    for line in lines[:-1]:
        start, end, levels, source, target = line.split("\t")
        source, target = plain(source), plain(target)
        key = (f"{clock(start)}>{clock(end)}", re.sub(r"\[\d+\]", "[]", target), re.sub(r"\[\d+\]", "[]", source))
        pairs[key].add((source, target))
        depth[key] = max(depth[key], int(levels))
    if not pairs:
        raise SystemExit("No clock crossings found: the clocks were not recognised")
    return {key: len(value) for key, value in pairs.items()}, depth


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("project", type=Path)
    parser.add_argument("--quartus-bin", type=Path, default=Path("C:/intelFPGA_lite/18.1/quartus/bin64"))
    parser.add_argument("--accept", action="store_true")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory() as scratch:
        out = Path(scratch) / "crossings.txt"
        done = subprocess.run([str(options.quartus_bin / "quartus_sta"), "-t", str(HERE / "list-clock-crossings.tcl"), out.as_posix()],
                              cwd=options.project, capture_output=True, text=True)
        if done.returncode or not out.exists():
            raise SystemExit("quartus_sta failed:\n" + done.stdout[-1500:])
        found, depth = groups(out)
    if options.accept:
        LIST.write_text("".join(f"{found[k]}\t" + "\t".join(k) + "\n" for k in sorted(found)), newline="\n")
        print(f"Accepted {len(found)} crossing groups")
        sys.exit()
    known = {}
    for line in LIST.read_text().splitlines():
        count, *key = line.split("\t")
        known[tuple(key)] = int(count)
    bad = [k for k in sorted(found) if found[k] > known.get(k, 0)]
    for k in bad:
        print(f"NEW {k[0]}: {k[1]} <- {k[2]} ({found[k]} bit pairs, {known.get(k, 0)} reviewed, up to {depth[k]} levels of logic)")
    gone = len(set(known) - set(found))
    if bad:
        raise SystemExit(f"FAIL: {len(bad)} unreviewed clock crossings")
    print(f"PASS: {len(found)} clock crossing groups, all reviewed" + (f"; {gone} listed ones no longer exist" if gone else ""))
