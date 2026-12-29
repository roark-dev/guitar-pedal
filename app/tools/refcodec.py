#!/usr/bin/env python3
"""Reference implementation of the BTPedal v1 line protocol, in Python.

Why this exists: the Swift package cannot be compiled in the authoring environment, so
the parsing rules, the simulated pedal and the conformance vectors are mirrored here
(line by line with `LineParser.swift` and `MockPedal.swift`) and executed. It also
generates `app/vectors.draft.json` and validates any vectors file against the rules in
`protocol/PROTOCOL.md`.

Usage:
  refcodec.py --emit  <out.json>        write the draft vectors from the fixture
  refcodec.py --check <vectors.json>    validate a vectors file (exit 1 on failure)
  refcodec.py --check <vectors.json> --lenient-err   compare ERR lines by code only
                                          (for the firmware agent's file, whose texts
                                          will differ)
  refcodec.py --selftest                 run the built-in unit checks
"""
from __future__ import annotations

import json
import re
import sys
from dataclasses import dataclass, field

MAX_LINE_BYTES = 64
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,16}$")
KNOB_RANGE = range(1, 5)
UNASSIGNED = -1

# --------------------------------------------------------------------------- parser


def _int(tok: str):
    """Swift's Int(String): optional sign, decimal digits, nothing else."""
    if re.fullmatch(r"[+-]?[0-9]+", tok):
        return int(tok)
    return None


def _flag(tok: str):
    return {"0": 0, "1": 1}.get(tok)


def _map(parts):
    out = []
    for p in parts:
        v = _int(p)
        if v is None or v < UNASSIGNED:
            return None
        out.append(v)
    return out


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
            if len(rest) != 1 or (v := _int(rest[0])) is None or v < 0:
                return bad
            return {"kind": "ev_fx", "id": v}
        if kind == "MAP":
            if len(rest) != 2:
                return bad
            k, p = _int(rest[0]), _int(rest[1])
            if k is None or p is None or k not in KNOB_RANGE or p < UNASSIGNED:
                return bad
            return {"kind": "ev_map", "knob": k, "param": p}
        if kind == "BYPASS":
            if len(rest) != 1 or (f := _flag(rest[0])) is None:
                return bad
            return {"kind": "ev_bypass", "on": f}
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
        if len(args) != 3:
            return bad
        i, n = _int(args[0]), _int(args[2])
        if i is None or i < 0 or n is None or n < 0 or not NAME_RE.match(args[1]):
            return bad
        return {"kind": "fxl", "id": i, "name": args[1], "nparams": n}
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
        i = _int(args[0])
        if i is None or i < 0 or not NAME_RE.match(args[1]):
            return bad
        return {"kind": "fx", "id": i, "name": args[1]}
    if kw == "MAPS":
        if len(args) not in (3, 4) or (m := _map(args)) is None:
            return bad
        return {"kind": "maps", "map": m}
    if kw == "ST":
        if len(args) not in (6, 7):
            return bad
        fx, by, tempo = _int(args[0]), _flag(args[1]), _int(args[2])
        if fx is None or fx < 0 or by is None or tempo is None or tempo < 0:
            return bad
        m = _map(args[3:])
        if m is None:
            return bad
        return {"kind": "st", "fx": fx, "bypass": by, "tempo_ms": tempo, "map": m}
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
    if kw == "ESP":
        if len(args) != 2 or (r := _int(args[1])) is None:
            return bad
        return {"kind": "esp", "semver": args[0], "rssi": r}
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
    """Return wire bytes for a command object, or None if the app must refuse it.
    Mirrors Command.encoded()."""
    k = cmd["kind"]
    if k == "ping":
        line = "PING"
    elif k == "ver":
        line = "VER?"
    elif k == "fxlist":
        line = "FXLIST"
    elif k == "params":
        if cmd["fx"] < 0:
            return None
        line = f"PARAMS {cmd['fx']}"
    elif k == "fx":
        if cmd["fx"] < 0:
            return None
        line = f"FX {cmd['fx']}"
    elif k == "fxq":
        line = "FX?"
    elif k == "map":
        if cmd["knob"] not in KNOB_RANGE or cmd["param"] < UNASSIGNED:
            return None
        line = f"MAP {cmd['knob']} {cmd['param']}"
    elif k == "mapq":
        line = "MAP?"
    elif k == "state":
        line = "STATE?"
    elif k == "knobs":
        line = "KNOBS?"
    elif k == "esp":
        line = "ESP?"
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


