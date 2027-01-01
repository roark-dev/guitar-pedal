#!/usr/bin/env python3
"""Generates protocol/vectors.json — the conformance vectors both the firmware
(C++) and the iPhone app (Swift) test suites load.

Run:  python3 -I firmware/tools/gen-vectors.py [prims_dump binary]
The expected replies are authored here from PROTOCOL.md / EFFECT_GRAPH.md and
the firmware's documented resolutions; the firmware test
(seed3/tests/test_protocol.cpp) replays every vector against the real parser.
"""
import base64
import json
import os
import subprocess
import sys
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SEED3_VER = "0.1.0"
ESP32_VER = "0.1.0"

# --- the upload example: the spec's WobbleVerb, compact ----------------------
with open(os.path.join(ROOT, "protocol", "examples", "wobbleverb.json")) as f:
    wobble = json.load(f)
wobble_compact = json.dumps(wobble, separators=(",", ":"))
wobble_bytes = wobble_compact.encode()
wobble_crc = zlib.crc32(wobble_bytes) & 0xFFFFFFFF
wobble_b64 = base64.b64encode(wobble_bytes).decode()
CHUNK = 48
wobble_chunks = [wobble_b64[i:i + CHUNK] for i in range(0, len(wobble_b64), CHUNK)]


def upload_lines(fx_id, name, data: bytes):
    b64 = base64.b64encode(data).decode()
    lines = [f"UPLOAD {fx_id} {name} {len(data)}"]
    lines += [f"DATA {b64[i:i + CHUNK]}" for i in range(0, len(b64), CHUNK)]
    lines.append(f"COMMIT {zlib.crc32(data) & 0xFFFFFFFF:08x}")
    return lines


def crc_hex(data: bytes):
    return f"{zlib.crc32(data) & 0xFFFFFFFF:08x}"


# --- PRIMS reply text, straight from the firmware table ----------------------
prims_text = None
if len(sys.argv) > 1 and os.path.exists(sys.argv[1]):
    prims_text = subprocess.run([sys.argv[1], "prims"], capture_output=True, text=True, check=True).stdout
if not prims_text:
    sys.exit("need the prims_dump binary as argv[1] to embed the PRIMS reply")

# --- helpers ----------------------------------------------------------------
L = lambda *lines: "".join(x + "\n" for x in lines)   # noqa: E731
DEFAULT_MAP_EVENTS_DELAY_ONLY = ["EV MAP 1 0:0\n", "EV MAP 2 0:1\n", "EV MAP 3 0:2\n", "EV MAP 4 0:3\n"]
DEFAULT_MAP_EVENTS_BOTH = ["EV MAP 1 0:0\n", "EV MAP 2 0:1\n", "EV MAP 3 0:2\n", "EV MAP 4 1:0\n"]
UNASSIGNED_MAP_EVENTS = ["EV MAP 1 -\n", "EV MAP 2 -\n", "EV MAP 3 -\n", "EV MAP 4 -\n"]

FXLIST_FACTORY = L("FXL 0 None 0 0", "FXL 1 Delay 4 1", "FXL 2 Tremolo 4 1", "FXL 3 Reverb 4 0",
                   "FXL 4 Overdrive 4 0", "FXL 5 Chorus 4 1",
                   "FXL 6 Phaser 4 1", "FXL 7 EQ 5 0", "FXL 8 Comp 5 0", "FXL 9 Boost 3 0", "END")
FXLIST_FIELDS = [{"id": 0, "name": "None", "nparams": 0, "usesTempo": 0},
                 {"id": 1, "name": "Delay", "nparams": 4, "usesTempo": 1},
                 {"id": 2, "name": "Tremolo", "nparams": 4, "usesTempo": 1},
                 {"id": 3, "name": "Reverb", "nparams": 4, "usesTempo": 0},
                 {"id": 4, "name": "Overdrive", "nparams": 4, "usesTempo": 0},
                 {"id": 5, "name": "Chorus", "nparams": 4, "usesTempo": 1},
                 {"id": 6, "name": "Phaser", "nparams": 4, "usesTempo": 1},
                 {"id": 7, "name": "EQ", "nparams": 5, "usesTempo": 0},
                 {"id": 8, "name": "Comp", "nparams": 5, "usesTempo": 0},
                 {"id": 9, "name": "Boost", "nparams": 3, "usesTempo": 0}]

requests = []


def req(name, inp, out, events=None, setup=None, knobs=None, exp=None, link=None, note=None, **extra):
    v = {"name": name, "in": inp + "\n", "out": out}
    if setup:
        v["setup"] = setup
    if knobs is not None:
        v["knobs"] = knobs
    if exp is not None:
        v["exp"] = exp
    if link is not None:
        v["link"] = link
    v["events"] = events or []
    if note:
        v["note"] = note
    v.update(extra)
    requests.append(v)


# Link / basics
req("ping", "PING", "PONG\n")
req("version (UART form; the ESP32 appends ' esp32 <ver>' on the BLE side)", "VER?", f"VER seed3 {SEED3_VER}\n",
    fields={"seed3": SEED3_VER})
