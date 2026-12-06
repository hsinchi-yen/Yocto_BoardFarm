"""Turn the DUT's idle counter samples into the handful of numbers worth judging.

The sampler on the board writes raw counters and nothing else, so all of the
arithmetic lives here: deltas, rates, and least-squares slopes.  Doing it on the
host means a mistake in the maths costs a re-parse rather than another idle
window, which is minutes of wall clock that cannot be shortened.

Two things guided what is computed.

Rates come from the first and last sample of a window, never from a single
reading, because /proc counters are monotonic totals - an absolute value says
only how long the board has been up.

Growth comes from a least-squares fit over every sample rather than from
subtracting the first reading from the last.  MemAvailable swings by a few
megabytes as page cache comes and goes, so two endpoints can show any slope you
like; a fit over thirty-odd points does not care.  The fit's r squared is
reported alongside, so a flat-but-noisy trace is not mistaken for a trend.
"""
import base64
import hashlib
import re

# /proc/meminfo fields, in the order the sampler's awk emits them.
MEM_FIELDS = ("memavailable", "slab", "sunreclaim", "kernelstack",
              "pagetables", "committed_as", "vmallocused")

# CPU jiffy columns from /proc/stat.
CPU_FIELDS = ("user", "nice", "system", "idle", "iowait", "irq", "softirq", "steal")

_ROW = re.compile(r"^\s*(\d+\.\d+),")


def _sampler_bytes(path):
    """The sampler exactly as the DUT must receive it.

    Read as bytes and normalised to LF, because the repository is edited from
    Windows and a stray CR would both break the shell on the DUT and change the
    checksum, which would then look like a corrupted transfer rather than a line
    ending.
    """
    return open(path, "rb").read().replace(b"\r\n", b"\n")


def sampler_md5(path):
    """Checksum of the sampler as the DUT will hold it.

    Computed here rather than stored as a constant beside the script. A constant
    has to be updated by hand every time the script changes, and nothing checks
    that it was - so the one case it exists to catch, a corrupted transfer, is
    indistinguishable from someone forgetting to update it.
    """
    return hashlib.md5(_sampler_bytes(path)).hexdigest()


def sampler_chunks(path, chunk_size=300):
    """The sampler as base64, split small enough to survive the console.

    Two limits shape the chunk size. A single console command longer than roughly
    800 characters never returns on this tty, and writing towards the DUT is the
    unreliable direction - the console echoes every character, so a long burst has
    the UART doing double work. 300 leaves room under both.
    """
    blob = base64.b64encode(_sampler_bytes(path)).decode()
    size = int(chunk_size)
    return [blob[i:i + size] for i in range(0, len(blob), size)]


def _fit(xs, ys):
    """Least-squares slope of ys against xs, with r squared.

    Returns (slope_per_x, r2).  A window with fewer than three points or no
    spread in x has no meaningful trend, so the slope is reported as zero
    rather than raising - the caller's threshold then simply passes.
    """
    n = len(xs)
    if n < 3:
        return 0.0, 0.0
    mx = sum(xs) / n
    my = sum(ys) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    if sxx == 0:
        return 0.0, 0.0
    sxy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    slope = sxy / sxx
    syy = sum((y - my) ** 2 for y in ys)
    r2 = (sxy * sxy) / (sxx * syy) if syy > 0 else 0.0
    return slope, r2


def parse_idle_samples(raw):
    """Pull the sample rows out of whatever the serial console handed back.

    The console echo, the shell prompt and the sampler's own done-marker are all
    mixed into that text, so rows are recognised by shape - an uptime float
    followed by a comma - rather than by position.
    """
    rows = []
    for line in raw.splitlines():
        line = line.strip()
        if not _ROW.match(line):
            continue
        parts = line.split(",")
        if len(parts) < 11:
            continue
        try:
            cpu = [int(v) for v in parts[1].split(":") if v != ""]
            mem = [int(v) for v in parts[2].split(":") if v != ""]
            if len(cpu) < 8 or len(mem) < len(MEM_FIELDS):
                continue
            row = {
                "t": float(parts[0]),
                "cpu": dict(zip(CPU_FIELDS, cpu)),
                "temp_c": int(parts[3]) / 1000.0,
                "irq": int(parts[4]),
                "ctx": int(parts[5]),
                "freq_khz": int(parts[6]),
                "sectors_written": int(parts[7]),
                "rx_packets": int(parts[8]),
                "processes": int(parts[9]),
                "fds": int(parts[10]),
            }
            row.update(dict(zip(MEM_FIELDS, mem)))
            rows.append(row)
        except (ValueError, IndexError):
            continue
    return rows


