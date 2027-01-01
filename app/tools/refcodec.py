#!/usr/bin/env python3
"""Python mirror of the app's protocol code, executed against the OFFICIAL vectors.

The Swift package cannot be compiled where this was written, so the parsing rules, the
command serializer, the line assembler, the simulated Seed3 + bridge and the graph
validator are mirrored here (with LineParser.swift, Command.swift, LineAssembler.swift,
MockPedal.swift, MockBridge.swift, GraphValidator.swift) and run against
protocol/vectors.json and protocol/primitives.json. If this passes, the Swift mock is
expected to reproduce every vector byte for byte (the Swift test suite replays the same
file).

Usage:
  refcodec.py --check <protocol dir>      run requests / events / framing / bridge / upload_example
  refcodec.py --selftest <protocol dir>   extra unit checks of the mirror
"""
from __future__ import annotations

import base64
import json
import os
import re
import sys
import zlib

MAX_LINE_BYTES = 64
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,16}$")
KNOB_RANGE = range(1, 6)   # pots 1-4 + the expression pedal as knob 5 (v1.1)
EXPRESSION_KNOB = 5
TEMPO_RANGE = range(100, 2001)
CUSTOM_IDS = range(100, 116)
CHUNK = 48
MODES = ("BYPASS_TAP", "AB")
CURVES = ("lin", "log", "exp", "enum", "db")

# --------------------------------------------------------------------------- helpers


def _int(tok):
    return int(tok) if re.fullmatch(r"[+-]?[0-9]+", tok) else None


def _num(tok):
    try:
        return float(tok)
    except ValueError:
        return None


def _flag(tok):
    return {"0": 0, "1": 1}.get(tok)


def _slot(tok):
    v = _int(tok)
    return v if v in (0, 1) else None


def _mapping(tok):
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
    """Mirror of PrimParamSpec.format: shortest plain decimal, up to 4 places."""
    v = float(v)
    if v == int(v) and abs(v) < 1e9:
        return str(int(v))
    return f"{v:.4f}".rstrip("0").rstrip(".")


# --------------------------------------------------------------------------- parser (mirror of LineParser.swift)


def parse_line(raw: str) -> dict:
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
            if len(rest) != 2 or (k := _int(rest[0])) is None or k not in KNOB_RANGE or (m := _mapping(rest[1])) is None:
                return bad
            return {"kind": "ev_map", "knob": k, "map": m}
        if kind == "TAP":
            if len(rest) != 1 or (v := _int(rest[0])) is None or v < 0:
                return bad
            return {"kind": "ev_tap", "tempo_ms": v}
        if kind == "KNOB":
            if len(rest) != 2 or (k := _int(rest[0])) is None or (v := _int(rest[1])) is None or k not in KNOB_RANGE or v < 0:
                return bad
            return {"kind": "ev_knob", "knob": k, "value": v}
        if kind == "LINK":
            if len(rest) != 1 or (f := _flag(rest[0])) is None:
                return bad
            return {"kind": "ev_link", "up": f}
        if kind == "EXP":  # v1.1
            if len(rest) != 1 or (f := _flag(rest[0])) is None:
                return bad
            return {"kind": "ev_exp", "plugged": f}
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
            if (c := _flag(args[4])) is None:
                return bad
            d["custom"] = c
        return d
    if kw == "PRM":
        # PRM <idx> <name> <unit> [<min> <max> <curve>]
        if len(args) not in (3, 6):
            return bad
        i = _int(args[0])
        if i is None or i < 0 or not NAME_RE.match(args[1]) or not _unit_ok(args[2]):
            return bad
        d = {"kind": "prm", "idx": i, "name": args[1], "unit": args[2]}
        if len(args) == 6:
            lo, hi = _num(args[3]), _num(args[4])
            if lo is None or hi is None or args[5] not in CURVES:
                return bad
            d.update({"min": lo, "max": hi, "curve": args[5]})
        return d
    if kw == "PRV":
        if len(args) != 3 or (i := _int(args[0])) is None or i < 0 or (j := _int(args[1])) is None or j < 0:
            return bad
        return {"kind": "prv", "idx": i, "i": j, "label": args[2]}
    if kw == "END":
        return {"kind": "end"} if not args else bad
    if kw == "OK":
        return {"kind": "ok", "args": args}
    if kw == "FX":
        if len(args) != 2 or (a := _int(args[0])) is None or a < 0 or (b := _int(args[1])) is None or b < 0:
            return bad
        return {"kind": "fx", "a": a, "b": b}
    if kw == "MAPS":
        if len(args) not in (3, 4, 5) or (m := _map(args)) is None:  # 5th = expression (v1.1)
            return bad
        return {"kind": "maps", "map": m}
    if kw == "ST":
        if len(args) not in (10, 11, 12):
            return bad
        fxa, ona, fxb, onb, byp = _int(args[0]), _flag(args[1]), _int(args[2]), _flag(args[3]), _flag(args[4])
        if None in (fxa, ona, fxb, onb, byp) or fxa < 0 or fxb < 0 or args[5] not in MODES:
            return bad
        tempo = _int(args[6])
        if tempo is None or tempo < 0 or (m := _map(args[7:])) is None:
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
    if kw == "EXP":  # v1.1: EXP <plugged> <value> <map>
        if len(args) != 3 or (f := _flag(args[0])) is None or (v := _int(args[1])) is None or v < 0 or (m := _mapping(args[2])) is None:
            return bad
        return {"kind": "exp", "plugged": f, "value": v, "map": m}
    if kw == "ESP":
        if len(args) != 2 or (r := _int(args[1])) is None:
            return bad
        return {"kind": "esp", "semver": args[0], "rssi": r}
    if kw == "PRIM":
        if len(args) != 4 or not NAME_RE.match(args[0]):
            return bad
        c, np_, npar = _int(args[1]), _int(args[2]), _int(args[3])
        if None in (c, np_, npar) or c < 0 or np_ < 0 or npar < 0:
            return bad
        return {"kind": "prim", "type": args[0], "cost": c, "nports": np_, "nparams": npar}
    if kw == "PORT":
        if len(args) != 4 or not NAME_RE.match(args[0]) or not args[1] or args[2] not in ("a", "c") or args[3] not in ("in", "out"):
            return bad
        return {"kind": "port", "type": args[0], "name": args[1], "pkind": args[2], "dir": args[3]}
    if kw == "PPAR":
        if len(args) != 6 or not NAME_RE.match(args[0]) or not args[1] or not _unit_ok(args[2]):
            return bad
        lo, hi, dflt = _num(args[3]), _num(args[4]), _num(args[5])
        if None in (lo, hi, dflt):
            return bad
        return {"kind": "ppar", "type": args[0], "name": args[1], "unit": args[2], "min": lo, "max": hi, "default": dflt}
    if kw == "PENUM":
        if len(args) != 3 or not NAME_RE.match(args[0]) or not args[1]:
            return bad
        vals = [v for v in args[2].split(",") if v]
        if not vals:
            return bad
        return {"kind": "penum", "type": args[0], "name": args[1], "values": vals}
    if kw == "BUDGET":
        if len(args) != 1 or (u := _int(args[0])) is None or u < 0:
            return bad
        return {"kind": "budget", "units": u}
    if kw == "GRAPH":
        if len(args) != 3 or (i := _int(args[0])) is None or i < 0 or (b := _int(args[1])) is None or b < 0 \
                or not re.fullmatch(r"(0[xX])?[0-9A-Fa-f]{1,8}", args[2]):
            return bad
        return {"kind": "graph", "id": i, "bytes": b, "crc32": args[2]}
    if kw == "ERR":
        if not args:
            return bad
        return {"kind": "err", "code": args[0], "text": " ".join(args[1:])}
    return {"kind": "unknown", "keyword": kw, "args": args}