req("unknown command", "HELLO", "ERR BADCMD unknown-command\n")
req("keywords are case-sensitive", "ping", "ERR BADCMD unknown-command\n")
req("ESP? never reaches the Seed3; if it does it is unknown", "ESP?", "ERR BADCMD unknown-command\n")
req("extra spaces are tolerated on input", "  PING  ", "PONG\n")

# FXLIST / PARAMS
req("effect list, factory firmware (v1.1: ids 6-9 added)", "FXLIST", FXLIST_FACTORY, fields={"effects": FXLIST_FIELDS})
req("params of Delay (PRM has 3 extra optional tokens: min max curve)", "PARAMS 1",
    L("PRM 0 Time ms 20 2000 log", "PRM 1 Feedback % 0 95 lin", "PRM 2 Mix % 0 100 lin", "PRM 3 Tone % 0 100 lin", "END"),
    fields={"params": [{"idx": 0, "name": "Time", "unit": "ms"}, {"idx": 1, "name": "Feedback", "unit": "%"},
                       {"idx": 2, "name": "Mix", "unit": "%"}, {"idx": 3, "name": "Tone", "unit": "%"}]})
req("params of Tremolo (enum param lists its labels with PRV lines)", "PARAMS 2",
    L("PRM 0 Rate Hz 0.5 15 log", "PRM 1 Depth % 0 100 lin", "PRM 2 Shape none 0 2 enum",
      "PRV 2 0 Sine", "PRV 2 1 Tri", "PRV 2 2 Square", "PRM 3 Level % 0 200 lin", "END"))
req("params of Reverb", "PARAMS 3",
    L("PRM 0 Size % 0 100 lin", "PRM 1 Damp % 0 100 lin", "PRM 2 Mix % 0 100 lin", "PRM 3 PreDelay ms 0 100 lin", "END"))
req("params of Overdrive", "PARAMS 4",
    L("PRM 0 Drive % 0 100 exp", "PRM 1 Tone Hz 700 8000 log", "PRM 2 Level % 0 100 lin",
      "PRM 3 Shape none 0 2 enum", "PRV 3 0 Soft", "PRV 3 1 Hard", "PRV 3 2 Tube", "END"))
req("params of Chorus", "PARAMS 5",
    L("PRM 0 Rate Hz 0.1 5 log", "PRM 1 Depth ms 0 8 lin", "PRM 2 Mix % 0 100 lin", "PRM 3 Feedback % 0 80 lin", "END"))
req("params of None is an empty list", "PARAMS 0", "END\n")
req("params of a missing effect", "PARAMS 42", "ERR NOFX no-such-effect\n")
req("params without an id", "PARAMS", "ERR BADARG expected-PARAMS-<fxid>\n")

# FX
req("load Reverb into B (default map: knobs 1-3 -> A, knob 4 -> B param 0)", "FX 1 3", "OK FX 1 3\n",
    ["EV FX 1 3\n"] + DEFAULT_MAP_EVENTS_BOTH)
req("empty slot A while B is empty: nothing left to map", "FX 0 0", "OK FX 0 0\n",
    ["EV FX 0 0\n"] + UNASSIGNED_MAP_EVENTS)
req("empty slot A while B holds Reverb: all four knobs go to B", "FX 0 0", "OK FX 0 0\n",
    ["EV FX 0 0\n", "EV MAP 1 1:0\n", "EV MAP 2 1:1\n", "EV MAP 3 1:2\n", "EV MAP 4 1:3\n"], setup=["FX 1 3"])
req("re-loading the same effect still resets the map", "FX 0 1", "OK FX 0 1\n",
    ["EV FX 0 1\n"] + DEFAULT_MAP_EVENTS_DELAY_ONLY, setup=["MAP 1 0 3"])
req("bad slot", "FX 2 1", "ERR NOSLOT slot-must-be-0-or-1\n")
req("negative slot", "FX -1 1", "ERR NOSLOT slot-must-be-0-or-1\n")
req("no such effect", "FX 0 99", "ERR NOFX no-such-effect\n")
req("missing argument", "FX 0", "ERR BADARG expected-FX-<slot>-<fxid>\n")
req("non-numeric argument", "FX A 1", "ERR BADARG expected-FX-<slot>-<fxid>\n")
req("second FX before the audio thread swapped the first one", "FX 1 2", "ERR BUSY slot-switching\n",
    setup=["FX 1 3"], no_audio_after_setup=True,
    note="only reproducible when two FX arrive within one audio block; the audio thread clears it within ~10 ms")
req("current effects, factory", "FX?", "FX 1 0\n", fields={"fxA": 1, "fxB": 0})
req("current effects after loading B", "FX?", "FX 1 5\n", setup=["FX 1 5"])