def summarise_idle(raw):
    """Reduce a window of samples to the values the test asserts on."""
    rows = parse_idle_samples(raw)
    if len(rows) < 3:
        raise AssertionError(
            f"Idle sampler returned {len(rows)} usable samples; need at least 3. "
            "The sampler probably did not start, or the window was cut short.")

    first, last = rows[0], rows[-1]
    span = last["t"] - first["t"]
    if span <= 0:
        raise AssertionError("Idle samples carry no elapsed time")

    dc = {k: last["cpu"][k] - first["cpu"][k] for k in CPU_FIELDS}
    jiffies = sum(dc.values())
    idle_pct = 100.0 * dc["idle"] / jiffies if jiffies else 0.0

    ts = [r["t"] for r in rows]
    out = {
        "samples": len(rows),
        "span_s": round(span, 1),
        "idle_pct": round(idle_pct, 2),
        "busy_pct": round(100.0 - idle_pct, 2),
        "irq_per_s": round((last["irq"] - first["irq"]) / span, 1),
        "ctx_per_s": round((last["ctx"] - first["ctx"]) / span, 1),
        "temp_start_c": round(first["temp_c"], 1),
        "temp_end_c": round(last["temp_c"], 1),
        "temp_rise_c": round(last["temp_c"] - first["temp_c"], 1),
        "temp_max_c": round(max(r["temp_c"] for r in rows), 1),
        "written_kb": round((last["sectors_written"] - first["sectors_written"]) * 512 / 1024.0, 1),
        "rx_per_s": round((last["rx_packets"] - first["rx_packets"]) / span, 1),
        "freq_min_mhz": min(r["freq_khz"] for r in rows) // 1000,
        "freq_max_mhz": max(r["freq_khz"] for r in rows) // 1000,
        "proc_start": first["processes"],
        "proc_growth": last["processes"] - first["processes"],
        "fd_start": first["fds"],
        "fd_growth": last["fds"] - first["fds"],
    }

    # Growth trends, in kB per minute so the numbers read at human scale.
    for field in MEM_FIELDS:
        slope, r2 = _fit(ts, [r[field] for r in rows])
        out[f"{field}_slope_kb_min"] = round(slope * 60.0, 1)
        out[f"{field}_r2"] = round(r2, 3)
        out[f"{field}_start"] = first[field]
        out[f"{field}_end"] = last[field]
    return out


def format_idle_summary(s):
    """One block of text for the Robot log - the whole window at a glance."""
    L = [
        f"idle window      {s['span_s']:.0f} s over {s['samples']} samples",
        f"cpu idle         {s['idle_pct']:.2f} %   (busy {s['busy_pct']:.2f} %)",
        f"interrupts       {s['irq_per_s']:.0f}/s      context switches {s['ctx_per_s']:.0f}/s",
        f"temperature      {s['temp_start_c']:.1f} -> {s['temp_end_c']:.1f} C "
        f"(peak {s['temp_max_c']:.1f}, rise {s['temp_rise_c']:+.1f})",
        f"cpu frequency    {s['freq_min_mhz']} - {s['freq_max_mhz']} MHz",
        f"eMMC written     {s['written_kb']:.1f} kB",
        f"eth0 received    {s['rx_per_s']:.1f} pkt/s",
        f"processes        {s['proc_start']} ({s['proc_growth']:+d})   "
        f"open fds {s['fd_start']} ({s['fd_growth']:+d})",
        "",
        "memory trend (least squares over the window)",
        f"  {'field':<14}{'start kB':>10}{'end kB':>10}{'kB/min':>10}{'r2':>8}",
    ]
    for f in MEM_FIELDS:
        L.append(f"  {f:<14}{s[f + '_start']:>10}{s[f + '_end']:>10}"
                 f"{s[f + '_slope_kb_min']:>10.1f}{s[f + '_r2']:>8.3f}")
    return "\n".join(L)