# --------------------------------------------------------------------------- fixture / mock

V1_EFFECTS = [
    {"id": 0, "name": "Bypass", "params": []},
    {"id": 1, "name": "Delay", "params": [
        {"index": 0, "name": "Time", "unit": "ms"}, {"index": 1, "name": "Feedback", "unit": "pct"},
        {"index": 2, "name": "Mix", "unit": "pct"}, {"index": 3, "name": "Tone", "unit": "pct"}]},
    {"id": 2, "name": "Tremolo", "params": [
        {"index": 0, "name": "Rate", "unit": "Hz"}, {"index": 1, "name": "Depth", "unit": "pct"},
        {"index": 2, "name": "Shape", "unit": "pct"}, {"index": 3, "name": "Volume", "unit": "dB"}]},
    {"id": 3, "name": "Reverb", "params": [
        {"index": 0, "name": "Size", "unit": "pct"}, {"index": 1, "name": "Decay", "unit": "s"},
        {"index": 2, "name": "Damping", "unit": "pct"}, {"index": 3, "name": "Mix", "unit": "pct"},
        {"index": 4, "name": "PreDelay", "unit": "ms"}]},
    {"id": 4, "name": "Overdrive", "params": [
        {"index": 0, "name": "Drive", "unit": "pct"}, {"index": 1, "name": "Tone", "unit": "pct"},
        {"index": 2, "name": "Level", "unit": "dB"}, {"index": 3, "name": "Bass", "unit": "pct"}]},
    {"id": 5, "name": "Chorus", "params": [
        {"index": 0, "name": "Rate", "unit": "Hz"}, {"index": 1, "name": "Depth", "unit": "pct"},
        {"index": 2, "name": "Mix", "unit": "pct"}, {"index": 3, "name": "Voices", "unit": "-"}]},
]

FIXTURE = {
    "versions": {"seed3": "1.0.0", "esp32": "0.1.0"},
    "esp_rssi": -62,
    "effects": V1_EFFECTS,
    "initial_state": {"effect": 1, "bypass": 0, "tempo_ms": 0, "map": [0, 1, 2], "knobs": [500, 300, 700]},
}