def _unit_ok(u: str) -> bool:
    """Units are short printable tokens; `%` and `none` are normal (vectors)."""
    return 0 < len(u) <= 8 and all(0x21 <= ord(c) < 0x7F for c in u)


# --------------------------------------------------------------------------- assembler (mirror of LineAssembler.swift)


class LineAssembler:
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


# --------------------------------------------------------------------------- commands (mirror of Command.encoded)


def serialize_command(cmd: dict):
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
        if cmd["id"] not in CUSTOM_IDS or not NAME_RE.match(cmd["name"]) or not (2 <= cmd["bytes"] <= 4096):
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
    return None if len(wire) > MAX_LINE_BYTES else wire.decode()


# --------------------------------------------------------------------------- catalogue + validator (mirror of GraphValidator.swift)


def load_catalogue(protocol_dir):
    with open(os.path.join(protocol_dir, "primitives.json")) as f:
        return json.load(f)


def prim(cat, t):
    return next((p for p in cat["primitives"] if p["type"] == t), None)


def prim_ports(p):
    return [dict(x, dir="in") for x in p.get("inputs", [])] + ([dict(p["output"], dir="out")] if p.get("output") else [])


def validate_graph(g: dict, cat: dict, json_bytes=None):
    """(errors, cost) — errors as firmware-style reasons in GraphValidator.swift order."""
    lim = cat.get("limits", {})
    max_nodes = lim.get("max_nodes", 12)
    max_conns = lim.get("max_connections", 24)
    max_params = lim.get("max_params", 6)
    max_targets = lim.get("max_targets_per_param", 4)
    max_fan_in = lim.get("max_fan_in", 6)
    max_json = lim.get("max_json_bytes", 4096)
    node_id_max = lim.get("node_id_max_len", 15)
    errs = []
    if g.get("schema", 1) != 1:
        errs.append("SCHEMA schema")
    if not NAME_RE.match(str(g.get("name", ""))):
        errs.append("SCHEMA name")
    if json_bytes is not None and json_bytes > max_json:
        errs.append("SCHEMA too-big")
    nodes = g.get("nodes", [])
    if not nodes:
        errs.append("SCHEMA nodes")
    if len(nodes) > max_nodes:
        errs.append("TOO_MANY_NODES")
    seen, specs, cost = set(), {}, 0
    for n in nodes:
        nid = str(n.get("id", ""))
        if not re.fullmatch(r"[A-Za-z0-9_]{1,%d}" % node_id_max, nid) or nid in ("in", "out"):
            errs.append(f"SCHEMA node-id {nid}")
        if nid in seen:
            errs.append(f"SCHEMA duplicate-node {nid}")
        seen.add(nid)
        spec = prim(cat, n.get("type", ""))
        if spec is None:
            errs.append(f"UNKNOWN_NODE {n.get('type', '')}")
            continue
        specs[nid] = spec
        cost += spec["cost"]
        for key in sorted(n.get("params", {}) or {}):
            val = n["params"][key]
            ps = next((p for p in spec["params"] if p["name"] == key), None)
            if ps is None:
                errs.append(f"BAD_PARAM {nid}.{key}")
                continue
            if ps["unit"] == "enum":
                if not (isinstance(val, str) and val in ps.get("values", [])):
                    errs.append(f"BAD_PARAM {nid}.{key}")
            else:
                if isinstance(val, bool) or not isinstance(val, (int, float)) or not (ps["min"] <= val <= ps["max"]):
                    errs.append(f"BAD_PARAM {nid}.{key}")
    conns = g.get("connections", [])
    if len(conns) > max_conns:
        errs.append("SCHEMA connections")

    def resolve(text, is_source):
        if text == "in":
            if not is_source:
                errs.append("UNKNOWN_PORT in")
                return None
            return (None, "audio", "out")
        if text == "out":
            if is_source:
                errs.append("UNKNOWN_PORT out")
                return None
            return (None, "audio", "in")
        parts = str(text).split(".")
        if len(parts) != 2 or parts[0] not in seen:
            errs.append(f"UNKNOWN_PORT {text}")
            return None
        spec = specs.get(parts[0])
        if spec is None:
            return None
        port = next((p for p in prim_ports(spec) if p["name"] == parts[1]), None)
        if port is None or port["dir"] != ("out" if is_source else "in"):
            errs.append(f"UNKNOWN_PORT {text}")
            return None
        return (parts[0], port["kind"], port["dir"])

    edges, fan_in = {}, {}
    for c in conns:
        src = resolve(c.get("from"), True)
        dst = resolve(c.get("to"), False)
        if not src or not dst:
            continue
        if src[1] != dst[1]:
            errs.append(f"KIND_MISMATCH {c['from']} {c['to']}")
            continue
        if src[0] and dst[0]:
            edges.setdefault(src[0], set()).add(dst[0])
        fan_in[c["to"]] = fan_in.get(c["to"], 0) + 1
        if fan_in[c["to"]] == max_fan_in + 1:
            errs.append(f"SCHEMA fan-in {c['to']}")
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
        if colour.get(str(n.get("id")), 0) == 0:
            visit(str(n.get("id")))
    if cyclic:
        errs.append("CYCLE")
    params = g.get("params", [])
    if len(params) > max_params:
        errs.append("SCHEMA params")
    names = {}
    for p in params:
        name = str(p.get("name", ""))
        if not NAME_RE.match(name):
            errs.append(f"SCHEMA param-name {name}")
        if name in names:
            errs.append(f"SCHEMA duplicate-param {name}")
        names[name] = p
        if len(str(p.get("unit", "-")).encode()) > 8:
            errs.append(f"SCHEMA param-unit {name}")
        curve = p.get("curve", "lin")
        if curve not in CURVES:
            errs.append(f"BAD_PARAM {name} curve")   # firmware wording (vectors v1.1)
        if curve == "enum":
            if not p.get("values"):
                errs.append(f"SCHEMA param-values {name}")
        if not (p["min"] < p["max"]):
            errs.append(f"SCHEMA param-range {name}")
        if curve == "log" and p["min"] <= 0:
            errs.append(f"SCHEMA param-log {name}")
        d = p.get("default", p["min"])
        if not (p["min"] <= d <= p["max"]):
            errs.append(f"SCHEMA param-default {name}")
        targets = p.get("targets", [])
        if len(targets) > max_targets:
            errs.append(f"SCHEMA param-targets {name}")
        for t in targets:
            if t["node"] not in seen:
                errs.append(f"BAD_PARAM {t['node']}.{t['param']}")
                continue
            spec = specs.get(t["node"])
            if spec is None:
                continue
            ps = next((q for q in spec["params"] if q["name"] == t["param"]), None)
            if ps is None or ps["unit"] == "enum":
                errs.append(f"BAD_PARAM {t['node']}.{t['param']}")
    tempo = g.get("tempo")
    if tempo:
        tp = names.get(tempo.get("param"))
        if tp is None:
            errs.append("SCHEMA tempo-param")
        elif tp.get("unit") not in ("ms", "Hz"):
            errs.append("SCHEMA tempo-unit")
        if not tempo.get("divisions") or any(not (d > 0) for d in tempo["divisions"]):
            errs.append("SCHEMA tempo-divisions")
    if cost > cat["budget"]:
        errs.append(f"BUDGET {cost} {cat['budget']}")
    return errs, cost