# ON / BYP / SWMODE / TEMPO
req("switch slot B off", "ON 1 0", "OK ON 1 0\n", ["EV ON 1 0\n"])
req("switching a slot to the state it already has: no event", "ON 1 1", "OK ON 1 1\n")
req("ON needs 0 or 1", "ON 0 2", "ERR BADARG expected-ON-<slot>-<0/1>\n")
req("ON bad slot", "ON 3 1", "ERR NOSLOT slot-must-be-0-or-1\n")
req("bypass on", "BYP 1", "OK BYP 1\n", ["EV BYP 1\n"])
req("bypass already off: no event", "BYP 0", "OK BYP 0\n")
req("bypass is refused in AB mode", "BYP 1", "ERR BADARG bypass-forced-off-in-AB-mode\n", setup=["SWMODE AB"])
req("BYP argument", "BYP 2", "ERR BADARG expected-BYP-<0/1>\n")
req("switch to AB mode", "SWMODE AB", "OK SWMODE AB\n", ["EV SWMODE AB\n"])
req("switching to AB forces bypass off", "SWMODE AB", "OK SWMODE AB\n", ["EV SWMODE AB\n", "EV BYP 0\n"], setup=["BYP 1"])
req("mode already set: no event", "SWMODE BYPASS_TAP", "OK SWMODE BYPASS_TAP\n")
req("unknown mode", "SWMODE FOO", "ERR BADARG expected-SWMODE-BYPASS_TAP|AB\n")
req("mode query, factory", "SWMODE?", "SWMODE BYPASS_TAP\n", fields={"swmode": "BYPASS_TAP"})
req("mode query in AB", "SWMODE?", "SWMODE AB\n", setup=["SWMODE AB"])
req("tempo from the app", "TEMPO 500", "OK TEMPO 500\n", ["EV TAP 500\n"])
req("tempo too fast", "TEMPO 50", "ERR BADARG tempo-must-be-100-2000-ms\n")
req("tempo too slow", "TEMPO 2001", "ERR BADARG tempo-must-be-100-2000-ms\n")
req("tempo not a number", "TEMPO fast", "ERR BADARG tempo-must-be-100-2000-ms\n")

# MAP
req("map knob 1 to A param 2", "MAP 1 0 2", "OK MAP 1 0:2\n", ["EV MAP 1 0:2\n"])
req("map knob 4 to B param 0 while B is empty", "MAP 4 1 0", "ERR NOPARAM no-such-param-in-slot\n")
req("map to a param index past the end", "MAP 1 0 4", "ERR NOPARAM no-such-param-in-slot\n")
req("unassign a knob with '-'", "MAP 2 -", "OK MAP 2 -\n", ["EV MAP 2 -\n"])
req("knob out of range (v1.1: 5 is the expression pedal, 6 is the first bad one)", "MAP 6 0 0", "ERR BADARG knob-must-be-1-to-5\n")
req("knob 0 does not exist (knobs are 1-based)", "MAP 0 0 0", "ERR BADARG knob-must-be-1-to-5\n")
req("map bad slot", "MAP 1 2 0", "ERR NOSLOT slot-must-be-0-or-1\n")
req("map missing param", "MAP 1 0", "ERR BADARG expected-MAP-<knob>-<slot>-<paramidx>\n")
req("map query, factory (four knobs)", "MAP?", "MAPS 0:0 0:1 0:2 0:3\n",
    fields={"maps": [[0, 0], [0, 1], [0, 2], [0, 3]]})
req("map query after loading B", "MAP?", "MAPS 0:0 0:1 0:2 1:0\n", setup=["FX 1 3"])
req("map query with an unassigned knob", "MAP?", "MAPS 0:0 - 0:2 0:3\n", setup=["MAP 2 -"],
    fields={"maps": [[0, 0], None, [0, 2], [0, 3]]})

# STATE / KNOBS
req("state snapshot, factory", "STATE?", "ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3\n",
    fields={"fxA": 1, "onA": 1, "fxB": 0, "onB": 1, "byp": 0, "swmode": "BYPASS_TAP", "tempo_ms": 0,
            "maps": [[0, 0], [0, 1], [0, 2], [0, 3]]})
req("state snapshot after changes", "STATE?", "ST 1 1 3 0 0 AB 500 0:0 0:1 0:2 1:0\n",
    setup=["FX 1 3", "ON 1 0", "TEMPO 500", "SWMODE AB"],
    fields={"fxA": 1, "onA": 1, "fxB": 3, "onB": 0, "byp": 0, "swmode": "AB", "tempo_ms": 500,
            "maps": [[0, 0], [0, 1], [0, 2], [1, 0]]})
req("state snapshot with bypass on", "STATE?", "ST 1 1 0 1 1 BYPASS_TAP 0 0:0 0:1 0:2 0:3\n", setup=["BYP 1"])
req("knob positions (four knobs, then the expression value)", "KNOBS?", "KN 500 500 500 500 0\n",
    fields={"knobs": [500, 500, 500, 500], "exp": 0})
req("knob positions after moving", "KNOBS?", "KN 0 250 1000 777 123\n", knobs=[0, 250, 1000, 777], exp=123,
    fields={"knobs": [0, 250, 1000, 777], "exp": 123})