@dataclass
class MockPedal:
    """Mirrors MockPedal.swift. `handle` returns reply + event lines without '\\n'."""

    effects: list = field(default_factory=lambda: json.loads(json.dumps(V1_EFFECTS)))
    seed3_version: str = "1.0.0"
    esp32_version: str = "0.1.0"
    effect_id: int = 1
    bypass: bool = False
    tempo_ms: int = 0
    knob_count: int = 3
    map: list = field(default_factory=lambda: [0, 1, 2])
    knobs: list = field(default_factory=lambda: [500, 300, 700])
    expression: int | None = None
    esp_rssi: int = -62
    emits_map_events_on_load: bool = False
    reports_expression: bool = False
    busy: bool = False
    seed3_absent: bool = False

    @classmethod
    def from_fixture(cls, fx: dict) -> "MockPedal":
        s = fx["initial_state"]
        return cls(effects=json.loads(json.dumps(fx["effects"])),
                   seed3_version=fx["versions"]["seed3"], esp32_version=fx["versions"]["esp32"],
                   effect_id=s["effect"], bypass=bool(s["bypass"]), tempo_ms=s["tempo_ms"],
                   knob_count=len(s["map"]), map=list(s["map"]), knobs=list(s["knobs"]),
                   esp_rssi=fx.get("esp_rssi", -62))

    def effect(self, i):
        return next((e for e in self.effects if e["id"] == i), None)

    def default_map(self, e):
        n = len(e["params"])
        return [i if i < n else UNASSIGNED for i in range(self.knob_count)]

    def load(self, i):
        e = self.effect(i)
        if e is None:
            return []
        self.effect_id = i
        self.map = self.default_map(e)
        out = [f"EV FX {i}"]
        if self.emits_map_events_on_load:
            out += [f"EV MAP {k + 1} {p}" for k, p in enumerate(self.map)]
        return out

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
            return [f"FXL {e['id']} {e['name']} {len(e['params'])}" for e in self.effects] + ["END"]
        if kw == "PARAMS":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG PARAMS needs <fxid>"]
            e = self.effect(i)
            if e is None:
                return [f"ERR NOFX no effect {i}"]
            return [f"PRM {p['index']} {p['name']} {p['unit']}" for p in e["params"]] + ["END"]
        if kw == "FX":
            if len(args) != 1 or (i := _int(args[0])) is None:
                return ["ERR BADARG FX needs <fxid>"]
            if self.effect(i) is None:
                return [f"ERR NOFX no effect {i}"]
            return [f"OK FX {i}"] + self.load(i)
        if kw == "FX?":
            if args:
                return ["ERR BADARG FX? takes no arguments"]
            e = self.effect(self.effect_id)
            return [f"FX {self.effect_id} {e['name'] if e else 'Unknown'}"]
        if kw == "MAP":
            if len(args) != 2 or (k := _int(args[0])) is None or (p := _int(args[1])) is None:
                return ["ERR BADARG MAP needs <knob> <paramidx>"]
            if not (1 <= k <= self.knob_count) or k > len(self.map):
                return [f"ERR BADARG knob must be 1-{self.knob_count}"]
            e = self.effect(self.effect_id)
            count = len(e["params"]) if e else 0
            if not (p == UNASSIGNED or 0 <= p < count):
                return [f"ERR NOPARAM effect has {count} params"]
            self.map[k - 1] = p
            return [f"OK MAP {k} {p}", f"EV MAP {k} {p}"]
        if kw == "MAP?":
            return ["MAPS " + " ".join(map(str, self.map))] if not args else ["ERR BADARG MAP? takes no arguments"]
        if kw == "STATE?":
            if args:
                return ["ERR BADARG STATE? takes no arguments"]
            three = " ".join(map(str, self.map[:3]))
            return [f"ST {self.effect_id} {1 if self.bypass else 0} {self.tempo_ms} {three}"]
        if kw == "KNOBS?":
            if args:
                return ["ERR BADARG KNOBS? takes no arguments"]
            vals = [str(v) for v in self.knobs[: self.knob_count]]
            if self.reports_expression and self.expression is not None:
                vals.append(str(self.expression))
            return ["KN " + " ".join(vals)]
        return [f"ERR BADCMD {kw[:16]}"]

    # on-pedal actions
    def toggle_bypass(self):
        self.bypass = not self.bypass
        return [f"EV BYPASS {1 if self.bypass else 0}"]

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


# --------------------------------------------------------------------------- vectors


def _ex(ident, tx, note=None):
    d = {"id": ident, "tx": tx}
    if note:
        d["note"] = note
    return d


