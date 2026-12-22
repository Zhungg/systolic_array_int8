#!/usr/bin/env python3
"""collect_metrics.py - one row per run in runs/summary.csv + curated reports.

Called by run_pnr.sh after stage 07 / 08 (or `run_pnr.sh metrics`). Reads only
report files written by the flow, so it can be rerun at any time.

  runs/summary.csv          one line per run tag (rewritten if the tag exists)
  runs/<tag>/metrics.json   every value, including per-view hold slack
  runs/<tag>/reports/...    small reports the numbers come from (tracked in git;
                            the full run directory is not)

A value that cannot be found is left empty - never guessed.
Environment: flow_config.sh (PROJ_ROOT, PD_RUN_DIR, SYN_RUN_DIR, RUN_TAG ...).
"""
import csv
import glob
import gzip
import json
import os
import re
import shutil
import time

E = os.environ
ROOT = E["PROJ_ROOT"]
RUN = E["PD_RUN_DIR"]
SYN = E["SYN_RUN_DIR"]
TAG = E.get("RUN_TAG") or "baseline_200_alma"
RPT = os.path.join(RUN, "reports")
OUT = os.path.join(ROOT, "runs", TAG)
CSV = os.path.join(ROOT, "runs", "summary.csv")

COLUMNS = [
    "tag", "period_ns", "freq_mhz", "util", "mmmc", "syn_tag",
    "setup_wns_func", "setup_tns_func", "setup_wns_scan",
    "hold_wns", "hold_tns", "hold_worst_view", "drv_fep",
    "genus_slack_ns", "genus_cells", "genus_area_um2",
    "std_cells", "std_cell_area_um2", "die_w_um", "die_h_um", "density_route_pct",
    "place_overflow_h_pct", "place_overflow_v_pct", "place_max_hotspot",
    "route_overflow_h_pct", "route_overflow_v_pct",
    "skew_func_ns", "insertion_max_ns",
    "power_total_mw", "power_internal_mw", "power_switching_mw", "power_leakage_mw",
    "ir_vdd_mv", "ir_vss_mv", "ir_eff_mv",
    "drc", "antenna", "connectivity", "check_place",
    "runtime_s", "date",
]


def read(path):
    if not path or not os.path.isfile(path):
        return ""
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", errors="replace") as f:
        return f.read()


def newest(pattern):
    files = [p for p in glob.glob(pattern) if os.path.isfile(p) or os.path.isdir(p)]
    return max(files, key=os.path.getmtime) if files else ""