# PRIMS
req("primitive catalogue (multi-line per primitive; see note)", "PRIMS", prims_text,
    note="PRIM <type> <cost> <nports> <nparams>; PORT <type> <name> <a|c> <in|out>; "
         "PPAR <type> <name> <unit> <min> <max> <default>; PENUM <type> <name> <v1,v2,...>; BUDGET <n>; END. "
         "The one-line form in EFFECT_GRAPH.md cannot fit the 64-byte frame; protocol/primitives.json has the same data.")

# Upload / custom graphs
req("begin an upload", "UPLOAD 100 WobbleVerb 1034", "OK UPLOAD 100\n")
req("upload id out of range", "UPLOAD 99 X 10", "ERR BADARG id-must-be-100-115\n")
req("upload too big", "UPLOAD 100 X 5000", "ERR BADARG bytes-must-be-2-4096\n")
req("upload bad name", "UPLOAD 100 has/slash 10", "OK UPLOAD 100\n",
    note="the UPLOAD name is informational; the JSON 'name' is validated at COMMIT")
req("upload refused while that id is loaded in a slot", "UPLOAD 100 X 10", "ERR BUSY effect-loaded-in-a-slot\n",
    setup=["@upload 100", "FX 0 100"])
req("abort", "UPLOAD ABORT", "OK ABORT\n")
req("data without an upload", "DATA YWJj", "ERR BADARG no-upload-in-progress\n")
req("data chunk accepted", "DATA YWJj", "OK DATA 3\n", setup=["UPLOAD 100 T 3"])
req("data chunk accumulates", "DATA YWJj", "OK DATA 6\n", setup=["UPLOAD 100 T 6", "DATA YWJj"])
req("bad base64 aborts the upload", "DATA !!!!", "ERR BADARG bad-base64\n", setup=["UPLOAD 100 T 3"])
req("more data than declared", "DATA YWJj", "ERR BADARG more-data-than-declared\n", setup=["UPLOAD 100 T 2"])
req("chunk longer than 48 chars", "DATA " + "A" * 52, "ERR BADARG chunk-longer-than-48\n", setup=["UPLOAD 100 T 100"])
req("commit without an upload", "COMMIT 00000000", "ERR BADARG no-upload-in-progress\n")
req("commit before all bytes arrived", "COMMIT 00000000", "ERR BADARG length-mismatch\n",
    setup=["UPLOAD 100 T 10", "DATA YWJj"])
req("commit with the wrong crc", "COMMIT 00000000", "ERR BADARG crc-mismatch\n", setup=["UPLOAD 100 T 3", "DATA YWJj"])
req("commit with a bad crc token", "COMMIT xyz", "ERR BADARG bad-crc32-hex\n", setup=["UPLOAD 100 T 3", "DATA YWJj"])
req("commit of bytes that are not JSON", f"COMMIT {crc_hex(b'abc')}", "ERR GRAPH PARSE at-0\n",
    setup=["UPLOAD 100 T 3", "DATA YWJj"])
req("commit the WobbleVerb example (cost 10+1+45+2)", f"COMMIT {wobble_crc:08x}", "OK COMMIT 100 58\n",
    setup=["UPLOAD 100 WobbleVerb 1034"] + [f"DATA {c}" for c in wobble_chunks])
budget_json = b'{"schema":1,"name":"Big","nodes":[{"id":"r1","type":"reverb"},{"id":"r2","type":"reverb"},{"id":"d","type":"delay"}],"connections":[]}'
req("commit a graph over budget", upload_lines(101, "Big", budget_json)[-1], "ERR GRAPH BUDGET 110 100\n",
    setup=upload_lines(101, "Big", budget_json)[:-1])
unknown_json = b'{"schema":1,"name":"Bad","nodes":[{"id":"x","type":"warp"}],"connections":[]}'
req("commit a graph with an unknown node type", upload_lines(101, "Bad", unknown_json)[-1], "ERR GRAPH UNKNOWN_NODE warp\n",
    setup=upload_lines(101, "Bad", unknown_json)[:-1])
kind_json = b'{"schema":1,"name":"Bad","nodes":[{"id":"l","type":"lfo"}],"connections":[{"from":"l.out","to":"out"}]}'
req("commit a graph with a control->audio connection", upload_lines(101, "Bad", kind_json)[-1],
    "ERR GRAPH KIND_MISMATCH l.out out\n", setup=upload_lines(101, "Bad", kind_json)[:-1])
cycle_json = b'{"schema":1,"name":"Bad","nodes":[{"id":"a","type":"gain"},{"id":"b","type":"gain"}],"connections":[{"from":"a.out","to":"b.in"},{"from":"b.out","to":"a.in"}]}'
req("commit a graph with a cycle", upload_lines(101, "Bad", cycle_json)[-1], "ERR GRAPH CYCLE\n",
    setup=upload_lines(101, "Bad", cycle_json)[:-1])
