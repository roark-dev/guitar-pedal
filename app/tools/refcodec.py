#!/usr/bin/env python3
"""Reference implementation of the BTPedal v1 (revised) line protocol, in Python.

Why this exists: the Swift package cannot be compiled in the authoring environment, so
the parsing rules, the command serializer, the line assembler, the simulated pedal and
the graph validator are mirrored here (with `LineParser.swift`, `Command.swift`,
`LineAssembler.swift`, `MockPedal.swift`, `GraphValidator.swift`) and *executed*. It also
generates `app/vectors.draft.json` + `primitives.json` and validates any vectors file.

Usage:
  refcodec.py --emit <out.json> [--prims <primitives.json>]   write the draft vectors
  refcodec.py --check <vectors.json> [--lenient-err]          validate a vectors file
  refcodec.py --selftest                                       built-in unit checks
"""
from __future__ import annotations

import base64
import json
import re
import sys
import zlib
from dataclasses import dataclass, field

MAX_LINE_BYTES = 64
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,16}$")
NODE_ID_RE = re.compile(r"^[A-Za-z0-9_]{1,12}$")
KNOB_RANGE = range(1, 5)
TEMPO_RANGE = range(100, 2001)
CUSTOM_IDS = range(100, 116)
CHUNK = 48
MODES = ("BYPASS_TAP", "AB")
MAX_NODES, MAX_CONNECTIONS, MAX_PARAMS = 12, 24, 6

# --------------------------------------------------------------------------- helpers


def _int(tok: str):
    """Swift's Int(String): optional sign, decimal digits, nothing else."""
    if re.fullmatch(r"[+-]?[0-9]+", tok):
        return int(tok)
    return None


def _flag(tok: str):
    return {"0": 0, "1": 1}.get(tok)


def _slot(tok: str):
    v = _int(tok)
    return v if v in (0, 1) else None


def _mapping(tok: str):
    """'-' -> '-', 'slot:param' -> 'slot:param' normalised, else None."""
    if tok == "-":
        return "-"
    parts = tok.split(":")
    if len(parts) != 2:
        return None
    s, p = _slot(parts[0]), _int(parts[1])
    if s is None or p is None or p < 0:
        return None
    return f"{s}:{p}"


def _map(parts):
    out = []
    for p in parts:
        m = _mapping(p)
        if m is None:
            return None
        out.append(m)
    return out


def fmt_num(v) -> str:
    """Mirror of PrimParamSpec.format."""
    if float(v) == int(float(v)) and abs(v) < 1e9:
        return str(int(v))
    return f"{float(v):.4f}".rstrip("0").rstrip(".")


def _num(tok: str):
    try:
        return float(tok)
    except ValueError:
        return None


# --------------------------------------------------------------------------- parser


def parse_line(raw: str) -> dict:
    """Return the vectors' `parsed` object for one line. Mirrors LineParser.swift."""
    line = raw.rstrip("\r\n")
    tokens = [t for t in line.split(" ") if t]
    if not tokens:
        return {"kind": "malformed"}
    kw, args = tokens[0], tokens[1:]
    bad = {"kind": "malformed"}

    if kw == "EV":
        if not args:
            return bad
        kind, rest = args[0], args[1:]
        if kind == "FX":
            if len(rest) != 2 or (s := _slot(rest[0])) is None or (v := _int(rest[1])) is None or v < 0:
                return bad
            return {"kind": "ev_fx", "slot": s, "id": v}
        if kind == "ON":
            if len(rest) != 2 or (s := _slot(rest[0])) is None or (f := _flag(rest[1])) is None:
                return bad
            return {"kind": "ev_on", "slot": s, "on": f}
        if kind == "BYP":
            if len(rest) != 1 or (f := _flag(rest[0])) is None:
                return bad
            return {"kind": "ev_byp", "on": f}
        if kind == "SWMODE":
            if len(rest) != 1 or rest[0] not in MODES:
                return bad
            return {"kind": "ev_swmode", "mode": rest[0]}
        if kind == "MAP":
            if len(rest) != 2 or (k := _int(rest[0])) is None or k not in KNOB_RANGE:
                return bad
            m = _mapping(rest[1])
            if m is None:
                return bad
            return {"kind": "ev_map", "knob": k, "map": m}
        if kind == "TAP":
            if len(rest) != 1 or (v := _int(rest[0])) is None or v < 0:
                return bad
            return {"kind": "ev_tap", "tempo_ms": v}
        if kind == "KNOB":
            if len(rest) != 2:
                return bad
            k, v = _int(rest[0]), _int(rest[1])
            if k is None or v is None or k not in KNOB_RANGE or v < 0:
                return bad
            return {"kind": "ev_knob", "knob": k, "value": v}
        if kind == "LINK":
            if len(rest) != 1 or (f := _flag(rest[0])) is None:
                return bad
            return {"kind": "ev_link", "up": f}
        return {"kind": "ev_unknown", "event": kind, "args": rest}

    if kw == "PONG":
        return {"kind": "pong"} if not args else bad
    if kw == "VER":
        if len(args) % 2:
            return bad
        boards = []
        for i in range(0, len(args), 2):
            if not NAME_RE.match(args[i]):
                return bad
            boards.append({"board": args[i], "semver": args[i + 1]})
        return {"kind": "ver", "boards": boards}
    if kw == "FXL":
        if len(args) not in (4, 5):
            return bad
        i, n, t = _int(args[0]), _int(args[2]), _flag(args[3])
        if i is None or i < 0 or n is None or n < 0 or t is None or not NAME_RE.match(args[1]):
            return bad
        d = {"kind": "fxl", "id": i, "name": args[1], "nparams": n, "uses_tempo": t}
        if len(args) == 5:
            c = _flag(args[4])
            if c is None:
                return bad
            d["custom"] = c
        return d
    if kw == "PRM":
        if len(args) not in (2, 3):
            return bad
        i = _int(args[0])
        if i is None or i < 0 or not NAME_RE.match(args[1]):
            return bad
        unit = args[2] if len(args) == 3 else ""
        if len(args) == 3 and not NAME_RE.match(unit):
            return bad
        return {"kind": "prm", "idx": i, "name": args[1], "unit": unit}
    if kw == "END":
        return {"kind": "end"} if not args else bad
    if kw == "OK":
        return {"kind": "ok", "args": args}
    if kw == "FX":
        if len(args) != 2:
            return bad
        a, b = _int(args[0]), _int(args[1])
        if a is None or a < 0 or b is None or b < 0:
            return bad
        return {"kind": "fx", "a": a, "b": b}
    if kw == "MAPS":
        if len(args) not in (3, 4) or (m := _map(args)) is None:
            return bad
        return {"kind": "maps", "map": m}
    if kw == "ST":
        if len(args) not in (10, 11):
            return bad
        fxa, ona, fxb, onb, byp = _int(args[0]), _flag(args[1]), _int(args[2]), _flag(args[3]), _flag(args[4])
        if fxa is None or fxa < 0 or fxb is None or fxb < 0 or ona is None or onb is None or byp is None:
            return bad
        if args[5] not in MODES:
            return bad
        tempo = _int(args[6])
        if tempo is None or tempo < 0:
            return bad
        m = _map(args[7:])
        if m is None:
            return bad
        return {"kind": "st", "fx_a": fxa, "on_a": ona, "fx_b": fxb, "on_b": onb, "bypass": byp,
                "swmode": args[5], "tempo_ms": tempo, "map": m}
    if kw == "KN":
        if len(args) not in (3, 4, 5):
            return bad
        vals = []
        for a in args:
            v = _int(a)
            if v is None or v < 0:
                return bad
            vals.append(v)
        return {"kind": "kn", "values": vals}
    if kw == "SWMODE":
        if len(args) != 1 or args[0] not in MODES:
            return bad
        return {"kind": "swmode", "mode": args[0]}
    if kw == "ESP":
        if len(args) != 2 or (r := _int(args[1])) is None:
            return bad
        return {"kind": "esp", "semver": args[0], "rssi": r}
    if kw == "PRIM":
        if len(args) < 2 or not NAME_RE.match(args[0]) or (c := _int(args[1])) is None or c < 0:
            return bad
        ports, params = [], []
        for tok in args[2:]:
            parts = tok.split(":")
            if len(parts) == 2 and parts[0] and parts[1] in ("ai", "ao", "ci", "co"):
                ports.append(tok)
            elif len(parts) == 3 and parts[0] and parts[1] == "enum" and parts[2]:
                params.append(tok)
            elif len(parts) == 4 and parts[0] and _num(parts[2]) is not None and _num(parts[3]) is not None:
                params.append(tok)
            else:
                return bad
        return {"kind": "prim", "type": args[0], "cost": c, "ports": ports, "params": params}
    if kw == "BUDGET":
        if len(args) != 1 or (u := _int(args[0])) is None or u < 0:
            return bad
        return {"kind": "budget", "units": u}
    if kw == "GRAPH":
        if len(args) != 3:
            return bad
        i, b = _int(args[0]), _int(args[1])
        if i is None or i < 0 or b is None or b < 0 or not re.fullmatch(r"[0-9A-Fa-f]{1,8}", args[2]):
            return bad
        return {"kind": "graph", "id": i, "bytes": b, "crc32": args[2]}
    if kw == "ERR":
        if not args:
            return bad
        return {"kind": "err", "code": args[0], "text": " ".join(args[1:])}
    return {"kind": "unknown", "keyword": kw, "args": args}