EXCHANGE_SCRIPT = [
    _ex("ping", "PING\n"),
    _ex("ver", "VER?\n", "Seed3 sends `VER seed3 x`; bridge appends ` esp32 y` before forwarding"),
    _ex("esp", "ESP?\n", "answered by the bridge; never reaches the Seed3"),
    _ex("fxlist", "FXLIST\n"),
    _ex("params_delay", "PARAMS 1\n"),
    _ex("params_bypass_empty", "PARAMS 0\n", "zero parameters: END alone is a valid multi-line reply"),
    _ex("params_nofx", "PARAMS 9\n"),
    _ex("fx_query", "FX?\n"),
    _ex("state", "STATE?\n"),
    _ex("mapq", "MAP?\n"),
    _ex("knobs", "KNOBS?\n"),
    _ex("map_2_3", "MAP 2 3\n", "OK then EV MAP, in that order"),
    _ex("mapq_after_map", "MAP?\n"),
    _ex("map_unassign", "MAP 3 -1\n", "ASSUMPTION: -1 clears a knob; PROTOCOL.md only defines -1 in replies"),
    _ex("map_bad_knob", "MAP 5 0\n"),
    _ex("map_bad_param", "MAP 1 7\n"),
    _ex("map_bad_arity", "MAP 1\n"),
    _ex("fx_load_tremolo", "FX 2\n", "OK FX then EV FX; map resets to the effect's default"),
    _ex("mapq_after_load", "MAP?\n"),
    _ex("state_after_load", "STATE?\n"),
    _ex("fx_load_bypass", "FX 0\n"),
    _ex("mapq_bypass_unassigned", "MAP?\n", "effect with 0 params: every knob unassigned"),
    _ex("fx_nofx", "FX 42\n"),
    _ex("badcmd", "HELLO\n"),
    _ex("badcmd_lowercase", "ping\n", "keywords are case-sensitive"),
    _ex("badarg_ping", "PING 1\n"),
    _ex("fx_load_delay", "FX 1\n"),
    _ex("mapq_after_delay", "MAP?\n", "the app always re-reads MAP? after EV FX because EV MAP is not promised on load"),
    _ex("params_reverb", "PARAMS 3\n"),
    _ex("crlf_tolerated", "PING\r\n", "\\r before \\n is ignored"),
    _ex("params_bad_arity", "PARAMS\n"),
]

EVENT_LINES = [
    ("ev_fx", "EV FX 3\n"),
    ("ev_map", "EV MAP 1 2\n"),
    ("ev_map_unassigned", "EV MAP 3 -1\n"),
    ("ev_bypass_on", "EV BYPASS 1\n"),
    ("ev_bypass_off", "EV BYPASS 0\n"),
    ("ev_tap", "EV TAP 500\n"),
    ("ev_knob", "EV KNOB 2 512\n"),
    ("ev_knob_max", "EV KNOB 4 1000\n"),
    ("ev_knob_min", "EV KNOB 1 0\n"),
    ("ev_link", "EV LINK 1\n"),
    ("ev_unknown_kind", "EV FOO 1\n"),
]

STANDALONE_LINES = [
    ("ok_bare", "OK\n"),
    ("ok_fx", "OK FX 2\n"),
    ("err_no_text", "ERR BADCMD\n"),
    ("err_multiword", "ERR BUSY try again later\n"),
    ("ver_seed3_only", "VER seed3 1.0.0\n"),
    ("ver_empty", "VER\n"),
    ("ver_prerelease", "VER seed3 1.2.0-rc.1 esp32 0.1.0\n"),
    ("kn_four", "KN 1 2 3 4\n"),
    ("kn_five", "KN 1 2 3 4 5\n"),
    ("maps_four", "MAPS 0 1 2 3\n"),
    ("st_seven", "ST 1 1 500 0 1 2 3\n"),
    ("prm_no_unit", "PRM 0 Time\n"),
    ("unknown_keyword", "HELLO world\n"),
    ("double_space_tolerated", "EV  KNOB  2  512\n", "deliberately violates 'single spaces'; the app tolerates it on input"),
    ("value_out_of_range_parses", "EV KNOB 1 1200\n"),
    ("esp_rssi_negative", "ESP 0.1.0 -67\n"),
]