req("graph query after an upload", "GRAPH? 100", f"GRAPH 100 1034 {wobble_crc:08x}\n", setup=["@upload 100"],
    fields={"id": 100, "bytes": 1034, "crc32": f"{wobble_crc:08x}"})
req("graph query for an empty id", "GRAPH? 101", "ERR NOFX no-such-effect\n")
req("graph query for a built-in", "GRAPH? 1", "ERR NOFX no-such-effect\n")
req("effect list includes the custom effect", "FXLIST", FXLIST_FACTORY[:-4] + "FXL 100 WobbleVerb 3 1\nEND\n",
    setup=["@upload 100"])
req("params of a custom effect", "PARAMS 100",
    L("PRM 0 Rate Hz 0.1 8 log", "PRM 1 Depth ms 0 10 lin", "PRM 2 Mix % 0 100 lin", "END"), setup=["@upload 100"])
req("load a custom effect into A (3 params: knob 4 stays free)", "FX 0 100", "OK FX 0 100\n",
    ["EV FX 0 100\n", "EV MAP 1 0:0\n", "EV MAP 2 0:1\n", "EV MAP 3 0:2\n", "EV MAP 4 -\n"], setup=["@upload 100"])
req("delete a custom effect", "DEL 100", "OK DEL 100\n", setup=["@upload 100"])
req("delete refused while loaded", "DEL 100", "ERR BUSY effect-loaded-in-a-slot\n", setup=["@upload 100", "FX 0 100"])
req("delete something that is not there", "DEL 100", "ERR NOFX no-such-effect\n")
req("delete a built-in", "DEL 1", "ERR NOFX no-such-effect\n")

# ---- v1.1 (2026-12-31, chunk 10): expression pedal = knob 5, new built-ins -----
# Vectors above this line are the v1 set; they are byte-identical except the
# four whose content is the catalogue itself (FXLIST x2, PRIMS) and the two
# "knob out of range" texts (MAP 5 became legal).
req("params of Phaser (v1.1)", "PARAMS 6",
    L("PRM 0 Rate Hz 0.1 8 log", "PRM 1 Depth % 0 100 lin", "PRM 2 Regen % 0 90 lin",
      "PRM 3 Stages none 0 2 enum", "PRV 3 0 4", "PRV 3 1 6", "PRV 3 2 8", "END"))
req("params of EQ (v1.1; five params: the fifth is reachable through MAP / the expression pedal)", "PARAMS 7",
    L("PRM 0 Low dB -15 15 lin", "PRM 1 Mid dB -15 15 lin", "PRM 2 High dB -15 15 lin",
      "PRM 3 Level % 0 200 lin", "PRM 4 MidFreq Hz 200 3000 log", "END"))
req("params of Comp (v1.1; Attack is the fifth param)", "PARAMS 8",
    L("PRM 0 Threshold dB -60 0 lin", "PRM 1 Ratio none 1 20 log", "PRM 2 Release ms 10 1000 log",
      "PRM 3 Makeup dB 0 24 lin", "PRM 4 Attack ms 0.1 100 log", "END"))
req("params of Boost (v1.1; the 'db' curve: shown in dB, the node gets linear gain)", "PARAMS 9",
    L("PRM 0 Gain dB 0 20 db", "PRM 1 Tilt % -100 100 lin", "PRM 2 Level % 0 100 lin", "END"))
req("load a 5-param effect: knobs take params 0-3, the fifth stays free for MAP 5", "FX 0 7", "OK FX 0 7\n",
    ["EV FX 0 7\n"] + DEFAULT_MAP_EVENTS_DELAY_ONLY)
req("load Boost (3 params): knob 4 unassigned", "FX 0 9", "OK FX 0 9\n",
    ["EV FX 0 9\n", "EV MAP 1 0:0\n", "EV MAP 2 0:1\n", "EV MAP 3 0:2\n", "EV MAP 4 -\n"])
req("map the expression pedal (knob 5) to A param 2", "MAP 5 0 2", "OK MAP 5 0:2\n", ["EV MAP 5 0:2\n"])
req("map the expression pedal to a 5-param effect's fifth param", "MAP 5 0 4", "OK MAP 5 0:4\n", ["EV MAP 5 0:4\n"],
    setup=["FX 0 7"])
req("expression pedal to an empty slot", "MAP 5 1 0", "ERR NOPARAM no-such-param-in-slot\n")
req("unassign the expression pedal", "MAP 5 -", "OK MAP 5 -\n", ["EV MAP 5 -\n"], setup=["MAP 5 0 2"])
req("map query: the expression token appears only while knob 5 is assigned", "MAP?", "MAPS 0:0 0:1 0:2 0:3 0:2\n",
    setup=["MAP 5 0 2"], fields={"maps": [[0, 0], [0, 1], [0, 2], [0, 3], [0, 2]]})
req("map query after unassigning knob 5: back to four tokens", "MAP?", "MAPS 0:0 0:1 0:2 0:3\n",
    setup=["MAP 5 0 2", "MAP 5 -"], fields={"maps": [[0, 0], [0, 1], [0, 2], [0, 3]]})