def irq_rates(raw_t0, raw_t1, span_s):
    """Per-interrupt rates over the window, busiest first.

    /proc/interrupts has one column per CPU and a trailing description, so the
    counts are summed across CPUs and the first field is used as the label.
    """
    def snapshot(raw):
        out = {}
        for line in raw.splitlines():
            parts = line.split()
            if len(parts) < 2 or not parts[0].endswith(":"):
                continue
            total = 0
            for p in parts[1:]:
                if p.isdigit():
                    total += int(p)
                else:
                    break
            # The number alone is not actionable - "44 fired 1700/s" says nothing,
            # "44 pca9450-irq" names the PMIC. The device sits in the last column.
            num = parts[0].rstrip(":")
            label = f"{num} {parts[-1]}" if len(parts) > 2 else num
            out[label] = total
        return out

    a, b = snapshot(raw_t0), snapshot(raw_t1)
    if span_s <= 0:
        return []
    rates = [(k, (b[k] - a[k]) / span_s) for k in b if k in a and b[k] > a[k]]
    return sorted(rates, key=lambda kv: kv[1], reverse=True)


def _parse_pairs(spec):
    """"name=limit,name=limit" -> {name: float}. Blank spec means no policy."""
    out = {}
    for item in str(spec or "").split(","):
        item = item.strip()
        if not item or "=" not in item:
            continue
        name, _, limit = item.partition("=")
        try:
            out[name.strip()] = float(limit)
        except ValueError:
            continue
    return out


def _parse_names(spec):
    """"a,b" -> ["a", "b"]. Blank means nothing is waived."""
    return [s.strip() for s in str(spec or "").split(",") if s.strip()]


def quiet_device_report(rates, spec, waived_spec):
    """Check the devices that are supposed to be silent at rest.

    A single global interrupt ceiling cannot express the thing worth asserting.
    On this board arch_timer runs at ~2200/s and is entirely correct, while the
    PMIC runs at ~1700/s and is entirely wrong; no one number separates them.
    What separates them is knowing what each device is for - which is per-device
    knowledge, so the policy is a per-device list.

    The limits therefore come from what a device should be doing when nothing is
    happening, not from what this board happens to do today. A PMIC with nothing
    to report should not interrupt at all.

    `rates` is the list irq_rates() returns, whose labels look like
    "44 pca9450-irq"; a device is matched on the name part, so the IRQ number
    changing between kernels does not silently disable a check.
    """
    limits = _parse_pairs(spec)
    waived = set(_parse_names(waived_spec))
    seen = {}
    for label, per_sec in rates:
        name = label.split(None, 1)[-1]
        # Keep the highest rate seen for a device name, in case a kernel ever
        # splits one device across several lines.
        if name not in seen or per_sec > seen[name]:
            seen[name] = per_sec

    report = []
    for name, limit in sorted(limits.items()):
        rate = seen.get(name)
        report.append({
            "device": name,
            "rate": round(rate, 1) if rate is not None else None,
            "limit": limit,
            "present": rate is not None,
            "over": rate is not None and rate > limit,
            "waived": name in waived,
        })
    return report


def quiet_device_failures(report):
    """The entries that are over their limit and not waived."""
    return [f"{r['device']} at {r['rate']}/s (limit {r['limit']:.0f}/s)"
            for r in report if r["over"] and not r["waived"]]


def format_quiet_device_table(report):
    """The idle interrupt policy and how this run measured against it."""
    out = ["", "devices required to be quiet at idle",
           f"  {'device':<18}{'rate/s':>9}{'limit':>8}  verdict"]
    for r in report:
        if not r["present"]:
            verdict = "not present in /proc/interrupts"
            rate = "-"
        elif not r["over"]:
            verdict = "ok"
            rate = f"{r['rate']:.1f}"
        elif r["waived"]:
            verdict = "OVER LIMIT - waived, known defect"
            rate = f"{r['rate']:.1f}"
        else:
            verdict = "OVER LIMIT"
            rate = f"{r['rate']:.1f}"
        out.append(f"  {r['device']:<18}{rate:>9}{r['limit']:>8.0f}  {verdict}")
    waived = [r["device"] for r in report if r["over"] and r["waived"]]
    if waived:
        out.append(f"  waived this run: {', '.join(waived)} - "
                   "remove the waiver once fixed and this becomes a failure")
    return "\n".join(out)


def slab_growth(raw_t0, raw_t1, top=8):
    """Named slab caches that grew, largest first, in kB.

    This is what turns "something is leaking" into "the dentry cache is
    leaking" - without a name, a slab trend is not actionable.
    """
    def snapshot(raw):
        out = {}
        for line in raw.splitlines():
            parts = line.split()
            if len(parts) == 2 and parts[1].lstrip("-").isdigit():
                out[parts[0]] = int(parts[1])
        return out

    a, b = snapshot(raw_t0), snapshot(raw_t1)
    grew = [(k, (b[k] - a[k]) / 1024.0) for k in b if k in a and b[k] > a[k]]
    return sorted(grew, key=lambda kv: kv[1], reverse=True)[:top]