INVALID_LINES = [
    ("empty", "\n"),
    ("ev_alone", "EV\n"),
    ("ev_knob_nonint", "EV KNOB x 5\n"),
    ("ev_knob_zero", "EV KNOB 0 5\n"),
    ("ev_knob_five", "EV KNOB 5 5\n"),
    ("ev_knob_arity", "EV KNOB 1\n"),
    ("ev_bypass_two", "EV BYPASS 2\n"),
    ("ev_tap_negative", "EV TAP -5\n"),
    ("ev_fx_nonint", "EV FX abc\n"),
    ("ev_map_arity", "EV MAP 1\n"),
    ("kn_two", "KN 1 2\n"),
    ("kn_six", "KN 1 2 3 4 5 6\n"),
    ("kn_negative", "KN -1 2 3\n"),
    ("fxl_arity", "FXL 1 Delay\n"),
    ("fxl_bad_name", "FXL 1 Delay! 2\n"),
    ("fxl_name_17", "FXL 1 ThisNameIsTooLong1 2\n"),
    ("maps_two", "MAPS 0 1\n"),
    ("maps_five", "MAPS 0 1 2 3 4\n"),
    ("maps_minus_two", "MAPS -2 1 2\n"),
    ("st_short", "ST 1 0 500\n"),
    ("st_bypass_two", "ST 1 2 500 0 1 2\n"),
    ("esp_arity", "ESP 0.1.0\n"),
    ("esp_rssi_nonint", "ESP 0.1.0 abc\n"),
    ("ver_odd", "VER seed3\n"),
    ("fx_missing_name", "FX 1\n"),
    ("prm_nonint", "PRM x Time ms\n"),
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
    {"id": "crlf", "packets": ["OK FX 2\r\n"], "lines": ["OK FX 2"]},
    {"id": "blank_lines_dropped", "packets": ["\n\r\n", "END\n"], "lines": ["END"]},
    {"id": "byte_by_byte", "packets": list("EV TAP 500\n"), "lines": ["EV TAP 500"]},
    {"id": "partial_carried_over", "packets": ["PONG\nEV KN", "OB 2 1\n"], "lines": ["PONG", "EV KNOB 2 1"]},
    {"id": "mtu20_fxlist", "packets": None, "lines": None},  # filled below
    {"id": "max_length_64", "packets": [_pad_line("ERR BADARG ", 64) + "\n"], "lines": [_pad_line("ERR BADARG ", 64)], "overlong_count": 0},
    {"id": "overlong_65_still_delivered", "packets": [_pad_line("ERR BADARG ", 65) + "\n"], "lines": [_pad_line("ERR BADARG ", 65)], "overlong_count": 1},
    {"id": "no_terminator_yet", "packets": ["PON"], "lines": []},
]


def _fill_framing():
    text = "".join(l + "\n" for l in MockPedal().handle("FXLIST"))
    packets = [text[i:i + 20] for i in range(0, len(text), 20)]
    for f in FRAMING:
        if f["id"] == "mtu20_fxlist":
            f["packets"] = packets
            f["lines"] = text.rstrip("\n").split("\n")


_fill_framing()