req("state snapshot with the expression pedal mapped (12 tokens)", "STATE?", "ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3 0:2\n",
    setup=["MAP 5 0 2"],
    fields={"fxA": 1, "onA": 1, "fxB": 0, "onB": 1, "byp": 0, "swmode": "BYPASS_TAP", "tempo_ms": 0,
            "maps": [[0, 0], [0, 1], [0, 2], [0, 3], [0, 2]]})
req("FX resets the expression map too and says so (only when it was assigned)", "FX 1 3", "OK FX 1 3\n",
    ["EV FX 1 3\n"] + DEFAULT_MAP_EVENTS_BOTH + ["EV MAP 5 -\n"], setup=["MAP 5 0 2"])
req("expression query, nothing plugged", "EXP?", "EXP 0 0 -\n", fields={"plugged": 0, "value": 0, "map": None})
req("expression query, pedal plugged at 35 % and mapped ('exp' in a vector = plugged at that value)", "EXP?",
    "EXP 1 350 0:2\n", setup=["MAP 5 0 2"], exp=350, fields={"plugged": 1, "value": 350, "map": [0, 2]})
req("knob positions with a pedal plugged in: the last value is the expression", "KNOBS?", "KN 500 500 500 500 350\n",
    exp=350, fields={"knobs": [500, 500, 500, 500], "exp": 350})
req("a gain node may now go to 10 (+20 dB)",
    upload_lines(102, "Loud", b'{"schema":1,"name":"Loud","nodes":[{"id":"g","type":"gain","params":{"gain":10}}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}]}')[-1],
    "OK COMMIT 102 2\n",
    setup=upload_lines(102, "Loud", b'{"schema":1,"name":"Loud","nodes":[{"id":"g","type":"gain","params":{"gain":10}}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}]}')[:-1])
phaser_json = b'{"schema":1,"name":"Ph","nodes":[{"id":"l","type":"lfo"},{"id":"p","type":"phaser","params":{"stages":6}}],"connections":[{"from":"in","to":"p.in"},{"from":"l.out","to":"p.mod"},{"from":"p.out","to":"out"}]}'
req("a custom phaser graph commits with the catalogue costs (lfo 1 + phaser 16)", upload_lines(103, "Ph", phaser_json)[-1],
    "OK COMMIT 103 17\n", setup=upload_lines(103, "Ph", phaser_json)[:-1])
eq_json = b'{"schema":1,"name":"Eq","nodes":[{"id":"a","type":"shelf","params":{"type":"high","freq_hz":3000,"gain_db":6}},{"id":"b","type":"peq","params":{"freq_hz":800,"q":2,"gain_db":-6}},{"id":"c","type":"comp"},{"id":"d","type":"gate"}],"connections":[{"from":"in","to":"a.in"},{"from":"a.out","to":"b.in"},{"from":"b.out","to":"c.in"},{"from":"c.out","to":"d.in"},{"from":"d.out","to":"out"}]}'
req("shelf + peq + comp + gate in one graph (3+3+4+3)", upload_lines(104, "Eq", eq_json)[-1], "OK COMMIT 104 13\n",
    setup=upload_lines(104, "Eq", eq_json)[:-1])
bad_db = b'{"schema":1,"name":"Bad","nodes":[{"id":"g","type":"gain"}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}],"params":[{"name":"X","min":0,"max":1,"curve":"sqrt","targets":[{"node":"g","param":"gain"}]}]}'
req("unknown curve is still rejected ('db' is the only v1.1 addition)", upload_lines(105, "Bad", bad_db)[-1],
    "ERR GRAPH BAD_PARAM X curve\n", setup=upload_lines(105, "Bad", bad_db)[:-1])
req("filter type allpass is accepted (v1.1)",
    upload_lines(106, "Ap", b'{"schema":1,"name":"Ap","nodes":[{"id":"f","type":"filter","params":{"type":"allpass"}}],"connections":[{"from":"in","to":"f.in"},{"from":"f.out","to":"out"}]}')[-1],
    "OK COMMIT 106 4\n",
    setup=upload_lines(106, "Ap", b'{"schema":1,"name":"Ap","nodes":[{"id":"f","type":"filter","params":{"type":"allpass"}}],"connections":[{"from":"in","to":"f.in"},{"from":"f.out","to":"out"}]}')[:-1])

