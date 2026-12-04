#!/usr/bin/python3
# Colour correction matrices for libcamera's software ISP from Android's CamX tuning data.
#
# usage: ccm.py TUNED.bin BASE.yaml OUT.yaml [STRENGTH]
#
# The colour correction module of a com.qti.tuned.*.bin keeps one 3x3 matrix (float32, rows summing
# to 1) per colour temperature range, each preceded by its range: ... 0, start, 0, end, 0, matrix.
# The table comes twice or more (normal and low light regions); the first matrix found for each range
# is taken. CamX denoises before its matrix, the software ISP does not, so the matrices are mixed with
# the identity by STRENGTH (default 0.5): full strength multiplies the colour noise.
# OUT.yaml is BASE.yaml (a libcamera simple pipeline tuning file) with a Ccm algorithm after Awb.
import struct
import sys

tuned, base, out = sys.argv[1:4]
strength = float(sys.argv[4]) if len(sys.argv) > 4 else 0.5
d = open(tuned, "rb").read()


def is_ccm(m):
    rows = [m[0:3], m[3:6], m[6:9]]
    return (all(x == x and abs(x) < 4 for x in m)
            and all(abs(sum(r) - 1) < 0.02 for r in rows)
            and all(rows[i][i] > 1.05 for i in range(3))
            and all(rows[i][j] < 0.2 for i in range(3) for j in range(3) if i != j))


table = {}
for off in range(20, len(d) - 36, 4):
    m = struct.unpack_from("<9f", d, off)
    if not is_ccm(m):
        continue
    z0, start, z1, end, z2 = struct.unpack_from("<5f", d, off - 20)
    if (z0, z1, z2) != (0, 0, 0) or not 0 < start < end <= 20000:
        continue
    if start < 1000 and end >= 10000:
        continue                  # a matrix for every temperature (a region's default)
    if start < 1000:
        ct = end - 150            # "up to" the end of the range
    elif end >= 10000:
        ct = 6500
    else:
        ct = (start + end) / 2
    table.setdefault(round(ct), m)

if len(table) < 2:
    sys.exit("ccm.py: no colour correction table in %s" % tuned)

ident = (1, 0, 0, 0, 1, 0, 0, 0, 1)
lines = ["  - Ccm:", "      ccms:"]
for ct in sorted(table):
    m = [strength * a + (1 - strength) * b for a, b in zip(table[ct], ident)]
    lines.append("        - ct: %d" % ct)
    lines.append("          ccm: [ %s ]" % ", ".join("%.4f" % x for x in m))

text = open(base).read().splitlines()
res, done = [], False
for line in text:
    res.append(line)
    if line.strip() == "- Awb:" and not done:
        res += lines
        done = True
if not done:
    sys.exit("ccm.py: no Awb entry in %s" % base)
open(out, "w").write("\n".join(res) + "\n")
print("ccm.py: %d matrices (%s K) at strength %.2f" % (
    len(table), ", ".join(str(c) for c in sorted(table)), strength))