# --------------------------------------------------------------------------- assembler


class LineAssembler:
    """Mirrors LineAssembler.swift."""

    def __init__(self, max_buffered=512):
        self.buf = bytearray()
        self.max_buffered = max_buffered
        self.overlong = 0
        self.overflow = 0

    def feed(self, data: bytes):
        lines = []
        for b in data:
            if b == 0x0A:
                s = bytes(self.buf)
                while s.endswith(b"\r"):
                    s = s[:-1]
                if len(s) + 1 > MAX_LINE_BYTES:
                    self.overlong += 1
                if s:
                    lines.append(s.decode("utf-8", errors="replace"))
                self.buf.clear()
            else:
                self.buf.append(b)
                if len(self.buf) > self.max_buffered:
                    self.buf.clear()
                    self.overflow += 1
        return lines


# --------------------------------------------------------------------------- commands


def serialize_command(cmd: dict):
    """Wire text for a command object, or None if the app must refuse it. Mirrors Command.encoded()."""
    k = cmd["kind"]
    simple = {"ping": "PING", "ver": "VER?", "fxlist": "FXLIST", "fxq": "FX?", "swmodeq": "SWMODE?",
              "mapq": "MAP?", "state": "STATE?", "knobs": "KNOBS?", "esp": "ESP?", "prims": "PRIMS",
              "abort": "UPLOAD ABORT"}
    if k in simple:
        line = simple[k]
    elif k == "params":
        if cmd["fx"] < 0:
            return None
        line = f"PARAMS {cmd['fx']}"
    elif k == "fx":
        if cmd["fx"] < 0 or cmd["slot"] not in (0, 1):
            return None
        line = f"FX {cmd['slot']} {cmd['fx']}"
    elif k == "on":
        if cmd["slot"] not in (0, 1):
            return None
        line = f"ON {cmd['slot']} {1 if cmd['on'] else 0}"
    elif k == "byp":
        line = f"BYP {1 if cmd['on'] else 0}"
    elif k == "swmode":
        if cmd["mode"] not in MODES:
            return None
        line = f"SWMODE {cmd['mode']}"
    elif k == "tempo":
        if cmd["ms"] not in TEMPO_RANGE:
            return None
        line = f"TEMPO {cmd['ms']}"
    elif k == "map":
        if cmd["knob"] not in KNOB_RANGE or cmd["slot"] not in (0, 1) or cmd["param"] < 0:
            return None
        line = f"MAP {cmd['knob']} {cmd['slot']} {cmd['param']}"
    elif k == "unmap":
        if cmd["knob"] not in KNOB_RANGE:
            return None
        line = f"MAP {cmd['knob']} -"
    elif k == "upload":
        if cmd["id"] not in CUSTOM_IDS or not NAME_RE.match(cmd["name"]) or cmd["bytes"] <= 0:
            return None
        line = f"UPLOAD {cmd['id']} {cmd['name']} {cmd['bytes']}"
    elif k == "data":
        c = cmd["chunk"]
        if not c or len(c) > CHUNK or not re.fullmatch(r"[A-Za-z0-9+/=]+", c):
            return None
        line = f"DATA {c}"
    elif k == "commit":
        line = f"COMMIT {int(cmd['crc'], 16):08x}"
    elif k in ("del", "graphq"):
        if cmd["id"] not in CUSTOM_IDS:
            return None
        line = ("DEL " if k == "del" else "GRAPH? ") + str(cmd["id"])
    elif k == "raw":
        text = cmd["text"]
        if not text or "\n" in text or "\r" in text or not all(0x20 <= ord(c) < 0x7F for c in text):
            return None
        line = text
    else:
        raise ValueError(k)
    wire = (line + "\n").encode()
    if len(wire) > MAX_LINE_BYTES:
        return None
    return wire.decode()


# --------------------------------------------------------------------------- catalogue

def _ai(n): return {"name": n, "kind": "audio", "direction": "in"}
def _ao(n): return {"name": n, "kind": "audio", "direction": "out"}
def _ci(n): return {"name": n, "kind": "control", "direction": "in"}
def _co(n): return {"name": n, "kind": "control", "direction": "out"}
def _np(n, unit, lo, hi): return {"name": n, "unit": unit, "min": lo, "max": hi}
def _ep(n, opts): return {"name": n, "unit": "enum", "options": opts}


CATALOGUE = {
    "budget": 60,
    "primitives": [
        {"type": "gain", "cost": 1, "ports": [_ai("in"), _ao("out"), _ci("mod")], "params": [_np("gain", "-", 0, 4)]},
        {"type": "mix2", "cost": 1, "ports": [_ai("a"), _ai("b"), _ao("out"), _ci("mod")], "params": [_np("mix", "-", 0, 1)]},
        {"type": "delay", "cost": 6, "ports": [_ai("in"), _ao("out"), _ci("mod")],
         "params": [_np("time_ms", "ms", 1, 2000), _np("feedback", "-", 0, 0.98), _np("tone", "-", 0, 1)]},
        {"type": "moddelay", "cost": 8, "ports": [_ai("in"), _ao("out"), _ci("mod")],
         "params": [_np("base_ms", "ms", 0.5, 50), _np("depth_ms", "ms", 0, 20), _np("feedback", "-", -0.9, 0.9)]},
        {"type": "lfo", "cost": 1, "ports": [_co("out")],
         "params": [_np("rate_hz", "Hz", 0.05, 20), _ep("shape", ["sine", "tri", "square", "saw", "ramp", "random"]), _np("phase", "-", 0, 1)]},
        {"type": "env", "cost": 2, "ports": [_ai("in"), _co("out")],
         "params": [_np("attack_ms", "ms", 0.1, 500), _np("release_ms", "ms", 1, 2000), _np("gain", "-", 0, 10)]},
        {"type": "filter", "cost": 3, "ports": [_ai("in"), _ao("out"), _ci("mod")],
         "params": [_ep("type", ["lp", "hp", "bp", "notch"]), _np("cutoff_hz", "Hz", 20, 20000), _np("q", "-", 0.3, 10)]},
        {"type": "shaper", "cost": 6, "ports": [_ai("in"), _ao("out")],
         "params": [_np("drive", "-", 1, 50), _ep("type", ["soft", "hard", "tube", "fold"]), _np("bias", "-", -0.5, 0.5)]},
        {"type": "tone", "cost": 2, "ports": [_ai("in"), _ao("out")], "params": [_np("bass", "dB", -12, 12), _np("treble", "dB", -12, 12)]},
        {"type": "reverb", "cost": 25, "ports": [_ai("in"), _ao("out")],
         "params": [_np("size", "-", 0, 1), _np("damp", "-", 0, 1), _np("predelay_ms", "ms", 0, 100)]},
        {"type": "bitcrush", "cost": 2, "ports": [_ai("in"), _ao("out")], "params": [_np("bits", "-", 2, 16), _np("rate_div", "-", 1, 64)]},
        {"type": "pitch", "cost": 30, "ports": [_ai("in"), _ao("out")], "params": [_np("semitones", "st", -24, 24)]},
        {"type": "dcblock", "cost": 1, "ports": [_ai("in"), _ao("out")], "params": []},
    ],
}


def port_token(p):
    return f"{p['name']}:{'a' if p['kind'] == 'audio' else 'c'}{'i' if p['direction'] == 'in' else 'o'}"


def param_token(p):
    if p.get("options"):
        return f"{p['name']}:enum:{'|'.join(p['options'])}"
    return f"{p['name']}:{p['unit']}:{fmt_num(p['min'])}:{fmt_num(p['max'])}"


def prim_wire_lines(prim):
    """Mirror of PrimitiveSpec.wireLines."""
    head = f"PRIM {prim['type']} {prim['cost']}"
    lines, cur = [], head
    for tok in [port_token(p) for p in prim["ports"]] + [param_token(p) for p in prim["params"]]:
        if len(cur.encode()) + 1 + len(tok.encode()) + 1 > MAX_LINE_BYTES and cur != head:
            lines.append(cur)
            cur = head
        cur += " " + tok
    lines.append(cur)
    return lines


def catalogue_lookup(cat, t):
    return next((p for p in cat["primitives"] if p["type"] == t), None)


# --------------------------------------------------------------------------- graph validator (mirror)