# Events the app must parse (with the parsed meaning for the Swift tests)
events = [
    {"line": "EV FX 1 100\n", "fields": {"type": "FX", "slot": 1, "fx": 100}, "when": "effect in a slot changed (phone or on-pedal); followed by EV MAP for every knob"},
    {"line": "EV ON 0 1\n", "fields": {"type": "ON", "slot": 0, "on": 1}, "when": "slot switched on/off by footswitch, hold gesture or ON"},
    {"line": "EV BYP 1\n", "fields": {"type": "BYP", "on": 1}, "when": "global bypass toggled (left footswitch in BYPASS_TAP, or BYP)"},
    {"line": "EV SWMODE AB\n", "fields": {"type": "SWMODE", "mode": "AB"}, "when": "footswitch mode changed"},
    {"line": "EV MAP 4 1:0\n", "fields": {"type": "MAP", "knob": 4, "slot": 1, "param": 0}, "when": "mapping changed, including defaults after FX"},
    {"line": "EV MAP 2 -\n", "fields": {"type": "MAP", "knob": 2, "slot": None, "param": None}, "when": "knob unassigned"},
    {"line": "EV TAP 500\n", "fields": {"type": "TAP", "tempo_ms": 500}, "when": "new tempo from footswitch (avg of last 3 taps), encoder, ext switch or TEMPO"},
    {"line": "EV KNOB 3 742\n", "fields": {"type": "KNOB", "knob": 3, "value": 742}, "when": "knob moved; <= 20/s total, only while EV LINK 1"},
    {"line": "EV LINK 1\n", "fields": {"type": "LINK", "up": 1}, "when": "UART only: ESP32 -> Seed3 on connect/disconnect; the app never sees it"},
    # v1.1
    {"line": "EV KNOB 5 350\n", "fields": {"type": "KNOB", "knob": 5, "value": 350}, "when": "v1.1: the expression pedal moved (knob 5); same throttle as the pots; only while plugged in"},
    {"line": "EV EXP 1\n", "fields": {"type": "EXP", "plugged": 1}, "when": "v1.1: an expression pedal was plugged in (1) or pulled out (0); unplugged, knob 5 drives nothing and KNOBS? reports 0"},
    {"line": "EV MAP 5 0:4\n", "fields": {"type": "MAP", "knob": 5, "slot": 0, "param": 4}, "when": "v1.1: the expression pedal's mapping changed (MAP 5 ..., or reset to '-' by FX when it was assigned)"},
]

# Framing: byte chunks -> expected Seed3 output
framing = [
    {"name": "line split across packets, CRLF accepted", "chunks": ["PI", "NG\r\n"], "out": "PONG\n"},
    {"name": "two lines in one packet plus a partial", "chunks": ["PING\nPI", "NG\n"], "out": "PONG\nPONG\n"},
    {"name": "empty lines are ignored", "chunks": ["\n\r\n", "PING\n"], "out": "PONG\n"},
    {"name": "63 chars + newline is the longest legal line", "chunks": ["X" * 63 + "\n"], "out": "ERR BADCMD unknown-command\n"},
    {"name": "64 chars + newline is too long and is dropped at its newline", "chunks": ["X" * 64 + "\n"], "out": "ERR BADCMD line-too-long\n"},
    {"name": "over-long garbage does not poison the next line", "chunks": ["Y" * 200, "\nPING\n"], "out": "ERR BADCMD line-too-long\nPONG\n"},
]

# Bridge: ESP32-C3 behaviour (esp32c3/bridge_core.h)
bridge = [
    {"name": "phone command is forwarded to the Seed3 as a whole line", "dir": "ble->uart", "in": "PING\n", "uart_out": "PING\n", "ble_out": ""},
    {"name": "split BLE packets are reassembled before forwarding", "dir": "ble->uart", "in_chunks": ["PI", "NG\n"], "uart_out": "PING\n", "ble_out": ""},
    {"name": "ESP? is answered by the bridge itself (rssi from the link)", "dir": "ble->ble", "in": "ESP?\n", "rssi": -61, "uart_out": "", "ble_out": f"ESP {ESP32_VER} -61\n"},
    {"name": "ESP? with CRLF", "dir": "ble->ble", "in": "ESP?\r\n", "rssi": -61, "uart_out": "", "ble_out": f"ESP {ESP32_VER} -61\n"},
    {"name": "VER reply is augmented with the bridge version", "dir": "uart->ble", "in": f"VER seed3 {SEED3_VER}\n", "uart_out": "", "ble_out": f"VER seed3 {SEED3_VER} esp32 {ESP32_VER}\n"},
    {"name": "other replies pass through unchanged", "dir": "uart->ble", "in": "PONG\n", "uart_out": "", "ble_out": "PONG\n"},
    {"name": "events pass through unchanged", "dir": "uart->ble", "in": "EV KNOB 1 500\n", "uart_out": "", "ble_out": "EV KNOB 1 500\n"},
    {"name": "nothing is sent to BLE while no phone is connected", "dir": "uart->ble", "connected": False, "in": "EV TAP 500\n", "uart_out": "", "ble_out": ""},
    {"name": "connect tells the Seed3", "dir": "link", "connected": True, "uart_out": "EV LINK 1\n", "ble_out": ""},
    {"name": "disconnect tells the Seed3", "dir": "link", "connected": False, "uart_out": "EV LINK 0\n", "ble_out": ""},
    {"name": "lines longer than the frame are passed through raw (the Seed3 rejects them)", "dir": "ble->uart", "in": "Z" * 70 + "\n", "uart_out": "Z" * 70 + "\n", "ble_out": ""},
    {"name": "notifications are chunked to the negotiated MTU-3", "dir": "uart->ble", "mtu": 23, "in": "ST 1 1 3 0 0 AB 500 0:0 0:1 0:2 1:0\n",
     "uart_out": "", "ble_out": "ST 1 1 3 0 0 AB 500 0:0 0:1 0:2 1:0\n", "ble_packets": ["ST 1 1 3 0 0 AB 500 ", "0:0 0:1 0:2 1:0\n"]},
]