def crc32(data: bytes) -> int:
    return zlib.crc32(data) & 0xFFFFFFFF


def b64_chunks(data: bytes):
    t = base64.b64encode(data).decode()
    return [t[i:i + CHUNK] for i in range(0, len(t), CHUNK)]


# --------------------------------------------------------------------------- simulated Seed3 (mirror of MockPedal.swift)

# Curves per built-in param (from vectors.json; primitives.json's builtin_effects have no curve).
BUILTIN_CURVES = {
    "Delay": ["log", "lin", "lin", "lin"],
    "Tremolo": ["log", "lin", "enum", "lin"],
    "Reverb": ["lin", "lin", "lin", "lin"],
    "Overdrive": ["exp", "log", "lin", "enum"],
    "Chorus": ["log", "lin", "lin", "lin"],
    # v1.1
    "Phaser": ["log", "lin", "lin", "enum"],
    "EQ": ["lin", "lin", "lin", "lin", "log"],
    "Comp": ["lin", "log", "log", "lin", "log"],
    "Boost": ["db", "lin", "lin"],
}


class Seed3:
    """Command handler of the pedal proper (UART side). State = vectors' factory_state."""

    def __init__(self, cat, seed3_version="0.1.0"):
        self.cat = cat
        self.version = seed3_version
        self.effects = []
        for e in cat["builtin_effects"]:
            curves = BUILTIN_CURVES.get(e["name"], ["lin"] * len(e["params"]))
            params = []
            for i, p in enumerate(e["params"]):
                params.append({"index": i, "name": p["name"], "unit": p["unit"], "min": p["min"], "max": p["max"],
                               "curve": curves[i] if i < len(curves) else "lin", "values": p.get("values")})
            self.effects.append({"id": e["id"], "name": e["name"], "uses_tempo": 1 if e["usesTempo"] else 0, "params": params})
        self.fx = [1, 0]
        self.on = [True, True]
        self.byp = False
        self.swmode = "BYPASS_TAP"
        self.tempo_ms = 0
        self.knobs = [500, 500, 500, 500]
        self.exp = 0
        self.exp_plugged = False
        self.exp_map = "-"          # v1.1: knob 5; never set by the default map
        self.map = ["0:0", "0:1", "0:2", "0:3"]
        self.graphs = {}
        self.upload = None
        self.pending_swap = set()
        self.assembler = LineAssembler()

    # --- lookups
    def summary(self, i):
        e = next((e for e in self.effects if e["id"] == i), None)
        if e:
            return e
        g = self.graphs.get(i)
        if g:
            return {"id": i, "name": g["name"], "uses_tempo": g["uses_tempo"], "params": g["params"]}
        return None

    def param_count(self, slot):
        e = self.summary(self.fx[slot]) if self.fx[slot] != 0 else None
        return len(e["params"]) if e else 0

    def default_map(self):
        na, nb = self.param_count(0), self.param_count(1)
        if na and nb:
            m = [f"0:{k}" if na > k else "-" for k in range(3)] + ["1:0"]
        elif na:
            m = [f"0:{k}" if na > k else "-" for k in range(4)]
        elif nb:
            m = [f"1:{k}" if nb > k else "-" for k in range(4)]
        else:
            m = ["-"] * 4
        return m

    # --- byte stream entry (framing vectors): lines >= 64 chars are rejected whole
    def feed(self, data: bytes):
        out = []
        for line in self.assembler.feed(data):
            if len(line.encode()) + 1 > MAX_LINE_BYTES:
                out.append("ERR BADCMD line-too-long")
            else:
                out += self.handle(line)
        return out

    # --- on-pedal actions
    def map_tokens(self):
        # One per pot, plus the expression pedal's only while assigned (v1.1).
        return self.map + ([self.exp_map] if self.exp_map != "-" else [])

    def load(self, slot, i):
        self.fx[slot] = i
        self.map = self.default_map()
        out = [f"EV FX {slot} {i}"] + [f"EV MAP {k + 1} {m}" for k, m in enumerate(self.map)]
        if self.exp_map != "-":     # FX clears knob 5 and says so only if it was assigned
            self.exp_map = "-"
            out.append(f"EV MAP {EXPRESSION_KNOB} -")
        return out

    def plug_expression(self, plugged, value=None):
        out = []
        if value is not None:
            self.exp = min(max(value, 0), 1000)
        if self.exp_plugged != plugged:
            self.exp_plugged = plugged
            out.append(f"EV EXP {1 if plugged else 0}")
        return out

    def set_on(self, slot, on):
        if self.on[slot] == on:
            return []
        self.on[slot] = on
        return [f"EV ON {slot} {1 if on else 0}"]

    def set_byp(self, on):
        if self.byp == on:
            return []
        self.byp = on
        return [f"EV BYP {1 if on else 0}"]

    def set_swmode(self, mode):
        out = []
        if self.swmode != mode:
            self.swmode = mode
            out.append(f"EV SWMODE {mode}")
        if mode == "AB":
            out += self.set_byp(False)
        return out

    def tap(self, ms):
        self.tempo_ms = ms
        return [f"EV TAP {ms}"]

    def turn_knob(self, k, v):
        v = min(max(v, 0), 1000)
        if k == EXPRESSION_KNOB:
            if not self.exp_plugged or self.exp == v:
                return []
            self.exp = v
            return [f"EV KNOB {k} {v}"]
        if self.knobs[k - 1] == v:
            return []
        self.knobs[k - 1] = v
        return [f"EV KNOB {k} {v}"]

    def set_map(self, k, token):
        if k == EXPRESSION_KNOB:
            self.exp_map = token
        else:
            self.map[k - 1] = token

    # --- commands
    def handle(self, raw: str):
        line = raw.rstrip("\r\n")
        tokens = [t for t in line.split(" ") if t]
        if not tokens:
            return []
        kw, args = tokens[0], tokens[1:]
        if kw != "FX":
            self.pending_swap.clear()

        if kw == "PING":
            return ["PONG"]
        if kw == "VER?":
            return [f"VER seed3 {self.version}"]
        if kw == "FXLIST":
            out = [f"FXL {e['id']} {e['name']} {len(e['params'])} {e['uses_tempo']}" for e in self.effects]
            for i in sorted(self.graphs):
                g = self.graphs[i]
                out.append(f"FXL {i} {g['name']} {len(g['params'])} {g['uses_tempo']}")
            return out + ["END"]
        if kw == "PARAMS":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG expected-PARAMS-<fxid>"]
            e = self.summary(i)
            if e is None:
                return ["ERR NOFX no-such-effect"]
            out = []
            for p in e["params"]:
                out.append(f"PRM {p['index']} {p['name']} {p['unit']} {fmt_num(p['min'])} {fmt_num(p['max'])} {p['curve']}")
                if p["curve"] == "enum":
                    for j, label in enumerate(p.get("values") or []):
                        out.append(f"PRV {p['index']} {j} {label}")
            return out + ["END"]
        if kw == "FX":
            if len(args) != 2 or _int(args[0]) is None or (i := _int(args[1])) is None:
                return ["ERR BADARG expected-FX-<slot>-<fxid>"]
            s = _slot(args[0])
            if s is None:
                return ["ERR NOSLOT slot-must-be-0-or-1"]
            if i != 0 and self.summary(i) is None:
                return ["ERR NOFX no-such-effect"]
            if s in self.pending_swap:
                return ["ERR BUSY slot-switching"]
            self.pending_swap.add(s)
            return [f"OK FX {s} {i}"] + self.load(s, i)
        if kw == "FX?":
            return [f"FX {self.fx[0]} {self.fx[1]}"]
        if kw == "ON":
            if len(args) != 2 or _int(args[0]) is None:
                return ["ERR BADARG expected-ON-<slot>-<0/1>"]
            s = _slot(args[0])
            if s is None:
                return ["ERR NOSLOT slot-must-be-0-or-1"]
            f = _flag(args[1])
            if f is None:
                return ["ERR BADARG expected-ON-<slot>-<0/1>"]
            return [f"OK ON {s} {f}"] + self.set_on(s, bool(f))
        if kw == "BYP":
            if len(args) != 1 or (f := _flag(args[0])) is None:
                return ["ERR BADARG expected-BYP-<0/1>"]
            if self.swmode == "AB":
                return ["ERR BADARG bypass-forced-off-in-AB-mode"]
            return [f"OK BYP {f}"] + self.set_byp(bool(f))
        if kw == "SWMODE":
            if len(args) != 1 or args[0] not in MODES:
                return ["ERR BADARG expected-SWMODE-BYPASS_TAP|AB"]
            return [f"OK SWMODE {args[0]}"] + self.set_swmode(args[0])
        if kw == "SWMODE?":
            return [f"SWMODE {self.swmode}"]
        if kw == "TEMPO":
            if len(args) != 1 or (ms := _int(args[0])) is None or ms not in TEMPO_RANGE:
                return ["ERR BADARG tempo-must-be-100-2000-ms"]
            return [f"OK TEMPO {ms}"] + self.tap(ms)
        if kw == "MAP":
            if len(args) == 2 and args[1] == "-" and (k := _int(args[0])) is not None:
                if k not in KNOB_RANGE:
                    return ["ERR BADARG knob-must-be-1-to-5"]
                self.set_map(k, "-")
                return [f"OK MAP {k} -", f"EV MAP {k} -"]
            if len(args) != 3 or (k := _int(args[0])) is None or _int(args[1]) is None or (p := _int(args[2])) is None:
                return ["ERR BADARG expected-MAP-<knob>-<slot>-<paramidx>"]
            if k not in KNOB_RANGE:
                return ["ERR BADARG knob-must-be-1-to-5"]
            s = _slot(args[1])
            if s is None:
                return ["ERR NOSLOT slot-must-be-0-or-1"]
            if p < 0 or p >= self.param_count(s):
                return ["ERR NOPARAM no-such-param-in-slot"]
            self.set_map(k, f"{s}:{p}")
            return [f"OK MAP {k} {s}:{p}", f"EV MAP {k} {s}:{p}"]
        if kw == "MAP?":
            return ["MAPS " + " ".join(self.map_tokens())]
        if kw == "STATE?":
            return [f"ST {self.fx[0]} {1 if self.on[0] else 0} {self.fx[1]} {1 if self.on[1] else 0} "
                    f"{1 if self.byp else 0} {self.swmode} {self.tempo_ms} " + " ".join(self.map_tokens())]
        if kw == "KNOBS?":
            return ["KN " + " ".join(str(v) for v in self.knobs) + f" {self.exp if self.exp_plugged else 0}"]
        if kw == "EXP?":   # v1.1
            return [f"EXP {1 if self.exp_plugged else 0} {self.exp if self.exp_plugged else 0} {self.exp_map}"]
        if kw == "PRIMS":
            return prims_lines(self.cat)
        if kw == "UPLOAD":
            if len(args) == 1 and args[0] == "ABORT":
                self.upload = None
                return ["OK ABORT"]
            if len(args) != 3 or (i := _int(args[0])) is None or (b := _int(args[2])) is None:
                return ["ERR BADARG expected-UPLOAD-<id>-<name>-<bytes>"]
            if i not in CUSTOM_IDS:
                return ["ERR BADARG id-must-be-100-115"]
            if not (2 <= b <= 4096):
                return ["ERR BADARG bytes-must-be-2-4096"]
            if i in self.fx:
                return ["ERR BUSY effect-loaded-in-a-slot"]
            self.upload = {"id": i, "name": args[1][:16], "bytes": b, "data": bytearray()}
            return [f"OK UPLOAD {i}"]
        if kw == "DATA":
            if self.upload is None:
                return ["ERR BADARG no-upload-in-progress"]
            if len(args) != 1 or len(args[0]) > CHUNK:
                return ["ERR BADARG chunk-longer-than-48"]
            try:
                chunk = base64.b64decode(args[0], validate=True)
            except Exception:
                self.upload = None
                return ["ERR BADARG bad-base64"]
            if len(self.upload["data"]) + len(chunk) > self.upload["bytes"]:
                return ["ERR BADARG more-data-than-declared"]
            self.upload["data"] += chunk
            return [f"OK DATA {len(self.upload['data'])}"]
        if kw == "COMMIT":
            if self.upload is None:
                return ["ERR BADARG no-upload-in-progress"]
            up, self.upload = self.upload, None
            if len(args) != 1 or not re.fullmatch(r"(0[xX])?[0-9A-Fa-f]{1,8}", args[0]):
                return ["ERR BADARG bad-crc32-hex"]
            crc = int(args[0], 16)
            data = bytes(up["data"])
            if len(data) != up["bytes"]:
                return ["ERR BADARG length-mismatch"]
            if crc32(data) != crc:
                return ["ERR BADARG crc-mismatch"]
            try:
                g = json.loads(data.decode())
                if not isinstance(g, dict):
                    raise ValueError
            except Exception:
                return ["ERR GRAPH PARSE at-0"]
            errs, cost = validate_graph(g, self.cat, json_bytes=len(data))
            if errs:
                return [f"ERR GRAPH {errs[0]}"]
            params = []
            for i, p in enumerate(g.get("params", [])):
                params.append({"index": i, "name": p["name"], "unit": p.get("unit", "none"), "min": p["min"], "max": p["max"],
                               "curve": p.get("curve", "lin"), "values": p.get("values")})
            self.graphs[up["id"]] = {"name": up["name"], "bytes": data, "crc": crc, "cost": cost, "params": params,
                                     "uses_tempo": 1 if g.get("tempo") else 0}
            return [f"OK COMMIT {up['id']} {cost}"]
        if kw == "DEL":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG expected-DEL-<id>"]
            if i not in self.graphs:
                return ["ERR NOFX no-such-effect"]
            if i in self.fx:
                return ["ERR BUSY effect-loaded-in-a-slot"]
            del self.graphs[i]
            return [f"OK DEL {i}"]
        if kw == "GRAPH?":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG expected-GRAPH?-<id>"]
            g = self.graphs.get(i)
            if g is None:
                return ["ERR NOFX no-such-effect"]
            return [f"GRAPH {i} {len(g['bytes'])} {g['crc']:08x}"]
        return ["ERR BADCMD unknown-command"]


