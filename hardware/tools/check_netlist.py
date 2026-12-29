#!/usr/bin/env python3
"""Prove that the KiCad schematic's connectivity equals btpedal_netlist.py.

  kicad-cli sch export netlist --format kicadxml -o hardware/schematic/net.xml hardware/schematic/btpedal.kicad_sch
  python3 hardware/tools/check_netlist.py

Compares the partition of (ref, pin) into nets (names ignored, except that power nets must keep
their names), and lists any difference. Exit code 1 on mismatch.
"""
import os, sys
import xml.etree.ElementTree as ET
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from btpedal_netlist import C, nets, POWER_NETS

xml = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "schematic", "net.xml")
root = ET.parse(xml).getroot()

kicad = {}
for net in root.iter("net"):
    nodes = frozenset((n.get("ref"), n.get("pin")) for n in net.findall("node"))
    if len(nodes) >= 2:
        kicad[nodes] = net.get("name").lstrip("/")
mine = {}
for name, pins in nets().items():
    mine[frozenset(pins)] = name

ok = True
for nodes, name in mine.items():
    if nodes not in kicad:
        ok = False
        print(f"MISSING in KiCad: net {name}: {sorted(nodes)}")
        # find where its pins went
        for k, kn in kicad.items():
            inter = nodes & k
            if inter:
                print(f"    KiCad net '{kn}' has {sorted(inter)} plus {sorted(k - nodes)}")
    else:
        kn = kicad[nodes]
        if name in POWER_NETS and kn != name:
            ok = False
            print(f"POWER NET NAME differs: mine {name}, KiCad {kn}")
for nodes, kn in kicad.items():
    if nodes not in mine:
        ok = False
        print(f"EXTRA in KiCad: net {kn}: {sorted(nodes)}")

# every non-NC pin of every component must appear in KiCad's netlist exactly once
seen = {}
for net in root.iter("net"):
    for n in net.findall("node"):
        seen[(n.get("ref"), n.get("pin"))] = seen.get((n.get("ref"), n.get("pin")), 0) + 1
for ref, c in C.items():
    for pin, net in c["pins"].items():
        if net == "NC":
            continue
        if seen.get((ref, pin), 0) != 1:
            ok = False
            print(f"pin {ref}.{pin} appears {seen.get((ref, pin), 0)} times in KiCad netlist")

# component count / values
comps = {c.find("value").text if c.find("value") is not None else "": 0 for c in root.iter("comp")}
krefs = {c.get("ref") for c in root.iter("comp")}
mrefs = set(C.keys())
if krefs != mrefs:
    ok = False
    print("component refs differ:", sorted(krefs ^ mrefs))

print(f"{len(mine)} nets in Python, {len(kicad)} nets (>=2 pins) in KiCad; {len(mrefs)} components")
print("NETLIST MATCH" if ok else "NETLIST MISMATCH")
sys.exit(0 if ok else 1)