def fnum(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


def timing_summary(path):
    """report_timing_summary -expand_views -> {SETUP|HOLD: {view: (wns, tns, fep)}, DRV: fep}"""
    res = {"SETUP": {}, "HOLD": {}, "DRV": None}
    sec = None
    drv_fep = 0
    drv_seen = False
    for line in read(path).splitlines():
        m = re.match(r"#\s*(SETUP|HOLD|DRV)\s", line)
        if m:
            sec = m.group(1)
            view = None
            continue
        m = re.match(r"\s*View\s*:\s*(\S+)\s*(\S+)?\s*(\S+)?\s*(\S+)?", line)
        if m:
            view = m.group(1)
            if sec in ("SETUP", "HOLD") and m.group(4) is not None:
                res[sec][view] = (fnum(m.group(2)), fnum(m.group(3)), int(m.group(4)))
            continue
        m = re.match(r"\s*Check\s*:\s*\S+\s+\S+\s+\S+\s+(\d+)", line)
        if m and sec == "DRV" and view == "ALL":
            drv_fep += int(m.group(1))
            drv_seen = True
    res["DRV"] = drv_fep if drv_seen else None
    return res


def skew(path):
    """report_skew_groups: FUNC_MODE skew and max insertion delay of the setup.late corner."""
    for line in read(path).splitlines():
        if ":setup.late" not in line or "clk/FUNC_MODE" not in line:
            continue
        t = line.split()
        i = t.index("clk/FUNC_MODE")
        mx = fnum(t[i + 3])
        k = i + 6 + (2 if t[i + 6] == "auto" else 1)   # skip "auto computed" / "ignored" ...
        return fnum(t[k + 1]), mx
    return None, None


def ir_mv(rail_dir):
    """Worst static drop (mV) from Voltus EIVDB/eivdb-summary.json (full precision;
    the text reports print VDD node voltages rounded to 1 mV):
      VDD: nominal - min instance voltage, VSS: max instance voltage,
      eff: nominal - min effective (VDD - VSS) instance voltage."""
    try:
        with open(os.path.join(rail_dir, "Reports", "EIVDB", "eivdb-summary.json")) as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None, None, None
    nom = {n["net"]: float(n["nominal_voltage"]) for n in d.get("net_info", [])}
    vdd = vss = eff = None
    for r in d.get("instance_voltage", []):
        if r.get("analysis_mode") != "Worst":
            continue
        if r["net"] == "VDD":
            vdd = (nom["VDD"] - float(r["min"])) * 1000
        elif r["net"] == "VSS":
            vss = float(r["max"]) * 1000
    for r in d.get("effective_instance_voltage", []):
        if r.get("analysis_mode") == "Worst":
            eff = (nom["VDD"] - float(r["min"])) * 1000
    rnd = lambda v: None if v is None else round(v, 3)
    return rnd(vdd), rnd(vss), rnd(eff)


def flag(txt, clean_patterns, count_patterns=()):
    """0 if a clean message is present, else a parsed count, else empty."""
    if not txt:
        return None
    if any(re.search(p, txt) for p in clean_patterns):
        return 0
    for p in count_patterns:
        m = re.search(p, txt)
        if m:
            return int(m.group(1))
    return None


def main():
    m = {k: None for k in COLUMNS}
    p = float(E["CLK_PERIOD"])
    m.update(tag=TAG, period_ns=p, freq_mhz=round(1000.0 / p, 1), util=E["UTIL"],
             mmmc=E["MMMC"], syn_tag=E.get("SYN_TAG") or "dft_run",
             date=time.strftime("%Y-%m-%d %H:%M"))

    ts = timing_summary(os.path.join(RPT, "timing", "4_signoff", "timing_summary.rpt"))
    s = ts["SETUP"]
    if "FUNC_SETUP_VIEW" in s:
        m["setup_wns_func"], m["setup_tns_func"] = s["FUNC_SETUP_VIEW"][0], s["FUNC_SETUP_VIEW"][1]
    if "SCAN_SETUP_VIEW" in s:
        m["setup_wns_scan"] = s["SCAN_SETUP_VIEW"][0]
    hv = {v: x for v, x in ts["HOLD"].items() if v != "ALL" and x[0] is not None}
    if hv:
        worst = min(hv, key=lambda v: hv[v][0])
        m["hold_wns"], m["hold_worst_view"] = hv[worst][0], worst
        m["hold_tns"] = ts["HOLD"].get("ALL", (None, None, None))[1]
    m["drv_fep"] = ts["DRV"]

    q = read(os.path.join(SYN, "reports", "post_dft_qor.rpt"))
    # cost-group line "clk  <slack ps>  <TNS>  <#violating>" (not "clk  <period ps>")
    x = re.search(r"^clk\s+([-0-9.]+)\s+([-0-9.]+)\s+(\d+)\s*$", q, re.M)
    m["genus_slack_ns"] = round(float(x.group(1)) / 1000.0, 3) if x else None
    x = re.search(r"Leaf Instance Count\s+(\d+)", q)
    m["genus_cells"] = int(x.group(1)) if x else None
    x = re.search(r"^Cell Area\s+([0-9.]+)", q, re.M)
    m["genus_area_um2"] = float(x.group(1)) if x else None

    st = read(os.path.join(RPT, "design_stats.txt"))
    x = re.search(r"die_bbox\s+([-0-9.]+)\s+([-0-9.]+)\s+([-0-9.]+)\s+([-0-9.]+)", st)
    if x:
        b = [float(v) for v in x.groups()]
        m["die_w_um"], m["die_h_um"] = round(b[2] - b[0], 3), round(b[3] - b[1], 3)
    x = re.search(r"std_cells\s+(\d+)", st)
    m["std_cells"] = int(x.group(1)) if x else None
    x = re.search(r"std_cell_area\s+([0-9.]+)", st)
    m["std_cell_area_um2"] = float(x.group(1)) if x else None

    x = re.search(r"Density:\s*([0-9.]+)%",
                  read(os.path.join(RPT, "timing", "3_post_route", "sa_route_setup.summary.gz")))
    m["density_route_pct"] = float(x.group(1)) if x else None

    c = read(os.path.join(RPT, "timing", "1_place_opt", "congestion.rpt"))
    x = re.search(r"Overflow:.*\(([0-9.]+)% H\).*\(([0-9.]+)% V\)", c)
    if x:
        m["place_overflow_h_pct"], m["place_overflow_v_pct"] = float(x.group(1)), float(x.group(2))
    x = re.search(r"normalized max congestion hotspot area = ([0-9.]+)", c)
    m["place_max_hotspot"] = float(x.group(1)) if x else None

    log = newest(os.path.join(RUN, "logs", "06_route.log*"))
    ov = re.findall(r"Overflow after GR:\s*([0-9.]+)% H \+ ([0-9.]+)% V", read(log))
    if ov:
        m["route_overflow_h_pct"], m["route_overflow_v_pct"] = float(ov[-1][0]), float(ov[-1][1])

    m["skew_func_ns"], m["insertion_max_ns"] = skew(
        os.path.join(RPT, "clock_tree", "post_route", "skew_groups.rpt"))

    pw = read(os.path.join(RPT, "power", "sa_top_postRoute_power_func.rpt"))
    for key, lab in (("power_internal_mw", "Internal"), ("power_switching_mw", "Switching"),
                     ("power_leakage_mw", "Leakage")):
        x = re.search(r"Total %s Power:\s*([0-9.eE+-]+)" % lab, pw)
        m[key] = round(float(x.group(1)), 4) if x else None
    x = re.search(r"Total Power:\s*([0-9.eE+-]+)", pw)
    m["power_total_mw"] = round(float(x.group(1)), 4) if x else None

    rail = newest(os.path.join(RPT, "rail_analysis", "static_25c", "SA_PD_25C_avg_*"))
    if rail:
        m["ir_vdd_mv"], m["ir_vss_mv"], m["ir_eff_mv"] = ir_mv(rail)

    pv = os.path.join(RPT, "physical_verification")
    m["drc"] = flag(read(os.path.join(pv, "innovus_drc.rpt")), [r"No DRC violations were found"],
                    [r"Total Violations\s*:\s*(\d+)", r"(\d+)\s+Viols"])
    m["antenna"] = flag(read(os.path.join(pv, "process_antenna.rpt")), [r"No Violations Found"],
                        [r"Total[^\n]*?(\d+)\s+violation"])
    m["connectivity"] = flag(read(os.path.join(pv, "connectivity.rpt")), [r"Found no problems or warnings"],
                             [r"Found\s+(\d+)\s+problem"])
    m["check_place"] = flag(read(os.path.join(pv, "checkPlace.rpt")), [r"No violations found"],
                            [r"(\d+)\s+violation"])

    rt = {}
    for line in read(os.path.join(RUN, "logs", "stage_runtime.txt")).splitlines():
        f = line.split()
        if len(f) == 2:
            rt[f[0]] = int(f[1])            # last entry of a stage wins (reruns)
    m["runtime_s"] = sum(rt.values()) if rt else None

    # ---- curated copies ----
    keep = ["timing/4_signoff/timing_summary.rpt", "timing/*/*.summary.gz",
            "timing/1_place_opt/congestion.rpt", "physical_verification/*.rpt",
            "clock_tree/*/*.rpt", "routing/route_summary.rpt", "power/*.rpt",
            "power/total_power_mW.txt", "design_stats.txt"]
    dst = os.path.join(OUT, "reports")
    for pat in keep:
        for f in glob.glob(os.path.join(RPT, pat)):
            d = os.path.join(dst, os.path.relpath(f, RPT))
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copy2(f, d)
    if rail:
        for net in ("VDD", "VSS"):
            for f in glob.glob(os.path.join(rail, "Reports", net, net + ".*ir.rpt")) + \
                     glob.glob(os.path.join(rail, "Reports", net, net + ".vc.rpt")):
                d = os.path.join(dst, "rail", os.path.basename(f))
                os.makedirs(os.path.dirname(d), exist_ok=True)
                shutil.copy2(f, d)
        f = os.path.join(rail, "Reports", "EIVDB", "eivdb-summary.json")
        if os.path.isfile(f):
            shutil.copy2(f, os.path.join(dst, "rail", "eivdb-summary.json"))
    for f in glob.glob(os.path.join(SYN, "reports", "post_dft_*.rpt")) + \
             glob.glob(os.path.join(E["SDC_DIR"], "*.sdc")) + \
             [os.path.join(RUN, "logs", "stage_runtime.txt")]:
        if os.path.isfile(f):
            sub = "sdc" if f.endswith(".sdc") else ("synthesis" if "post_dft_" in f else "")
            d = os.path.join(OUT, sub, os.path.basename(f))
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copy2(f, d)

    detail = dict(m)
    detail["hold_views"] = {v: x[0] for v, x in ts["HOLD"].items()}
    detail["setup_views"] = {v: x[0] for v, x in ts["SETUP"].items()}
    detail["stage_runtime_s"] = rt
    detail["pd_run_dir"], detail["syn_run_dir"] = RUN, SYN
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "metrics.json"), "w") as f:
        json.dump(detail, f, indent=2, sort_keys=True)

    rows = []
    if os.path.isfile(CSV):
        with open(CSV) as f:
            rows = [r for r in csv.DictReader(f) if r.get("tag") != TAG]
    rows.append({k: ("" if m[k] is None else m[k]) for k in COLUMNS})
    with open(CSV, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)

    missing = [k for k in COLUMNS if m[k] is None]
    print("METRICS %s: setup_func %s hold %s (%s) power %s mW IR %s mV -> %s" % (
        TAG, m["setup_wns_func"], m["hold_wns"], m["hold_worst_view"],
        m["power_total_mw"], m["ir_vdd_mv"], CSV))
    if missing:
        print("METRICS not found: " + " ".join(missing))


if __name__ == "__main__":
    main()