def validate_graph(g: dict, cat: dict):
    """Return (errors, cost). Errors are firmware-style reasons, in GraphValidator.swift order."""
    errs = []
    if g.get("schema", 1) != 1:
        errs.append("SCHEMA")
    if not NAME_RE.match(str(g.get("name", ""))):
        errs.append("SCHEMA")
    nodes = g.get("nodes", [])
    if not nodes:
        errs.append("SCHEMA")
    if len(nodes) > MAX_NODES:
        errs.append("TOO_MANY_NODES")
    seen, specs, cost = set(), {}, 0
    for n in nodes:
        nid = n.get("id", "")
        if not NODE_ID_RE.match(nid) or nid in ("in", "out"):
            errs.append("SCHEMA")
        if nid in seen:
            errs.append("SCHEMA")
        seen.add(nid)
        spec = catalogue_lookup(cat, n.get("type", ""))
        if spec is None:
            errs.append(f"UNKNOWN_NODE {n.get('type', '')}")
            continue
        specs[nid] = spec
        cost += spec["cost"]
        if n["type"] == "shaper" and catalogue_lookup(cat, "dcblock"):
            cost += catalogue_lookup(cat, "dcblock")["cost"]
        for key in sorted(n.get("params", {})):
            val = n["params"][key]
            ps = next((p for p in spec["params"] if p["name"] == key), None)
            if ps is None:
                errs.append(f"BAD_PARAM {nid}.{key}")
                continue
            if ps.get("options"):
                if not isinstance(val, str) or val not in ps["options"]:
                    errs.append(f"BAD_PARAM {nid}.{key}")
            else:
                if isinstance(val, bool) or not isinstance(val, (int, float)):
                    errs.append(f"BAD_PARAM {nid}.{key}")
                    continue
                if val < ps["min"]:
                    errs.append(f"BAD_PARAM {nid}.{key}")
                if val > ps["max"]:
                    errs.append(f"BAD_PARAM {nid}.{key}")
    conns = g.get("connections", [])
    if len(conns) > MAX_CONNECTIONS:
        errs.append("SCHEMA")

    def resolve(text, is_source):
        if text == "in":
            if not is_source:
                errs.append("UNKNOWN_PORT in")
                return None
            return (None, {"kind": "audio", "direction": "out"})
        if text == "out":
            if is_source:
                errs.append("UNKNOWN_PORT out")
                return None
            return (None, {"kind": "audio", "direction": "in"})
        parts = text.split(".")
        if len(parts) != 2 or parts[0] not in seen:
            errs.append(f"UNKNOWN_PORT {text}")
            return None
        spec = specs.get(parts[0])
        if spec is None:
            return None
        port = next((p for p in spec["ports"] if p["name"] == parts[1]), None)
        if port is None or port["direction"] != ("out" if is_source else "in"):
            errs.append(f"UNKNOWN_PORT {text}")
            return None
        return (parts[0], port)

    edges, out_connected = {}, False
    for c in conns:
        src = resolve(c["from"], True)
        dst = resolve(c["to"], False)
        if not src or not dst:
            continue
        if src[1]["kind"] != dst[1]["kind"]:
            errs.append(f"KIND_MISMATCH {c['from']} {c['to']}")
            continue
        if src[0] and dst[0]:
            edges.setdefault(src[0], set()).add(dst[0])
        if dst[0] is None:
            out_connected = True
    if not out_connected and (conns or nodes):
        errs.append("SCHEMA")
    colour, cyclic = {}, False

    def visit(n):
        nonlocal cyclic
        if cyclic:
            return
        c = colour.get(n, 0)
        if c == 1:
            cyclic = True
            return
        if c == 2:
            return
        colour[n] = 1
        for m in edges.get(n, ()):
            visit(m)
        colour[n] = 2

    for n in nodes:
        if colour.get(n.get("id"), 0) == 0:
            visit(n.get("id"))
    if cyclic:
        errs.append("CYCLE")
    params = g.get("params", [])
    if len(params) > MAX_PARAMS:
        errs.append("SCHEMA")
    names = set()
    for p in params:
        if not NAME_RE.match(p.get("name", "")):
            errs.append("SCHEMA")
        if p["name"] in names:
            errs.append("SCHEMA")
        names.add(p["name"])
        if len(p.get("unit", "-").encode()) > 8:
            errs.append("SCHEMA")
        if not (p["min"] < p["max"]):
            errs.append("SCHEMA")
        if p.get("curve", "lin") == "log" and p["min"] <= 0:
            errs.append("SCHEMA")
        d = p.get("default", p["min"])
        if not (p["min"] <= d <= p["max"]):
            errs.append("SCHEMA")
        for t in p.get("targets", []):
            if t["node"] not in seen:
                errs.append(f"BAD_PARAM {t['node']}.{t['param']}")
                continue
            spec = specs.get(t["node"])
            if spec is None:
                continue
            ps = next((q for q in spec["params"] if q["name"] == t["param"]), None)
            if ps is None or ps.get("options"):
                errs.append(f"BAD_PARAM {t['node']}.{t['param']}")
    tempo = g.get("tempo")
    if tempo:
        if tempo.get("param") not in names:
            errs.append("SCHEMA")
        if not tempo.get("divisions") or any(not (d > 0) for d in tempo["divisions"]):
            errs.append("SCHEMA")
    if cost > cat["budget"]:
        errs.append(f"BUDGET {cost} {cat['budget']}")
    return errs, cost