def prims_lines(cat):
    out = []
    for p in cat["primitives"]:
        ports = prim_ports(p)
        out.append(f"PRIM {p['type']} {p['cost']} {len(ports)} {len(p['params'])}")
        for po in ports:
            out.append(f"PORT {p['type']} {po['name']} {'a' if po['kind'] == 'audio' else 'c'} {po['dir']}")
        for pa in p["params"]:
            out.append(f"PPAR {p['type']} {pa['name']} {pa['unit']} {fmt_num(pa['min'])} {fmt_num(pa['max'])} {fmt_num(pa['default'])}")
            if pa["unit"] == "enum":
                out.append(f"PENUM {p['type']} {pa['name']} {','.join(pa['values'])}")
    return out + [f"BUDGET {cat['budget']}", "END"]


# --------------------------------------------------------------------------- simulated bridge (mirror of MockBridge.swift)


class Bridge:
    def __init__(self, esp32_version="0.1.0", rssi=-61, connected=True, mtu=23):
        self.version = esp32_version
        self.rssi = rssi
        self.connected = connected
        self.mtu = mtu
        self.ble_in = LineAssembler()

    def from_ble(self, data: bytes):
        """Returns (lines to UART, lines to BLE). ESP? is answered locally."""
        to_uart, to_ble = [], []
        for line in self.ble_in.feed(data):
            if line.strip() == "ESP?":
                to_ble.append(f"ESP {self.version} {self.rssi}")
            else:
                to_uart.append(line)
        return to_uart, to_ble

    def from_uart(self, line: str):
        """Line from the Seed3 (no terminator) -> lines to BLE."""
        if not self.connected:
            return []
        if line.startswith("VER ") and " esp32 " not in (" " + line + " "):
            return [f"{line} esp32 {self.version}"]
        return [line]

    def packets(self, text: str):
        n = max(1, self.mtu - 3)
        return [text[i:i + n] for i in range(0, len(text), n)]