doc = {
    "schema": 1,
    "protocol": "v1.1 2026-12-31 (v1 revised 2026-12-28: two slots A/B, footswitch modes, custom graphs; v1.1: expression pedal = knob 5, EXP?, EV EXP, built-ins 6-9, primitives phaser/peq/shelf/comp/gate, filter allpass, gain to 10, 'db' curve)",
    "generated_by": "firmware/tools/gen-vectors.py",
    "versions": {"seed3": SEED3_VER, "esp32": ESP32_VER},
    "knob_count": 4,
    "expression_knob": 5,
    "factory_state": {
        "description": "state every request vector starts from unless 'setup' says otherwise; 'exp' in a vector means an expression pedal is plugged in at that value (absent = nothing plugged)",
        "fxA": 1, "fxB": 0, "onA": 1, "onB": 1, "byp": 0, "swmode": "BYPASS_TAP", "tempo_ms": 0,
        "knobs": [500, 500, 500, 500], "exp": 0, "exp_plugged": 0, "map": ["0:0", "0:1", "0:2", "0:3"], "link": 1, "custom_effects": [],
    },
    "conventions": [
        "Every request gets its reply first, then any events it caused, in the order listed under 'events'.",
        "'setup' lines are executed before 'in' with their output discarded; '@upload <id>' uploads protocol/examples/wobbleverb.json (compact form below) to that id.",
        "ERR text is a single hyphenated token so a line always splits cleanly on spaces.",
        "MAP?/STATE? carry one token per fitted knob (4); KNOBS? carries the knob values then the expression value.",
        "'MAP <knob> -' unassigns a knob; EV MAP reports '-' the same way.",
        "PRM lines carry three extra optional tokens (min max curve); enum params add 'PRV <idx> <i> <label>' lines.",
        "FXL has no custom flag: ids >= 100 are custom by definition.",
        "Default knob map after FX: one slot loaded -> knobs 1..4 = its params 0..3; both loaded -> knobs 1..3 = A params 0..2, knob 4 = B param 0; missing params stay '-'. Re-applied on every FX; the app re-sends its own MAPs afterwards if it keeps per-effect maps.",
        "COMMIT crc32 is zlib/IEEE CRC-32 of the JSON bytes as 8 lowercase hex digits (uppercase and 0x accepted on input).",
        "A slot that is switched off keeps running its graph (no CPU surprise when it comes back); there are no trails on bypass in v1.",
        "v1.1: the expression pedal is knob 5. MAP 5 <slot> <param> / MAP 5 - assign it; MAP? and STATE? append its token only while it is assigned (four tokens otherwise, as in v1); KNOBS?'s last value is its position while plugged, 0 otherwise; EXP? answers 'EXP <plugged> <value> <map>'; EV EXP <0/1> on plug/unplug; EV KNOB 5 while plugged. The default map never assigns knob 5; FX reports 'EV MAP 5 -' only if it was assigned. Unplugged, the parameter keeps its last value.",
        "v1.1: an empty TRS jack (tip = ring = rail) is 'nothing plugged', not toe-down. Pedals with pots above ~60 k parked at toe-down read as unplugged after 1 s (documented limitation).",
        "v1.1: curve 'db' (PRM's sixth token) = linear in dB for display; the node target receives 10^(dB/20). Treat unknown curves as 'lin' for display.",
        "v1.1: built-ins 6 Phaser (4 params, tempo), 7 EQ (5 params), 8 Comp (5 params), 9 Boost (3 params). A fifth param is only reachable through MAP (knob 4 or 5).",
    ],
    "upload_example": {
        "id": 100, "name": wobble["name"], "json_compact": wobble_compact, "bytes": len(wobble_bytes),
        "crc32": f"{wobble_crc:08x}", "chunks": wobble_chunks,
        "lines": [f"UPLOAD 100 {wobble['name']} {len(wobble_bytes)}"] + [f"DATA {c}" for c in wobble_chunks] + [f"COMMIT {wobble_crc:08x}"],
        "expected": ["OK UPLOAD 100"] + [f"OK DATA {min((i + 1) * 36, len(wobble_bytes))}" for i in range(len(wobble_chunks))] + ["OK COMMIT 100 58"],
    },
    "requests": requests,
    "events": events,
    "framing": framing,
    "bridge": bridge,
}

out = os.path.join(ROOT, "protocol", "vectors.json")
with open(out, "w") as f:
    json.dump(doc, f, indent=1)
    f.write("\n")
print(f"wrote {out}: {len(requests)} requests, {len(events)} events, {len(framing)} framing, {len(bridge)} bridge")