COMMANDS = [
    ("ping", {"kind": "ping"}),
    ("ver", {"kind": "ver"}),
    ("fxlist", {"kind": "fxlist"}),
    ("params", {"kind": "params", "fx": 3}),
    ("fx", {"kind": "fx", "fx": 2}),
    ("fxq", {"kind": "fxq"}),
    ("map", {"kind": "map", "knob": 2, "param": 1}),
    ("map_knob4", {"kind": "map", "knob": 4, "param": 0}),
    ("map_unassign", {"kind": "map", "knob": 3, "param": -1}),
    ("mapq", {"kind": "mapq"}),
    ("state", {"kind": "state"}),
    ("knobs", {"kind": "knobs"}),
    ("esp", {"kind": "esp"}),
    ("raw", {"kind": "raw", "text": "HELLO"}),
    ("raw_max", {"kind": "raw", "text": "x" * 63}),
    # refused by the app:
    ("bad_map_knob0", {"kind": "map", "knob": 0, "param": 0}),
    ("bad_map_knob5", {"kind": "map", "knob": 5, "param": 0}),
    ("bad_map_param", {"kind": "map", "knob": 1, "param": -2}),
    ("bad_params_neg", {"kind": "params", "fx": -1}),
    ("bad_fx_neg", {"kind": "fx", "fx": -1}),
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
            d["nonconforming"] = entry[2]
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
    return {
        "_note": (
            "DRAFT written by the app agent from protocol/PROTOCOL.md because protocol/vectors.json "
            "did not exist yet. Generated by app/tools/refcodec.py --emit; the Swift tests load it. "
            "To be reconciled with the firmware agent's file. All strings are exact wire bytes "
            "including the terminator. 'exchanges' are stateful and must be replayed in order "
            "starting from 'fixture.initial_state'. 'parsed' objects use 0/1 for booleans."
        ),
        "protocol": {"name": "bt-pedal", "major": 1, "source": "protocol/PROTOCOL.md"},
        "fixture": FIXTURE,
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
            for f in self.failures:
                print("   -", f)
            return False
        print(f"[{label}] all {self.count} checks passed")
        return True


def _wire_ok(c: Check, s: str, where: str):
    c.ok(s.endswith("\n"), f"{where}: line must end with \\n: {s!r}")
    c.ok(len(s.encode()) <= MAX_LINE_BYTES, f"{where}: > {MAX_LINE_BYTES} bytes: {s!r}")
    c.ok(all(0x20 <= ord(ch) < 0x7F or ch in "\r\n" for ch in s), f"{where}: non-ASCII: {s!r}")
    body = s.rstrip("\r\n")
    c.ok("  " not in body, f"{where}: double space: {s!r}")
    c.ok(body == body.strip(" "), f"{where}: leading/trailing space: {s!r}")


def _norm_err(line: str) -> str:
    """ERR lines compared by code only when lenient."""
    t = line.rstrip("\r\n").split(" ")
    return " ".join(t[:2]) + "\n" if t and t[0] == "ERR" else line


def check_vectors(doc: dict, lenient_err=False, label="vectors") -> bool:
    c = Check()
    # --- exchanges, replayed through the Python mock from the fixture
    if "fixture" in doc and "exchanges" in doc:
        pedal = MockPedal.from_fixture(doc["fixture"])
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
            # replies must not look like events and vice versa
            for r in ex["rx"]:
                kind = parse_line(r)["kind"]
                c.ok(kind != "malformed", f"{where}: reply {r!r} is malformed")
    # --- single lines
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
    # --- framing
    for f in doc.get("framing", []):
        a = LineAssembler()
        got = []
        for pk in f["packets"]:
            got += a.feed(pk.encode())
        c.ok(got == f["lines"], f"framing {f['id']}: got {got!r}, expected {f['lines']!r}")
        if "overlong_count" in f:
            c.ok(a.overlong == f["overlong_count"], f"framing {f['id']}: overlong {a.overlong} != {f['overlong_count']}")
    # --- commands
    for v in doc.get("commands", []):
        wire = serialize_command(v["command"])
        if v.get("invalid"):
            c.ok(wire is None, f"command {v['id']}: should be refused, serialised to {wire!r}")
        else:
            c.ok(wire == v["line"], f"command {v['id']}: {wire!r} != {v['line']!r}")
            _wire_ok(c, v["line"], f"command {v['id']}")
    # --- fixture sanity against PROTOCOL.md naming rules
    for e in doc.get("fixture", {}).get("effects", []):
        c.ok(bool(NAME_RE.match(e["name"])), f"fixture effect name invalid: {e['name']}")
        for i, p in enumerate(e["params"]):
            c.ok(p["index"] == i, f"fixture {e['name']}: param index {p['index']} at position {i}")
            c.ok(bool(NAME_RE.match(p["name"])), f"fixture param name invalid: {p['name']}")
            c.ok(bool(NAME_RE.match(p["unit"])), f"fixture unit invalid (no %, use pct): {p['unit']}")
    return c.report(label)


def selftest() -> bool:
    c = Check()
    # assembler overflow guard
    a = LineAssembler(max_buffered=8)
    c.ok(a.feed(b"x" * 18) == [] and a.overflow == 2, "overflow guard")
    c.ok(a.feed(b"PONG\n") == ["PONG"], "resync after overflow")
    # utf-8 garbage does not crash
    c.ok(LineAssembler().feed(b"\xff\xfePONG\n")[0].endswith("PONG"), "lossy decode")
    # mock state machine
    m = MockPedal()
    c.ok(m.handle("FX 2") == ["OK FX 2", "EV FX 2"], "FX reply")
    c.ok(m.map == [0, 1, 2], "map reset on load")
    c.ok(m.handle("MAP 2 -1") == ["OK MAP 2 -1", "EV MAP 2 -1"], "unassign")
    c.ok(m.toggle_bypass() == ["EV BYPASS 1"], "bypass")
    c.ok(m.tap(500) == ["EV TAP 500"], "tap")
    c.ok(m.turn_knob(1, 1500) == ["EV KNOB 1 1000"], "clamp")
    c.ok(m.turn_knob(1, 1000) == [], "dedupe")
    m.emits_map_events_on_load = True
    c.ok(m.handle("FX 0") == ["OK FX 0", "EV FX 0", "EV MAP 1 -1", "EV MAP 2 -1", "EV MAP 3 -1"], "map events option")
    m.seed3_absent = True
    c.ok(m.handle("PING") == [] and m.handle("ESP?") == ["ESP 0.1.0 -62"], "seed3 absent")
    # every mock reply line in every exchange fits the 64-byte limit — including ERR texts
    doc = emit_vectors()
    longest = max((len(r.encode()), r) for ex in doc["exchanges"] for r in ex["rx"])
    c.ok(longest[0] <= MAX_LINE_BYTES, f"longest reply {longest}")
    # worst-case lines from the fixture: an FXL with a 16-char name and 2-digit counts
    c.ok(len("FXL 99 ABCDEFGHIJKLMNOP 99\n") <= 64, "FXL worst case")
    c.ok(len("PRM 99 ABCDEFGHIJKLMNOP ABCDEFGHIJKLMNOP\n") <= 64, "PRM worst case")
    c.ok(len("ST 99 1 60000 99 99 99\n") <= 64, "ST worst case")
    c.ok(len("KN 1000 1000 1000 1000 1000\n") <= 64, "KN worst case")
    c.ok(len("VER seed3 999.999.999-rc.99 esp32 999.999.999-rc.99\n") <= 64, "VER worst case")
    return c.report("selftest")


def main(argv):
    if "--selftest" in argv:
        sys.exit(0 if selftest() else 1)
    if "--emit" in argv:
        out = argv[argv.index("--emit") + 1]
        doc = emit_vectors()
        with open(out, "w") as f:
            json.dump(doc, f, indent=1)
            f.write("\n")
        print(f"wrote {out}: {len(doc['exchanges'])} exchanges, {len(doc['events'])} events, "
              f"{len(doc['lines'])} lines, {len(doc['invalid'])} invalid, {len(doc['framing'])} framing, "
              f"{len(doc['commands'])} commands")
        sys.exit(0 if check_vectors(doc, label=out) else 1)
    if "--check" in argv:
        path = argv[argv.index("--check") + 1]
        with open(path) as f:
            doc = json.load(f)
        ok = check_vectors(doc, lenient_err="--lenient-err" in argv, label=path)
        sys.exit(0 if ok else 1)
    print(__doc__)
    sys.exit(2)


if __name__ == "__main__":
    main(sys.argv[1:])
