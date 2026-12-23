import re, collections
f = "/home/EDA/projects/systolic_array_int8/physical_design/v2_runs/p3p4_u60/reports/fp_review/opt/pins.txt"
W, H = 602.6, 602.11
pins = []
for line in open(f):
    n, lay, x, y = line.split()
    pins.append((n, lay, float(x), float(y)))
def side(x, y):
    d = {"L": x, "R": W - x, "B": y, "T": H - y}
    return min(d, key=d.get)
groups = collections.defaultdict(list)
for n, lay, x, y in pins:
    groups[side(x, y)].append((n, lay, x, y))
exp = {"L": r"^a_", "T": r"^w_", "B": r"^c_"}
for s in "LTBR":
    g = groups[s]
    lays = collections.Counter(p[1] for p in g)
    bad = [p[0] for p in g if s in exp and not re.match(exp[s], p[0])]
    if s == "R": bad = [p[0] for p in g if re.match(r"^(a_|w_|c_)", p[0])]
    print(f"SIDE {s}: {len(g)} pins, layers {dict(lays)}, wrong-group {bad[:5]}")
    coord = 3 if s in "LR" else 2
    xs = sorted(p[coord] for p in g)
    gaps = [round(b - a, 2) for a, b in zip(xs, xs[1:])]
    if gaps: print(f"   span {xs[0]:.2f}..{xs[-1]:.2f} um, pitch min {min(gaps)} max {max(gaps)}")
# bus order
for bus, s in (("a_data", "L"), ("w_data", "T"), ("c_data", "B")):
    coord = 3 if s in "LR" else 2
    bits = sorted(((int(re.search(r"\[(\d+)\]", p[0]).group(1)), p[coord]) for p in groups[s] if p[0].startswith(bus + "[")))
    pos = [c for _, c in bits]
    inc = all(b > a for a, b in zip(pos, pos[1:])); dec = all(b < a for a, b in zip(pos, pos[1:]))
    print(f"BUS {bus}: {len(bits)} bits, bit0 at {pos[0]:.2f}, bit{len(bits)-1} at {pos[-1]:.2f}, monotonic {'increasing' if inc else 'decreasing' if dec else 'NO'}")
for n in ("clk", "PCLK", "rst_n", "PRESETn", "scan_en", "test_mode"):
    p = [q for q in pins if q[0] == n][0]
    print(f"PIN {n}: side {side(p[2], p[3])} at ({p[2]:.2f}, {p[3]:.2f}) -> {100*p[3]/H:.1f}% of die height")