# --------------------------------------------------------------------------- checks


class Check:
    def __init__(self):
        self.failures, self.count = [], 0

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


def run_setup(pedal: Seed3, setup, doc):
    for s in setup:
        if s.startswith("@upload "):
            fx_id = int(s.split()[1])
            ex = doc["upload_example"]
            data = ex["json_compact"].encode()
            pedal.handle(f"UPLOAD {fx_id} {ex['name']} {len(data)}")
            for ch in b64_chunks(data):
                pedal.handle(f"DATA {ch}")
            pedal.handle(f"COMMIT {crc32(data):08x}")
        else:
            pedal.handle(s)


def check_official(protocol_dir: str) -> bool:
    c = Check()
    with open(os.path.join(protocol_dir, "vectors.json")) as f:
        doc = json.load(f)
    cat = load_catalogue(protocol_dir)
    c.ok(doc.get("knob_count") == 4, "knob_count is 4")

    # requests
    for r in doc["requests"]:
        pedal = Seed3(cat, doc["versions"]["seed3"])
        run_setup(pedal, r.get("setup", []), doc)
        # Some vectors describe physical state instead of commands ("knobs"/"exp").
        if "knobs" in r:
            pedal.knobs = list(r["knobs"])
        if "exp" in r:           # 'exp' in a vector = a pedal plugged in at that value
            pedal.exp = r["exp"]
            pedal.exp_plugged = True
        got = pedal.handle(r["in"])
        expected = r["out"].split("\n")[:-1] + [e.rstrip("\n") for e in r.get("events", [])]
        c.ok(got == expected, f"request '{r['name']}': got {got} expected {expected}")
        for line in got:
            p = parse_line(line)
            c.ok(p["kind"] != "malformed", f"request '{r['name']}': app parser rejects {line!r}")
            c.ok(len(line.encode()) + 1 <= MAX_LINE_BYTES, f"request '{r['name']}': line too long {line!r}")
    # events
    for e in doc["events"]:
        p = parse_line(e["line"])
        f = e["fields"]
        c.ok(p["kind"] == "ev_" + f["type"].lower(), f"event {e['line']!r}: parsed {p}")
        if f["type"] == "MAP":
            want = "-" if f["slot"] is None else f"{f['slot']}:{f['param']}"
            c.ok(p.get("map") == want, f"event {e['line']!r}: map {p.get('map')} != {want}")
    # framing (Seed3 side)
    for fr in doc["framing"]:
        pedal = Seed3(cat)
        got = []
        for ch in fr["chunks"]:
            got += pedal.feed(ch.encode())
        c.ok("".join(l + "\n" for l in got) == fr["out"], f"framing '{fr['name']}': got {got}")
    # bridge
    for b in doc["bridge"]:
        br = Bridge(doc["versions"]["esp32"], b.get("rssi", -61), b.get("connected", True), b.get("mtu", 23))
        if b["dir"] == "ble->uart" or b["dir"] == "ble->ble":
            chunks = b.get("in_chunks") or [b["in"]]
            to_uart, to_ble = [], []
            for ch in chunks:
                u, bl = br.from_ble(ch.encode())
                to_uart += u
                to_ble += bl
            c.ok("".join(l + "\n" for l in to_uart) == b["uart_out"], f"bridge '{b['name']}': uart {to_uart}")
            c.ok("".join(l + "\n" for l in to_ble) == b["ble_out"], f"bridge '{b['name']}': ble {to_ble}")
        elif b["dir"] == "uart->ble":
            lines = br.from_uart(b["in"].rstrip("\n"))
            text = "".join(l + "\n" for l in lines)
            c.ok(text == b["ble_out"], f"bridge '{b['name']}': ble {lines}")
            if "ble_packets" in b:
                c.ok(br.packets(text) == b["ble_packets"], f"bridge '{b['name']}': packets {br.packets(text)}")
        elif b["dir"] == "link":
            c.ok(b["uart_out"] == f"EV LINK {1 if b['connected'] else 0}\n", f"bridge '{b['name']}'")
    # upload example: CRC, chunking, validation and cost
    ex = doc["upload_example"]
    data = ex["json_compact"].encode()
    c.ok(len(data) == ex["bytes"], "upload_example bytes")
    c.ok(f"{crc32(data):08x}" == ex["crc32"], "upload_example crc32")
    c.ok(b64_chunks(data) == ex["chunks"], "upload_example chunks")
    errs, cost = validate_graph(json.loads(ex["json_compact"]), cat, len(data))
    c.ok(errs == [], f"upload_example validates: {errs}")
    commit = [r for r in doc["requests"] if r["in"].startswith("COMMIT") and "OK COMMIT" in r["out"]][0]
    c.ok(commit["out"].strip() == f"OK COMMIT {ex['id']} {cost}", f"upload_example cost {cost}")
    # wobbleverb.json example file parses and validates identically
    with open(os.path.join(protocol_dir, "examples", "wobbleverb.json")) as f:
        wv = json.load(f)
    c.ok(validate_graph(wv, cat)[0] == [], "examples/wobbleverb.json validates")
    c.ok(json.dumps(wv, separators=(",", ":"), ensure_ascii=False) == ex["json_compact"], "example file == json_compact")
    # every PRIMS line fits and parses
    for l in prims_lines(cat):
        c.ok(len(l.encode()) + 1 <= MAX_LINE_BYTES, f"PRIMS line too long: {l}")
        c.ok(parse_line(l)["kind"] != "malformed", f"PRIMS line unparseable: {l}")
    return c.report("protocol/vectors.json")


