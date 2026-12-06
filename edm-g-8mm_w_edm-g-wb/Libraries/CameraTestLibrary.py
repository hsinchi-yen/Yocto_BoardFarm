"""Judge what a camera capture actually produced, rather than that it ran.

The camera test used to assert one thing: that the console output contained no
word "error". A camera delivering a blank frame, or silently falling back to a
different size than the one asked for, passed that check. These helpers exist to
replace it with questions that have real answers - is this a JPEG, how big is the
picture inside it, and is there anything in it.

Dimensions are read out of the JPEG itself rather than trusted from the pipeline
that wrote it, because a resolution that was requested and a resolution that was
delivered are exactly the two things worth telling apart.
"""
import os
import re
import struct

# Start-of-frame markers carry the image dimensions. C4, C8 and CC are Huffman
# table, JPEG extension and arithmetic coding definitions, not frame headers.
_SOF_MARKERS = {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
                0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}


def jpeg_dimensions(path):
    """Width and height as recorded in the file's own frame header.

    Returns (0, 0) rather than raising when the file is not a JPEG or is
    truncated, so a caller can report the whole picture - size, magic, and
    dimensions - instead of failing on the first thing that is wrong.
    """
    try:
        with open(path, "rb") as fh:
            data = fh.read()
    except OSError:
        return 0, 0
    if len(data) < 4 or data[0:2] != b"\xff\xd8":
        return 0, 0
    i = 2
    end = len(data)
    while i < end - 9:
        if data[i] != 0xFF:
            i += 1
            continue
        marker = data[i + 1]
        if marker in _SOF_MARKERS:
            height, width = struct.unpack(">HH", data[i + 5:i + 9])
            return width, height
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        if i + 4 > end:
            break
        seg = struct.unpack(">H", data[i + 2:i + 4])[0]
        if seg < 2:
            break
        i += 2 + seg
    return 0, 0


def check_capture(path, expect_w, expect_h, min_bytes=4096):
    """Everything worth knowing about one captured frame, as a dict.

    A size floor is a crude but effective blank-frame detector: a uniformly dark
    or empty image compresses to almost nothing, while any real scene carries
    detail. It is deliberately generous - this is meant to catch a camera that
    produced nothing, not to grade image quality.
    """
    expect_w, expect_h = int(expect_w), int(expect_h)
    size = os.path.getsize(path) if os.path.exists(path) else 0
    width, height = jpeg_dimensions(path)
    problems = []
    if size == 0:
        problems.append("no file was written")
    elif size < int(min_bytes):
        problems.append(f"only {size} bytes, below the {min_bytes} floor - "
                        "a blank frame compresses to about this")
    if size and (width, height) == (0, 0):
        problems.append("not a readable JPEG")
    elif width and (width, height) != (expect_w, expect_h):
        problems.append(f"delivered {width}x{height} after asking for "
                        f"{expect_w}x{expect_h}")
    return {
        "requested": f"{expect_w}x{expect_h}",
        "delivered": f"{width}x{height}" if width else "-",
        "bytes": size,
        "ok": not problems,
        "problem": "; ".join(problems),
        "file": os.path.basename(path),
    }


def add_display_result(row, gst_rc, frames, expected, fps):
    """Fold the display-path result into a capture row.

    Capturing to a file and putting frames on the screen are different paths:
    a JPEG proves the sensor and the ISI work, and says nothing about whether
    the compositor will accept camera buffers. gst reports how many frames the
    sink actually showed, so this is a count rather than a guess - which is what
    the old check lacked, having only grepped the console for the word "error".

    A shortfall is allowed: the pipeline is stopped by a buffer count, and the
    last frame or two can be in flight when it tears down.
    """
    frames = int(frames or 0)
    expected = int(expected)
    row = dict(row)
    row["displayed"] = frames
    row["fps"] = float(fps) if fps else 0.0
    problems = [row["problem"]] if row.get("problem") else []
    if str(gst_rc) != "0":
        problems.append(f"display pipeline failed (gst rc={gst_rc})")
    elif frames < expected * 0.9:
        problems.append(f"display showed only {frames} of {expected} frames")
    row["problem"] = "; ".join(p for p in problems if p)
    row["ok"] = not row["problem"]
    return row