def wire_json(g: dict) -> bytes:
    """Compact upload form: the Swift `WireGraph` with sorted keys, no whitespace."""
    w = {k: g[k] for k in ("schema", "id", "name", "nodes", "connections", "params") if k in g}
    if g.get("tempo") is not None:
        w["tempo"] = g["tempo"]
    w["id"] = str(w.get("id", "")).lower()

    def norm(o):
        if isinstance(o, float) and o == int(o) and abs(o) < 1e15:
            return int(o)
        if isinstance(o, dict):
            return {k: norm(v) for k, v in o.items() if v is not None}
        if isinstance(o, list):
            return [norm(v) for v in o]
        return o

    return json.dumps(norm(w), sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()


def crc32(data: bytes) -> int:
    return zlib.crc32(data) & 0xFFFFFFFF


def b64_chunks(data: bytes):
    t = base64.b64encode(data).decode()
    return [t[i:i + CHUNK] for i in range(0, len(t), CHUNK)]


# --------------------------------------------------------------------------- fixture / mock

V1_EFFECTS = [
    {"id": 0, "name": "None", "params": [], "uses_tempo": 0},
    {"id": 1, "name": "Delay", "uses_tempo": 1, "params": [
        {"index": 0, "name": "Time", "unit": "ms"}, {"index": 1, "name": "Feedback", "unit": "pct"},
        {"index": 2, "name": "Mix", "unit": "pct"}, {"index": 3, "name": "Tone", "unit": "pct"}]},
    {"id": 2, "name": "Tremolo", "uses_tempo": 1, "params": [
        {"index": 0, "name": "Rate", "unit": "Hz"}, {"index": 1, "name": "Depth", "unit": "pct"},
        {"index": 2, "name": "Shape", "unit": "pct"}, {"index": 3, "name": "Volume", "unit": "dB"}]},
    {"id": 3, "name": "Reverb", "uses_tempo": 0, "params": [
        {"index": 0, "name": "Size", "unit": "pct"}, {"index": 1, "name": "Decay", "unit": "s"},
        {"index": 2, "name": "Damping", "unit": "pct"}, {"index": 3, "name": "Mix", "unit": "pct"},
        {"index": 4, "name": "PreDelay", "unit": "ms"}]},
    {"id": 4, "name": "Overdrive", "uses_tempo": 0, "params": [
        {"index": 0, "name": "Drive", "unit": "pct"}, {"index": 1, "name": "Tone", "unit": "pct"},
        {"index": 2, "name": "Level", "unit": "dB"}, {"index": 3, "name": "Bass", "unit": "pct"}]},
    {"id": 5, "name": "Chorus", "uses_tempo": 0, "params": [
        {"index": 0, "name": "Rate", "unit": "Hz"}, {"index": 1, "name": "Depth", "unit": "pct"},
        {"index": 2, "name": "Mix", "unit": "pct"}, {"index": 3, "name": "Voices", "unit": "-"}]},
]

FIXTURE = {
    "versions": {"seed3": "1.0.0", "esp32": "0.1.0"},
    "esp_rssi": -62,
    "effects": V1_EFFECTS,
    "initial_state": {"slots": [{"effect": 1, "on": 1}, {"effect": 0, "on": 0}], "bypass": 0,
                      "swmode": "BYPASS_TAP", "tempo_ms": 0, "map": ["0:0", "0:1", "0:2", "0:3"],
                      "knobs": [500, 300, 700, 250]},
}

WOBBLE_VERB = {
    "schema": 1,
    "id": "6f1c2d3e-0000-4000-8000-000000000001",
    "name": "WobbleVerb",
    "title": "Wobble Verb",
    "notes": "Chorus into a dark hall",
    "created": "2026-12-28T21:40:00Z",
    "nodes": [
        {"id": "ch", "type": "moddelay", "params": {"base_ms": 12, "depth_ms": 4}},
        {"id": "lfo", "type": "lfo", "params": {"rate_hz": 0.8, "shape": "sine"}},
        {"id": "rv", "type": "reverb", "params": {"size": 0.8, "damp": 0.6}},
        {"id": "mix", "type": "mix2", "params": {"mix": 0.4}},
    ],
    "connections": [
        {"from": "in", "to": "ch.in"}, {"from": "lfo.out", "to": "ch.mod"}, {"from": "ch.out", "to": "rv.in"},
        {"from": "in", "to": "mix.a"}, {"from": "rv.out", "to": "mix.b"}, {"from": "mix.out", "to": "out"},
    ],
    "params": [
        {"name": "Rate", "unit": "Hz", "min": 0.1, "max": 8, "curve": "log", "default": 0.8,
         "targets": [{"node": "lfo", "param": "rate_hz"}]},
        {"name": "Depth", "unit": "ms", "min": 0, "max": 10, "curve": "lin", "default": 4,
         "targets": [{"node": "ch", "param": "depth_ms"}]},
        {"name": "Mix", "unit": "%", "min": 0, "max": 100, "curve": "lin", "default": 40,
         "targets": [{"node": "mix", "param": "mix", "scale": 0.01}]},
    ],
    "tempo": {"param": "Rate", "divisions": [1, 0.5, 0.25]},
}

BAD_NODE_GRAPH = {
    "schema": 1, "id": "6f1c2d3e-0000-4000-8000-0000000000ba", "name": "BadNode",
    "nodes": [{"id": "x", "type": "lfo2", "params": {}}],
    "connections": [{"from": "in", "to": "out"}],
    "params": [],
}


def wire_unit(u):
    if u == "%":
        return "pct"
    return u if NAME_RE.match(u) else "-"


@dataclass
class MockPedal:
    """Mirrors MockPedal.swift."""

    effects: list = field(default_factory=lambda: json.loads(json.dumps(V1_EFFECTS)))
    seed3_version: str = "1.0.0"
    esp32_version: str = "0.1.0"
    slots: list = field(default_factory=lambda: [{"effect": 1, "on": True}, {"effect": 0, "on": False}])
    bypass: bool = False
    swmode: str = "BYPASS_TAP"
    tempo_ms: int = 0
    knob_count: int = 4
    map: list = field(default_factory=lambda: ["0:0", "0:1", "0:2", "0:3"])
    knobs: list = field(default_factory=lambda: [500, 300, 700, 250])
    expression: int | None = None
    esp_rssi: int = -62
    graphs: dict = field(default_factory=dict)
    upload: dict | None = None
    catalogue: dict = field(default_factory=lambda: json.loads(json.dumps(CATALOGUE)))
    reports_expression: bool = False
    busy: bool = False
    seed3_absent: bool = False

    @classmethod
    def from_fixture(cls, fx: dict, cat=None) -> "MockPedal":
        s = fx["initial_state"]
        return cls(effects=json.loads(json.dumps(fx["effects"])),
                   seed3_version=fx["versions"]["seed3"], esp32_version=fx["versions"]["esp32"],
                   slots=[{"effect": x["effect"], "on": bool(x["on"])} for x in s["slots"]],
                   bypass=bool(s["bypass"]), swmode=s["swmode"], tempo_ms=s["tempo_ms"],
                   knob_count=len(s["map"]), map=list(s["map"]), knobs=list(s["knobs"]),
                   esp_rssi=fx.get("esp_rssi", -62),
                   catalogue=json.loads(json.dumps(cat or CATALOGUE)))

    # lookups
    def summary(self, i):
        e = next((e for e in self.effects if e["id"] == i), None)
        if e:
            return {"name": e["name"], "nparams": len(e["params"]), "uses_tempo": e["uses_tempo"]}
        g = self.graphs.get(i)
        if g:
            return {"name": g["name"], "nparams": len(g["params"]), "uses_tempo": g["uses_tempo"]}
        return None

    def params(self, i):
        e = next((e for e in self.effects if e["id"] == i), None)
        if e:
            return e["params"]
        g = self.graphs.get(i)
        return g["params"] if g else None

    def param_count(self, slot):
        i = self.slots[slot]["effect"]
        if i == 0:
            return 0
        p = self.params(i)
        return len(p) if p else 0

    def default_map(self):
        na, nb, n = self.param_count(0), self.param_count(1), self.knob_count
        out = []
        for k in range(n):
            if k == n - 1 and nb > 0:
                out.append("1:0")
            else:
                out.append(f"0:{k}" if na > k else "-")
        return out

    def map_tokens(self):
        return " ".join(self.map[: self.knob_count])

    # actions
    def load(self, i, slot):
        if i != 0 and self.summary(i) is None:
            return []
        out = [f"EV FX {slot} {i}"]
        self.slots[slot]["effect"] = i
        was_on = self.slots[slot]["on"]
        now_on = i != 0
        self.slots[slot]["on"] = now_on
        if was_on != now_on:
            out.append(f"EV ON {slot} {1 if now_on else 0}")
        self.map = self.default_map()
        out += [f"EV MAP {k + 1} {m}" for k, m in enumerate(self.map)]
        return out

    def set_on(self, on, slot):
        self.slots[slot]["on"] = on
        return [f"EV ON {slot} {1 if on else 0}"]

    def toggle_slot(self, slot):
        return self.set_on(not self.slots[slot]["on"], slot)

    def set_bypass(self, on):
        self.bypass = on
        return [f"EV BYP {1 if on else 0}"]

    def toggle_bypass(self):
        return [] if self.swmode == "AB" else self.set_bypass(not self.bypass)

    def set_swmode(self, mode):
        self.swmode = mode
        out = []
        if mode == "AB" and self.bypass:
            out += self.set_bypass(False)
        out.append(f"EV SWMODE {mode}")
        return out

    def tap(self, ms):
        self.tempo_ms = max(0, ms)
        return [f"EV TAP {self.tempo_ms}"]

    def turn_knob(self, k, v):
        if not (1 <= k <= self.knob_count) or k > len(self.knobs):
            return []
        v = min(max(v, 0), 1000)
        if self.knobs[k - 1] == v:
            return []
        self.knobs[k - 1] = v
        return [f"EV KNOB {k} {v}"]

    # commands
    def handle(self, raw: str):
        line = raw.rstrip("\r\n")
        tokens = [t for t in line.split(" ") if t]
        if not tokens:
            return []
        kw, args = tokens[0], tokens[1:]
        if kw == "ESP?":
            return [f"ESP {self.esp32_version} {self.esp_rssi}"] if not args else ["ERR BADARG ESP? takes no arguments"]
        if self.seed3_absent:
            return []
        if self.busy:
            return ["ERR BUSY try again"]
        if kw == "PING":
            return ["PONG"] if not args else ["ERR BADARG PING takes no arguments"]
        if kw == "VER?":
            return [f"VER seed3 {self.seed3_version} esp32 {self.esp32_version}"] if not args else ["ERR BADARG VER? takes no arguments"]
        if kw == "FXLIST":
            if args:
                return ["ERR BADARG FXLIST takes no arguments"]
            out = [f"FXL {e['id']} {e['name']} {len(e['params'])} {e['uses_tempo']}" for e in self.effects]
            for i in sorted(self.graphs):
                g = self.graphs[i]
                out.append(f"FXL {i} {g['name']} {len(g['params'])} {g['uses_tempo']}")
            return out + ["END"]
        if kw == "PARAMS":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG PARAMS needs <fxid>"]
            p = self.params(i)
            if p is None:
                return [f"ERR NOFX no effect {i}"]
            return [f"PRM {q['index']} {q['name']} {q['unit']}" for q in p] + ["END"]
        if kw == "FX":
            if len(args) != 2 or (i := _int(args[1])) is None:
                return ["ERR BADARG FX needs <slot> <fxid>"]
            s = _slot(args[0])
            if s is None:
                return ["ERR NOSLOT slot must be 0 or 1"]
            if i != 0 and self.summary(i) is None:
                return [f"ERR NOFX no effect {i}"]
            return [f"OK FX {s} {i}"] + self.load(i, s)
        if kw == "FX?":
            if args:
                return ["ERR BADARG FX? takes no arguments"]
            return [f"FX {self.slots[0]['effect']} {self.slots[1]['effect']}"]
        if kw == "ON":
            if len(args) != 2:
                return ["ERR BADARG ON needs <slot> <0/1>"]
            s = _slot(args[0])
            if s is None:
                return ["ERR NOSLOT slot must be 0 or 1"]
            f = _flag(args[1])
            if f is None:
                return ["ERR BADARG ON needs <slot> <0/1>"]
            if self.slots[s]["effect"] == 0:
                return [f"ERR NOFX slot {s} is empty"]
            return [f"OK ON {s} {f}"] + self.set_on(bool(f), s)
        if kw == "BYP":
            if len(args) != 1 or (f := _flag(args[0])) is None:
                return ["ERR BADARG BYP needs <0/1>"]
            if self.swmode == "AB":
                return ["ERR BADARG bypass unavailable in AB mode"]
            return [f"OK BYP {f}"] + self.set_bypass(bool(f))
        if kw == "SWMODE":
            if len(args) != 1:
                return ["ERR BADARG SWMODE needs <mode>"]
            if args[0] not in MODES:
                return ["ERR BADARG unknown mode"]
            return [f"OK SWMODE {args[0]}"] + self.set_swmode(args[0])
        if kw == "SWMODE?":
            return [f"SWMODE {self.swmode}"] if not args else ["ERR BADARG SWMODE? takes no arguments"]
        if kw == "TEMPO":
            if len(args) != 1 or (ms := _int(args[0])) is None:
                return ["ERR BADARG TEMPO needs <ms>"]
            if ms not in TEMPO_RANGE:
                return ["ERR BADARG tempo must be 100-2000 ms"]
            return [f"OK TEMPO {ms}"] + self.tap(ms)
        if kw == "MAP":
            if len(args) not in (2, 3) or (k := _int(args[0])) is None:
                return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"]
            if not (1 <= k <= self.knob_count) or k > len(self.map):
                return [f"ERR BADARG knob must be 1-{self.knob_count}"]
            if len(args) == 2:
                if args[1] != "-":
                    return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"]
                self.map[k - 1] = "-"
                return [f"OK MAP {k} -", f"EV MAP {k} -"]
            s = _slot(args[1])
            if s is None:
                return ["ERR NOSLOT slot must be 0 or 1"]
            p = _int(args[2])
            if p is None or p < 0:
                return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"]
            if self.slots[s]["effect"] == 0:
                return [f"ERR NOFX slot {s} is empty"]
            count = self.param_count(s)
            if p >= count:
                return [f"ERR NOPARAM slot {s} has {count} params"]
            self.map[k - 1] = f"{s}:{p}"
            return [f"OK MAP {k} {s}:{p}", f"EV MAP {k} {s}:{p}"]
        if kw == "MAP?":
            return ["MAPS " + self.map_tokens()] if not args else ["ERR BADARG MAP? takes no arguments"]
        if kw == "STATE?":
            if args:
                return ["ERR BADARG STATE? takes no arguments"]
            a, b = self.slots
            return [f"ST {a['effect']} {1 if a['on'] else 0} {b['effect']} {1 if b['on'] else 0} "
                    f"{1 if self.bypass else 0} {self.swmode} {self.tempo_ms} " + self.map_tokens()]
        if kw == "KNOBS?":
            if args:
                return ["ERR BADARG KNOBS? takes no arguments"]
            vals = [str(v) for v in self.knobs[: self.knob_count]]
            if self.reports_expression and self.expression is not None:
                vals.append(str(self.expression))
            return ["KN " + " ".join(vals)]
        if kw == "PRIMS":
            if args:
                return ["ERR BADARG PRIMS takes no arguments"]
            out = []
            for p in self.catalogue["primitives"]:
                out += prim_wire_lines(p)
            return out + [f"BUDGET {self.catalogue['budget']}", "END"]
        if kw == "UPLOAD":
            if len(args) == 1 and args[0] == "ABORT":
                self.upload = None
                return ["OK ABORT"]
            if len(args) != 3 or (i := _int(args[0])) is None or (b := _int(args[2])) is None:
                return ["ERR BADARG UPLOAD needs <id> <name> <bytes>"]
            if i not in CUSTOM_IDS:
                return ["ERR BADARG id must be 100-115"]
            if not NAME_RE.match(args[1]):
                return ["ERR BADARG bad name"]
            if b <= 0:
                return ["ERR BADARG bytes must be > 0"]
            if any(s["effect"] == i for s in self.slots):
                return [f"ERR BUSY effect {i} is loaded in a slot"]
            self.upload = {"id": i, "name": args[1], "bytes": b, "b64": ""}
            return [f"OK UPLOAD {i}"]
        if kw == "DATA":
            if len(args) != 1 or len(args[0]) > CHUNK:
                return ["ERR BADARG DATA needs <base64 <= 48 chars>"]
            if self.upload is None:
                return ["ERR BADARG no upload in progress"]
            self.upload["b64"] += args[0]
            try:
                received = len(base64.b64decode(self.upload["b64"], validate=True))
            except Exception:
                received = len(self.upload["b64"]) * 3 // 4
            return [f"OK DATA {received}"]
        if kw == "COMMIT":
            if len(args) != 1 or not re.fullmatch(r"[0-9A-Fa-f]{1,8}", args[0]):
                return ["ERR BADARG COMMIT needs <crc32 hex>"]
            if self.upload is None:
                return ["ERR BADARG no upload in progress"]
            up, self.upload = self.upload, None
            return self.commit(up, int(args[0], 16))
        if kw == "DEL":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG DEL needs <id>"]
            if i not in self.graphs:
                return [f"ERR NOFX no effect {i}"]
            if any(s["effect"] == i for s in self.slots):
                return [f"ERR BUSY effect {i} is loaded in a slot"]
            del self.graphs[i]
            return [f"OK DEL {i}"]
        if kw == "GRAPH?":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG GRAPH? needs <id>"]
            g = self.graphs.get(i)
            if g is None:
                return [f"ERR NOFX no effect {i}"]
            return [f"GRAPH {i} {len(g['bytes'])} {g['crc']:08x}"]
        return [f"ERR BADCMD {kw[:16]}"]

    def commit(self, up, crc):
        try:
            data = base64.b64decode(up["b64"], validate=True)
        except Exception:
            return ["ERR GRAPH PARSE bad base64"]
        if len(data) != up["bytes"]:
            return [f"ERR GRAPH PARSE got {len(data)} bytes expected {up['bytes']}"]
        if crc32(data) != crc:
            return ["ERR GRAPH PARSE crc mismatch"]
        try:
            g = json.loads(data.decode())
            assert isinstance(g, dict) and isinstance(g.get("name"), str)
        except Exception:
            return ["ERR GRAPH PARSE"]
        errs, cost = validate_graph(g, self.catalogue)
        if errs:
            return [f"ERR GRAPH {errs[0]}"]
        params = [{"index": i, "name": p["name"], "unit": wire_unit(p.get("unit", "-"))} for i, p in enumerate(g.get("params", []))]
        self.graphs[up["id"]] = {"name": up["name"], "bytes": data, "crc": crc, "cost": cost,
                                 "params": params, "uses_tempo": 1 if g.get("tempo") else 0}
        return [f"OK COMMIT {up['id']} {cost}"]


# --------------------------------------------------------------------------- vectors


def _ex(ident, tx, note=None):
    d = {"id": ident, "tx": tx}
    if note:
        d["note"] = note
    return d


def _upload_script(ident_prefix, graph, fx_id, crc_override=None, note=None):
    data = wire_json(graph)
    chunks = b64_chunks(data)
    crc = crc32(data) if crc_override is None else crc_override
    out = [_ex(f"{ident_prefix}_begin", f"UPLOAD {fx_id} {graph['name']} {len(data)}\n", note)]
    for i, c in enumerate(chunks):
        out.append(_ex(f"{ident_prefix}_data{i + 1}", f"DATA {c}\n"))
    out.append(_ex(f"{ident_prefix}_commit", f"COMMIT {crc:08x}\n"))
    return out


EXCHANGE_SCRIPT = [
    _ex("ping", "PING\n"),
    _ex("ver", "VER?\n", "Seed3 sends `VER seed3 x`; bridge appends ` esp32 y` before forwarding"),
    _ex("esp", "ESP?\n", "answered by the bridge; never reaches the Seed3"),
    _ex("fxlist", "FXLIST\n", "id 0 is None; custom effects (ids 100-115) are appended"),
    _ex("params_delay", "PARAMS 1\n"),
    _ex("params_none_empty", "PARAMS 0\n", "zero parameters: END alone is a valid multi-line reply"),
    _ex("params_nofx", "PARAMS 9\n"),
    _ex("fx_query", "FX?\n"),
    _ex("swmode_query", "SWMODE?\n"),
    _ex("state", "STATE?\n"),
    _ex("mapq", "MAP?\n"),
    _ex("knobs", "KNOBS?\n"),
    _ex("map_2_a3", "MAP 2 0 3\n", "OK then EV MAP, in that order"),
    _ex("mapq_after_map", "MAP?\n"),
    _ex("map_unassign", "MAP 3 -\n", "ASSUMPTION (ambiguity 2): `MAP <knob> -` clears a knob"),
    _ex("map_bad_knob", "MAP 5 0 0\n"),
    _ex("map_bad_slot", "MAP 1 2 0\n"),
    _ex("map_empty_slot", "MAP 1 1 0\n", "slot B is empty"),
    _ex("map_bad_param", "MAP 1 0 7\n"),
    _ex("map_bad_arity", "MAP 1\n"),
    _ex("fx_load_reverb_b", "FX 1 3\n", "OK FX, EV FX, EV ON (slot was off), then the whole default map: knob 4 -> B's first param"),
    _ex("mapq_after_load_b", "MAP?\n"),
    _ex("state_after_load_b", "STATE?\n"),
    _ex("on_b_off", "ON 1 0\n"),
    _ex("on_bad_slot", "ON 2 1\n"),
    _ex("byp_on", "BYP 1\n"),
    _ex("swmode_ab", "SWMODE AB\n", "AB mode forces bypass off: EV BYP 0 precedes EV SWMODE"),
    _ex("byp_in_ab_refused", "BYP 1\n"),
    _ex("swmode_bad", "SWMODE XY\n"),
    _ex("swmode_back", "SWMODE BYPASS_TAP\n"),
    _ex("tempo_ok", "TEMPO 500\n", "TEMPO is reported back as EV TAP"),
    _ex("tempo_low", "TEMPO 50\n"),
    _ex("tempo_high", "TEMPO 2001\n"),
    _ex("fx_load_tremolo_a", "FX 0 2\n"),
    _ex("fx_empty_a", "FX 0 0\n", "emptying a slot: EV ON 0 0, knobs 1-3 unassigned, knob 4 keeps B"),
    _ex("on_empty_slot", "ON 0 1\n"),
    _ex("mapq_a_empty", "MAP?\n"),
    _ex("fx_nofx", "FX 0 42\n"),
    _ex("fx_bad_slot", "FX 2 1\n"),
    _ex("badcmd", "HELLO\n"),
    _ex("badcmd_lowercase", "ping\n", "keywords are case-sensitive"),
    _ex("badarg_ping", "PING 1\n"),
    _ex("fx_load_delay_a", "FX 0 1\n"),
    _ex("prims", "PRIMS\n", "a primitive may span several PRIM lines (ambiguity 3); the app merges by type"),
    _ex("graphq_missing", "GRAPH? 115\n"),
    _ex("data_without_upload", "DATA QUJD\n"),
    *_upload_script("upload_wobble", WOBBLE_VERB, 115, note="compact JSON (sorted keys, no whitespace, app-only fields dropped); CRC32 over those bytes"),
    _ex("graphq_present", "GRAPH? 115\n"),
    _ex("fxlist_with_custom", "FXLIST\n"),
    _ex("params_custom", "PARAMS 115\n", "exposed params; `%` becomes `pct` on the wire"),
    _ex("fx_load_custom_b", "FX 1 115\n"),
    _ex("upload_while_loaded", "UPLOAD 115 WobbleVerb 10\n"),
    _ex("del_while_loaded", "DEL 115\n"),
    _ex("fx_restore_reverb_b", "FX 1 3\n"),
    _ex("params_reverb", "PARAMS 3\n"),
    *_upload_script("upload_badnode", BAD_NODE_GRAPH, 114),
    *_upload_script("upload_badcrc", WOBBLE_VERB, 114, crc_override=0xDEADBEEF),
    _ex("abort_noop", "UPLOAD ABORT\n"),
    _ex("del_ok", "DEL 115\n"),
    _ex("graphq_after_del", "GRAPH? 115\n"),
    _ex("fxlist_after_del", "FXLIST\n", "the app re-reads FXLIST after DEL/COMMIT"),
    _ex("crlf_tolerated", "PING\r\n", "\\r before \\n is ignored"),
    _ex("params_bad_arity", "PARAMS\n"),
]

EVENT_LINES = [
    ("ev_fx", "EV FX 0 3\n"),
    ("ev_fx_none", "EV FX 1 0\n"),
    ("ev_on", "EV ON 1 1\n"),
    ("ev_byp", "EV BYP 1\n"),
    ("ev_swmode", "EV SWMODE AB\n"),
    ("ev_map", "EV MAP 1 0:2\n"),
    ("ev_map_b", "EV MAP 4 1:0\n"),
    ("ev_map_unassigned", "EV MAP 3 -\n"),
    ("ev_tap", "EV TAP 500\n"),
    ("ev_knob", "EV KNOB 2 512\n"),
    ("ev_knob_max", "EV KNOB 4 1000\n"),
    ("ev_knob_min", "EV KNOB 1 0\n"),
    ("ev_link", "EV LINK 1\n"),
    ("ev_unknown_kind", "EV FOO 1\n"),
    ("ev_bypass_old_form_is_unknown", "EV BYPASS 1\n"),
]

STANDALONE_LINES = [
    ("ok_bare", "OK\n"),
    ("ok_fx", "OK FX 0 2\n"),
    ("ok_map", "OK MAP 2 1:3\n"),
    ("err_no_text", "ERR BADCMD\n"),
    ("err_multiword", "ERR BUSY try again later\n"),
    ("err_graph_budget", "ERR GRAPH BUDGET 75 60\n"),
    ("ver_seed3_only", "VER seed3 1.0.0\n"),
    ("ver_empty", "VER\n"),
    ("ver_prerelease", "VER seed3 1.2.0-rc.1 esp32 0.1.0\n"),
    ("fxl_custom_flag", "FXL 100 Wobble 3 1 1\n", "optional 5th token = custom flag (ambiguity 1)"),
    ("kn_three", "KN 1 2 3\n"),
    ("kn_five", "KN 1 2 3 4 5\n"),
    ("maps_three", "MAPS 0:0 - 1:2\n"),
    ("st_eleven", "ST 1 1 3 0 0 BYPASS_TAP 500 0:0 0:1 0:2 1:0\n"),
    ("st_ten", "ST 2 1 0 0 1 AB 0 0:0 0:1 -\n"),
    ("prm_no_unit", "PRM 0 Time\n"),
    ("prim_one_line", "PRIM gain 1 in:ai out:ao mod:ci gain:-:0:4\n"),
    ("prim_enum", "PRIM lfo 1 shape:enum:sine|tri|square|saw|ramp|random\n"),
    ("budget", "BUDGET 60\n"),
    ("graph", "GRAPH 115 412 1a2b3c4d\n"),
    ("unknown_keyword", "HELLO world\n"),
    ("double_space_tolerated", "EV  KNOB  2  512\n", "deliberately violates 'single spaces'; the app tolerates it on input"),
    ("value_out_of_range_parses", "EV KNOB 1 1200\n"),
    ("esp_rssi_negative", "ESP 0.1.0 -67\n"),
]

INVALID_LINES = [
    ("empty", "\n"),
    ("ev_alone", "EV\n"),
    ("ev_fx_one_arg", "EV FX 3\n"),
    ("ev_fx_bad_slot", "EV FX 2 3\n"),
    ("ev_on_bad_flag", "EV ON 0 2\n"),
    ("ev_swmode_unknown", "EV SWMODE XY\n"),
    ("ev_map_old_form", "EV MAP 1 2\n"),
    ("ev_map_bad_slot", "EV MAP 1 2:0\n"),
    ("ev_map_arity", "EV MAP 1\n"),
    ("ev_knob_nonint", "EV KNOB x 5\n"),
    ("ev_knob_zero", "EV KNOB 0 5\n"),
    ("ev_knob_five", "EV KNOB 5 5\n"),
    ("ev_knob_arity", "EV KNOB 1\n"),
    ("ev_tap_negative", "EV TAP -5\n"),
    ("kn_two", "KN 1 2\n"),
    ("kn_six", "KN 1 2 3 4 5 6\n"),
    ("kn_negative", "KN -1 2 3\n"),
    ("fxl_old_form", "FXL 1 Delay 4\n"),
    ("fxl_bad_name", "FXL 1 Delay! 4 1\n"),
    ("fxl_name_17", "FXL 1 ThisNameIsTooLong1 4 0\n"),
    ("fxl_bad_tempo_flag", "FXL 1 Delay 4 2\n"),
    ("fx_one_arg", "FX 1\n"),
    ("maps_two", "MAPS 0:0 0:1\n"),
    ("maps_five", "MAPS - - - - -\n"),
    ("maps_old_form", "MAPS 0 1 2\n"),
    ("maps_bad_slot", "MAPS 2:0 - -\n"),
    ("st_old_form", "ST 1 0 500 0 1 2\n"),
    ("st_nine", "ST 1 1 0 0 0 BYPASS_TAP 0 0:0 0:1\n"),
    ("st_bad_mode", "ST 1 1 0 0 0 TAP 0 0:0 0:1 0:2\n"),
    ("st_bypass_two", "ST 1 1 0 0 2 BYPASS_TAP 0 0:0 0:1 0:2\n"),
    ("swmode_unknown", "SWMODE XY\n"),
    ("esp_arity", "ESP 0.1.0\n"),
    ("esp_rssi_nonint", "ESP 0.1.0 abc\n"),
    ("ver_odd", "VER seed3\n"),
    ("prm_nonint", "PRM x Time ms\n"),
    ("prim_no_cost", "PRIM gain\n"),
    ("prim_bad_token", "PRIM gain 1 in:xx\n"),
    ("budget_nonint", "BUDGET many\n"),
    ("graph_bad_crc", "GRAPH 115 412 xyz\n"),
    ("pong_with_args", "PONG 1\n"),
    ("end_with_args", "END 1\n"),
]


def _pad_line(prefix: str, total_bytes_with_nl: int) -> str:
    body = prefix + "x" * (total_bytes_with_nl - 1 - len(prefix))
    assert len(body.encode()) + 1 == total_bytes_with_nl
    return body


FRAMING = [
    {"id": "split_mid_line", "packets": ["PON", "G\n"], "lines": ["PONG"]},
    {"id": "two_lines_one_packet", "packets": ["PONG\nEV KNOB 1 5\n"], "lines": ["PONG", "EV KNOB 1 5"]},
    {"id": "crlf", "packets": ["OK FX 0 2\r\n"], "lines": ["OK FX 0 2"]},
    {"id": "blank_lines_dropped", "packets": ["\n\r\n", "END\n"], "lines": ["END"]},
    {"id": "byte_by_byte", "packets": list("EV TAP 500\n"), "lines": ["EV TAP 500"]},
    {"id": "partial_carried_over", "packets": ["PONG\nEV KN", "OB 2 1\n"], "lines": ["PONG", "EV KNOB 2 1"]},
    {"id": "mtu20_fx_load", "packets": None, "lines": None},
    {"id": "max_length_64", "packets": [_pad_line("ERR BADARG ", 64) + "\n"], "lines": [_pad_line("ERR BADARG ", 64)], "overlong_count": 0},
    {"id": "overlong_65_still_delivered", "packets": [_pad_line("ERR BADARG ", 65) + "\n"], "lines": [_pad_line("ERR BADARG ", 65)], "overlong_count": 1},
    {"id": "no_terminator_yet", "packets": ["PON"], "lines": []},
]


def _fill_framing():
    text = "".join(l + "\n" for l in MockPedal().handle("FX 1 3"))
    packets = [text[i:i + 20] for i in range(0, len(text), 20)]
    for f in FRAMING:
        if f["id"] == "mtu20_fx_load":
            f["packets"] = packets
            f["lines"] = text.rstrip("\n").split("\n")


_fill_framing()

COMMANDS = [
    ("ping", {"kind": "ping"}),
    ("ver", {"kind": "ver"}),
    ("fxlist", {"kind": "fxlist"}),
    ("params", {"kind": "params", "fx": 3}),
    ("fx", {"kind": "fx", "slot": 1, "fx": 2}),
    ("fx_none", {"kind": "fx", "slot": 0, "fx": 0}),
    ("fxq", {"kind": "fxq"}),
    ("on", {"kind": "on", "slot": 1, "on": 1}),
    ("byp", {"kind": "byp", "on": 0}),
    ("swmode", {"kind": "swmode", "mode": "AB"}),
    ("swmodeq", {"kind": "swmodeq"}),
    ("tempo", {"kind": "tempo", "ms": 500}),
    ("map", {"kind": "map", "knob": 2, "slot": 0, "param": 1}),
    ("map_knob4_b", {"kind": "map", "knob": 4, "slot": 1, "param": 0}),
    ("unmap", {"kind": "unmap", "knob": 3}),
    ("mapq", {"kind": "mapq"}),
    ("state", {"kind": "state"}),
    ("knobs", {"kind": "knobs"}),
    ("esp", {"kind": "esp"}),
    ("prims", {"kind": "prims"}),
    ("upload", {"kind": "upload", "id": 115, "name": "WobbleVerb", "bytes": 412}),
    ("data", {"kind": "data", "chunk": "eyJjb25uZWN0aW9ucyI6W3siZnJvbSI6ImluIiwidG8iOiJjaC5p"}),
    ("commit", {"kind": "commit", "crc": "1a2b3c4d"}),
    ("abort", {"kind": "abort"}),
    ("del", {"kind": "del", "id": 100}),
    ("graphq", {"kind": "graphq", "id": 115}),
    ("raw", {"kind": "raw", "text": "HELLO"}),
    ("raw_max", {"kind": "raw", "text": "x" * 63}),
    # refused by the app:
    ("bad_map_knob0", {"kind": "map", "knob": 0, "slot": 0, "param": 0}),
    ("bad_map_knob5", {"kind": "map", "knob": 5, "slot": 0, "param": 0}),
    ("bad_map_param", {"kind": "map", "knob": 1, "slot": 0, "param": -1}),
    ("bad_unmap_knob", {"kind": "unmap", "knob": 9}),
    ("bad_params_neg", {"kind": "params", "fx": -1}),
    ("bad_fx_neg", {"kind": "fx", "slot": 0, "fx": -1}),
    ("bad_tempo_low", {"kind": "tempo", "ms": 99}),
    ("bad_tempo_high", {"kind": "tempo", "ms": 2001}),
    ("bad_upload_id", {"kind": "upload", "id": 99, "name": "X", "bytes": 10}),
    ("bad_upload_name", {"kind": "upload", "id": 100, "name": "has space", "bytes": 10}),
    ("bad_data_long", {"kind": "data", "chunk": "A" * 49}),
    ("bad_data_chars", {"kind": "data", "chunk": "AB CD"}),
    ("bad_del_id", {"kind": "del", "id": 5}),
    ("bad_raw_empty", {"kind": "raw", "text": ""}),
    ("bad_raw_too_long", {"kind": "raw", "text": "x" * 64}),
    ("bad_raw_newline", {"kind": "raw", "text": "PING\nPING"}),
    ("bad_raw_nonascii", {"kind": "raw", "text": "PÏNG"}),
]


def emit_vectors() -> dict:
    pedal = MockPedal.from_fixture(FIXTURE)
    exchanges = []
    for ex in EXCHANGE_SCRIPT:
        rx = [l + "\n" for l in pedal.handle(ex["tx"])]
        d = dict(ex)
        d["rx"] = rx
        d["parsed"] = [parse_line(l) for l in rx]
        exchanges.append(d)
    events = [{"id": i, "line": l, "parsed": parse_line(l)} for i, l in EVENT_LINES]
    lines = []
    for entry in STANDALONE_LINES:
        i, l = entry[0], entry[1]
        d = {"id": i, "line": l, "parsed": parse_line(l)}
        if len(entry) > 2:
            d["note"] = entry[2]
            if "violates" in entry[2]:
                d["nonconforming"] = True
        lines.append(d)
    invalid = [{"id": i, "line": l} for i, l in INVALID_LINES]
    commands = []
    for i, c in COMMANDS:
        wire = serialize_command(c)
        d = {"id": i, "command": c}
        if wire is None:
            d["invalid"] = True
        else:
            d["line"] = wire
        commands.append(d)
    wob = wire_json(WOBBLE_VERB)
    return {
        "_note": (
            "DRAFT written by the app agent from protocol/PROTOCOL.md (v1 revised: two slots) and "
            "protocol/EFFECT_GRAPH.md because protocol/vectors.json did not exist yet. Generated by "
            "app/tools/refcodec.py --emit; the Swift tests load it. To be reconciled with the firmware "
            "agent's file. All strings are exact wire bytes including the terminator. 'exchanges' are "
            "stateful and must be replayed in order from 'fixture.initial_state'. 'parsed' objects use "
            "0/1 for booleans and 'slot:param' / '-' strings for knob mappings."
        ),
        "protocol": {"name": "bt-pedal", "major": 1, "source": "protocol/PROTOCOL.md + protocol/EFFECT_GRAPH.md"},
        "fixture": FIXTURE,
        "catalogue": CATALOGUE,
        "graphs": {
            "wobble_verb": {"graph": WOBBLE_VERB, "wire_json": wob.decode(), "bytes": len(wob), "crc32": f"{crc32(wob):08x}", "cost": 35},
            "bad_node": {"graph": BAD_NODE_GRAPH, "expect_err": "GRAPH UNKNOWN_NODE lfo2"},
        },
        "exchanges": exchanges,
        "events": events,
        "lines": lines,
        "invalid": invalid,
        "framing": FRAMING,
        "commands": commands,
    }


# --------------------------------------------------------------------------- checking


class Check:
    def __init__(self):
        self.failures = []
        self.count = 0

    def ok(self, cond, what):
        self.count += 1
        if not cond:
            self.failures.append(what)

    def report(self, label):
        if self.failures:
            print(f"[{label}] {len(self.failures)} FAILED of {self.count} checks:")
            for f in self.failures[:40]:
                print("   -", f)
            return False
        print(f"[{label}] all {self.count} checks passed")
        return True


def _wire_ok(c: Check, s: str, where: str):
    c.ok(s.endswith("\n"), f"{where}: line must end with \\n: {s!r}")
    c.ok(len(s.encode()) <= MAX_LINE_BYTES, f"{where}: > {MAX_LINE_BYTES} bytes ({len(s.encode())}): {s!r}")
    c.ok(all(0x20 <= ord(ch) < 0x7F or ch in "\r\n" for ch in s), f"{where}: non-ASCII: {s!r}")
    body = s.rstrip("\r\n")
    c.ok("  " not in body, f"{where}: double space: {s!r}")
    c.ok(body == body.strip(" "), f"{where}: leading/trailing space: {s!r}")


def _norm_err(line: str) -> str:
    t = line.rstrip("\r\n").split(" ")
    return " ".join(t[:2]) + "\n" if t and t[0] == "ERR" else line


def check_vectors(doc: dict, lenient_err=False, label="vectors") -> bool:
    c = Check()
    if "fixture" in doc and "exchanges" in doc:
        pedal = MockPedal.from_fixture(doc["fixture"], doc.get("catalogue"))
        for ex in doc["exchanges"]:
            where = f"exchange {ex.get('id')}"
            _wire_ok(c, ex["tx"], where + " tx")
            for r in ex["rx"]:
                _wire_ok(c, r, where + " rx")
            got = [l + "\n" for l in pedal.handle(ex["tx"])]
            exp = ex["rx"]
            if lenient_err:
                got, exp = [_norm_err(x) for x in got], [_norm_err(x) for x in exp]
            c.ok(got == exp, f"{where}: mock replied {got!r}, vectors say {exp!r}")
            if "parsed" in ex:
                c.ok(len(ex["parsed"]) == len(ex["rx"]), f"{where}: parsed/rx length mismatch")
                for r, p in zip(ex["rx"], ex["parsed"]):
                    pp = parse_line(r)
                    if lenient_err and pp.get("kind") == "err" and p.get("kind") == "err":
                        pp, p = {"kind": "err", "code": pp["code"]}, {"kind": "err", "code": p["code"]}
                    c.ok(pp == p, f"{where}: parse({r!r}) = {pp} != {p}")
            for r in ex["rx"]:
                c.ok(parse_line(r)["kind"] != "malformed", f"{where}: reply {r!r} is malformed")
    for section, is_event in (("events", True), ("lines", False)):
        for v in doc.get(section, []):
            where = f"{section} {v['id']}"
            if not v.get("nonconforming"):
                _wire_ok(c, v["line"], where)
            p = parse_line(v["line"])
            c.ok(p == v["parsed"], f"{where}: parse = {p} != {v['parsed']}")
            if is_event:
                c.ok(p["kind"].startswith("ev_"), f"{where}: not an event: {p}")
    for v in doc.get("invalid", []):
        p = parse_line(v["line"])
        c.ok(p == {"kind": "malformed"}, f"invalid {v['id']}: parsed as {p}, expected malformed")
    for f in doc.get("framing", []):
        a = LineAssembler()
        got = []
        for pk in f["packets"]:
            got += a.feed(pk.encode())
        c.ok(got == f["lines"], f"framing {f['id']}: got {got!r}, expected {f['lines']!r}")
        if "overlong_count" in f:
            c.ok(a.overlong == f["overlong_count"], f"framing {f['id']}: overlong {a.overlong} != {f['overlong_count']}")
    for v in doc.get("commands", []):
        wire = serialize_command(v["command"])
        if v.get("invalid"):
            c.ok(wire is None, f"command {v['id']}: should be refused, serialised to {wire!r}")
        else:
            c.ok(wire == v["line"], f"command {v['id']}: {wire!r} != {v['line']!r}")
            _wire_ok(c, v["line"], f"command {v['id']}")
    for e in doc.get("fixture", {}).get("effects", []):
        c.ok(bool(NAME_RE.match(e["name"])), f"fixture effect name invalid: {e['name']}")
        for i, p in enumerate(e["params"]):
            c.ok(p["index"] == i, f"fixture {e['name']}: param index {p['index']} at position {i}")
            c.ok(bool(NAME_RE.match(p["name"])), f"fixture param name invalid: {p['name']}")
            c.ok(bool(NAME_RE.match(p["unit"])), f"fixture unit invalid (no %, use pct): {p['unit']}")
    g = doc.get("graphs", {}).get("wobble_verb")
    if g:
        errs, cost = validate_graph(g["graph"], doc.get("catalogue", CATALOGUE))
        c.ok(errs == [], f"wobble_verb does not validate: {errs}")
        c.ok(cost == g["cost"], f"wobble_verb cost {cost} != {g['cost']}")
        wj = wire_json(g["graph"])
        c.ok(wj.decode() == g["wire_json"] and len(wj) == g["bytes"] and f"{crc32(wj):08x}" == g["crc32"], "wobble_verb wire json/crc")
    return c.report(label)


def selftest() -> bool:
    c = Check()
    a = LineAssembler(max_buffered=8)
    c.ok(a.feed(b"x" * 18) == [] and a.overflow == 2, "overflow guard")
    c.ok(a.feed(b"PONG\n") == ["PONG"], "resync after overflow")
    c.ok(LineAssembler().feed(b"\xff\xfePONG\n")[0].endswith("PONG"), "lossy decode")
    m = MockPedal()
    c.ok(m.handle("FX 1 3")[:3] == ["OK FX 1 3", "EV FX 1 3", "EV ON 1 1"], "FX reply head")
    c.ok(m.map == ["0:0", "0:1", "0:2", "1:0"], f"default map with B loaded: {m.map}")
    c.ok(m.handle("MAP 4 -") == ["OK MAP 4 -", "EV MAP 4 -"], "unassign")
    c.ok(m.toggle_bypass() == ["EV BYP 1"], "bypass")
    c.ok(m.handle("SWMODE AB") == ["OK SWMODE AB", "EV BYP 0", "EV SWMODE AB"], "AB forces bypass off")
    c.ok(m.toggle_bypass() == [], "no bypass in AB")
    c.ok(m.handle("BYP 1") == ["ERR BADARG bypass unavailable in AB mode"], "BYP refused in AB")
    c.ok(m.tap(500) == ["EV TAP 500"], "tap")
    c.ok(m.turn_knob(4, 1500) == ["EV KNOB 4 1000"], "clamp")
    c.ok(m.turn_knob(4, 1000) == [], "dedupe")
    m3 = MockPedal(knob_count=3, map=["0:0", "0:1", "0:2"], knobs=[1, 2, 3])
    m3.handle("FX 1 3")
    c.ok(m3.map == ["0:0", "0:1", "1:0"], f"3-knob default map: {m3.map}")
    m.seed3_absent = True
    c.ok(m.handle("PING") == [] and m.handle("ESP?") == ["ESP 0.1.0 -62"], "seed3 absent")
    p = MockPedal()
    data = wire_json(WOBBLE_VERB)
    out = p.handle(f"UPLOAD 115 WobbleVerb {len(data)}")
    c.ok(out == ["OK UPLOAD 115"], f"upload begin {out}")
    for ch in b64_chunks(data):
        out = p.handle(f"DATA {ch}")
        c.ok(out[0].startswith("OK DATA "), f"data {out}")
    out = p.handle(f"COMMIT {crc32(data):08x}")
    c.ok(out == ["OK COMMIT 115 35"], f"commit {out}")
    c.ok(p.handle("PARAMS 115") == ["PRM 0 Rate Hz", "PRM 1 Depth ms", "PRM 2 Mix pct", "END"], "custom params")
    c.ok(p.handle("FXLIST")[-2] == "FXL 115 WobbleVerb 3 1", "custom in FXLIST")
    errs, _ = validate_graph(BAD_NODE_GRAPH, CATALOGUE)
    c.ok(errs and errs[0] == "UNKNOWN_NODE lfo2", f"bad node: {errs}")
    cyc = json.loads(json.dumps(WOBBLE_VERB))
    cyc["connections"].append({"from": "rv.out", "to": "ch.in"})
    errs, _ = validate_graph(cyc, CATALOGUE)
    c.ok("CYCLE" in errs, f"cycle: {errs}")
    kind = json.loads(json.dumps(WOBBLE_VERB))
    kind["connections"][1] = {"from": "lfo.out", "to": "rv.in"}
    errs, _ = validate_graph(kind, CATALOGUE)
    c.ok(any(e.startswith("KIND_MISMATCH") for e in errs), f"kind: {errs}")
    heavy = json.loads(json.dumps(WOBBLE_VERB))
    heavy["nodes"].append({"id": "rv2", "type": "reverb", "params": {}})
    heavy["nodes"].append({"id": "p", "type": "pitch", "params": {}})
    errs, _ = validate_graph(heavy, CATALOGUE)
    c.ok(any(e.startswith("BUDGET") for e in errs), f"budget: {errs}")
    for prim in CATALOGUE["primitives"]:
        for l in prim_wire_lines(prim):
            c.ok(len(l.encode()) + 1 <= MAX_LINE_BYTES, f"PRIM line too long: {l}")
    c.ok(crc32(b"123456789") == 0xCBF43926, "crc32 check value")
    c.ok(len("ST 115 1 115 1 1 BYPASS_TAP 2000 1:99 1:99 1:99 1:99\n") <= 64, "ST worst case")
    c.ok(len("FXL 115 ABCDEFGHIJKLMNOP 99 1 1\n") <= 64, "FXL worst case")
    c.ok(len("DATA " + "A" * 48 + "\n") <= 64, "DATA worst case")
    c.ok(len("UPLOAD 115 ABCDEFGHIJKLMNOP 99999\n") <= 64, "UPLOAD worst case")
    return c.report("selftest")


def main(argv):
    if "--selftest" in argv:
        sys.exit(0 if selftest() else 1)
    if "--emit" in argv:
        out = argv[argv.index("--emit") + 1]
        doc = emit_vectors()
        with open(out, "w") as f:
            json.dump(doc, f, indent=1, ensure_ascii=False)
            f.write("\n")
        if "--prims" in argv:
            pp = argv[argv.index("--prims") + 1]
            with open(pp, "w") as f:
                json.dump(CATALOGUE, f, indent=1)
                f.write("\n")
            print(f"wrote {pp}")
        print(f"wrote {out}: {len(doc['exchanges'])} exchanges, {len(doc['events'])} events, "
              f"{len(doc['lines'])} lines, {len(doc['invalid'])} invalid, {len(doc['framing'])} framing, "
              f"{len(doc['commands'])} commands")
        sys.exit(0 if check_vectors(doc, label=out) else 1)
    if "--check" in argv:
        path = argv[argv.index("--check") + 1]
        with open(path) as f:
            doc = json.load(f)
        sys.exit(0 if check_vectors(doc, lenient_err="--lenient-err" in argv, label=path) else 1)
    print(__doc__)
    sys.exit(2)


if __name__ == "__main__":
    main(sys.argv[1:])