def selftest(protocol_dir: str) -> bool:
    c = Check()
    cat = load_catalogue(protocol_dir)
    a = LineAssembler(max_buffered=8)
    c.ok(a.feed(b"x" * 18) == [] and a.overflow == 2, "overflow guard")
    c.ok(a.feed(b"PONG\n") == ["PONG"], "resync after overflow")
    c.ok(crc32(b"123456789") == 0xCBF43926, "crc32 check value")
    p = Seed3(cat)
    c.ok(p.handle("FX 1 3") == ["OK FX 1 3", "EV FX 1 3", "EV MAP 1 0:0", "EV MAP 2 0:1", "EV MAP 3 0:2", "EV MAP 4 1:0"], "FX B")
    c.ok(p.handle("MAP?") == ["MAPS 0:0 0:1 0:2 1:0"], "map after FX")
    c.ok(p.handle("FX 1 3")[:1] == ["OK FX 1 3"], "pending swap cleared by MAP?")
    c.ok(p.handle("FX 1 2") == ["ERR BUSY slot-switching"], "busy same slot")
    c.ok(p.handle("FX 0 0")[:1] == ["OK FX 0 0"], "other slot not busy")
    c.ok(p.map == ["1:0", "1:1", "1:2", "1:3"], f"all knobs to B: {p.map}")
    c.ok(p.handle("BYP 1") == ["OK BYP 1", "EV BYP 1"], "byp")
    c.ok(p.handle("SWMODE AB") == ["OK SWMODE AB", "EV SWMODE AB", "EV BYP 0"], "AB order")
    c.ok(p.handle("SWMODE AB") == ["OK SWMODE AB"], "no event when unchanged")
    c.ok(p.handle("PARAMS 2")[2:6] == ["PRM 2 Shape none 0 2 enum", "PRV 2 0 Sine", "PRV 2 1 Tri", "PRV 2 2 Square"], "PRV lines")
    br = Bridge()
    c.ok(br.from_uart("VER seed3 0.1.0") == ["VER seed3 0.1.0 esp32 0.1.0"], "VER augmentation")
    c.ok(br.from_ble(b"ESP?\n") == ([], ["ESP 0.1.0 -61"]), "ESP? local")
    g = json.load(open(os.path.join(protocol_dir, "examples", "wobbleverb.json")))
    bad = json.loads(json.dumps(g))
    bad["tempo"]["param"] = "Mix"
    c.ok("SCHEMA tempo-unit" in validate_graph(bad, cat)[0], "tempo unit rule")
    big = json.loads(json.dumps(g))
    big["nodes"].append({"id": "rv2", "type": "reverb"})
    c.ok(validate_graph(big, cat)[0] == ["BUDGET 103 100"], f"budget: {validate_graph(big, cat)[0]}")
    for cmd in ({"kind": "map", "knob": 4, "slot": 1, "param": 0}, {"kind": "unmap", "knob": 2}, {"kind": "upload", "id": 100, "name": "WobbleVerb", "bytes": 1034}):
        c.ok(serialize_command(cmd) is not None, f"serialize {cmd}")
    c.ok(serialize_command({"kind": "upload", "id": 100, "name": "X", "bytes": 1}) is None, "bytes < 2 refused")
    return c.report("selftest")


def main(argv):
    if "--check" in argv:
        d = argv[argv.index("--check") + 1]
        sys.exit(0 if check_official(d) else 1)
    if "--selftest" in argv:
        d = argv[argv.index("--selftest") + 1]
        sys.exit(0 if selftest(d) else 1)
    print(__doc__)
    sys.exit(2)


if __name__ == "__main__":
    main(sys.argv[1:])