def format_capture_table(rows, title=""):
    """One block of text for the Robot log, whether it passed or not.

    Printed every run rather than only on failure: these numbers are what a
    future image gets compared against, and a passing run that is quietly
    drifting is only visible if the passing runs were recorded too.
    """
    out = []
    if title:
        out.append(title)
    out.append(f"  {'requested':<11}{'delivered':<11}{'bytes':>9}"
               f"{'shown':>7}{'fps':>7}  result")
    for r in rows:
        verdict = "ok" if r["ok"] else r["problem"]
        shown = r.get("displayed", "-")
        fps = f"{r['fps']:.1f}" if r.get("fps") else "-"
        out.append(f"  {r['requested']:<11}{r['delivered']:<11}{r['bytes']:>9}"
                   f"{shown:>7}{fps:>7}  {verdict}")
    good = sum(1 for r in rows if r["ok"])
    out.append(f"  {good}/{len(rows)} captures verified")
    return "\n".join(out)


def failed_captures(rows):
    """The rows that did not pass, for the assertion message."""
    return [f"{r['requested']}: {r['problem']}" for r in rows if not r["ok"]]


_ENTITY = re.compile(r"^- entity \d+: (.+?) \(\d+ pads?\b")
_DEVNODE = re.compile(r"^device node name (/dev/\S+)")
_PAD = re.compile(r"^pad(\d+): (SINK|SOURCE)")
_LINK = re.compile(r'^(<-|->) "([^"]+)":(\d+) \[([^\]]*)\]')
_FMT = re.compile(r"\bfmt:([A-Z0-9_]+)/\d+x\d+")


def _media_entities(topology):
    """media-ctl -p text as {entity: {"node": devnode, "pads": {n: pad}}}.

    Only what a walk from the sensor needs is kept: each pad's direction, its
    current media bus code and its links. Lines outside an entity block - the
    echoed command, the media device header, kernel messages the console
    interleaves - match none of the patterns and are skipped.
    """
    entities, entity, pad = {}, None, None
    for line in topology.splitlines():
        line = line.strip()
        m = _ENTITY.match(line)
        if m:
            entity = entities.setdefault(m.group(1), {"node": "", "pads": {}})
            pad = None
            continue
        if entity is None:
            continue
        m = _DEVNODE.match(line)
        if m:
            entity["node"] = m.group(1)
            continue
        m = _PAD.match(line)
        if m:
            pad = entity["pads"].setdefault(
                int(m.group(1)), {"dir": m.group(2), "code": "", "links": []})
            continue
        if pad is None:
            continue
        m = _LINK.match(line)
        if m:
            if m.group(1) == "->" and "ENABLED" in m.group(4).split(","):
                pad["links"].append((m.group(2), int(m.group(3))))
            continue
        m = _FMT.search(line)
        if m and not pad["code"]:
            pad["code"] = m.group(1)
    return entities


def _enabled_source(entity):
    """(pad number, pad) of the first source pad with an enabled link out."""
    for number, pad in sorted(entity["pads"].items()):
        if pad["dir"] == "SOURCE" and pad["links"]:
            return number, pad
    return None, None


def media_pipeline_formats(topology, sensor_addr, node, width, height):
    """The media-ctl -V argument that puts one frame size on every pad from the
    sensor at I2C address sensor_addr (e.g. 1-0048) to the capture node, or ""
    when no enabled path joins the two.

    A media-controller centric capture driver does not pass the video node's
    format upstream; stream start checks each link and fails when the two ends
    differ. So the sensor's source pad gets the size, keeping the bus code it
    already reports, and each entity downstream gets that same code and size on
    the sink pad the path enters - every bridge on this path (MIPI CSI-2
    receiver, CSI) propagates its sink format to its source pad. The walk ends
    at /dev/<node>; ending anywhere else means this is not the right path.
    """
    entities = _media_entities(topology)
    sensor = next((name for name in entities
                   if name.endswith(" " + sensor_addr)), None)
    if sensor is None:
        return ""
    number, pad = _enabled_source(entities[sensor])
    if pad is None or not pad["code"]:
        return ""
    size = f"{pad['code']}/{int(width)}x{int(height)}"
    settings = [f'"{sensor}":{number}[fmt:{size}]']
    for _ in range(len(entities)):
        name, number = pad["links"][0]
        entity = entities.get(name)
        if entity is None:
            return ""
        if entity["node"].startswith("/dev/video"):
            return ", ".join(settings) if entity["node"] == f"/dev/{node}" else ""
        settings.append(f'"{name}":{number}[fmt:{size}]')
        number, pad = _enabled_source(entity)
        if pad is None:
            return ""
    return ""
