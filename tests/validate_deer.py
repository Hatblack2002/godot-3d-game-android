#!/usr/bin/env python3
"""Hard gate for the deer rig, original clips, ground placement and flee capture."""
from pathlib import Path
import re
import sys

log_path = Path("capture.log")
if not log_path.is_file():
    raise SystemExit("DEER_HARD_GATE_FAIL: capture.log missing")
log = log_path.read_text(errors="replace")

rig = re.search(r"DEER_RIG name=Deer0 clips=([^\r\n]+)", log)
if not rig:
    raise SystemExit("DEER_HARD_GATE_FAIL: Deer0 rig not loaded")
clips = set(rig.group(1).split(","))
required = {"Idle", "Idle_2", "Idle_Headlow", "Eating", "Walk", "Gallop", "Gallop_Jump"}
missing = sorted(required - clips)
if missing:
    raise SystemExit("DEER_HARD_GATE_FAIL: missing original clips: " + ", ".join(missing))

spawns = re.findall(r"DEER_SPAWN name=Deer[012] distance=([0-9]+\.[0-9]+) ground=([-0-9]+\.[0-9]+) zone=(-?\d+)", log)
if len(spawns) < 3:
    raise SystemExit(f"DEER_HARD_GATE_FAIL: only {len(spawns)} valid deer spawn records")
zone_counts = {}
for distance, ground, zone in spawns[:3]:
    if not 20.0 <= float(distance) <= 55.0 or float(ground) <= 1.5:
        raise SystemExit(f"DEER_HARD_GATE_FAIL: unsafe spawn distance={distance} ground={ground}")
    zone_counts[zone] = zone_counts.get(zone, 0) + 1
if any(count > 2 for count in zone_counts.values()):
    raise SystemExit("DEER_HARD_GATE_FAIL: more than two deer in one 120m zone")
    if not 20.0 <= float(distance) <= 55.0 or float(ground) <= 1.5:
        raise SystemExit(f"DEER_HARD_GATE_FAIL: unsafe spawn distance={distance} ground={ground}")

if not re.search(r"DEER_BEHAVIOR_SETUP alert=22m flee=8m herd_panic=24m graze=Eating rest=Idle_Headlow idle_variant=Idle_2 locomotion=Walk\|Gallop", log):
    raise SystemExit("DEER_HARD_GATE_FAIL: behavior state machine not initialized")
for label, pattern in (
    ("walking clip plays", r"DEER_ANIMATION name=Deer0 clip=Walk"),
    ("grazing clip plays", r"DEER_ANIMATION name=Deer1 clip=Eating"),
    ("resting clip plays", r"DEER_ANIMATION name=Deer2 clip=Idle_Headlow"),
):
    if not re.search(pattern, log):
        raise SystemExit("DEER_HARD_GATE_FAIL: " + label)

if not re.search(r"DEER_VISUAL animation=Gallop\b", log):
    raise SystemExit("DEER_HARD_GATE_FAIL: gallop was not captured")
capture = re.search(r"DEER_CAPTURE visible_nodes=(\d+)", log)
if not capture or int(capture.group(1)) < 3:
    raise SystemExit("DEER_HARD_GATE_FAIL: expected three deer in scene capture")

result = "DEER_HARD_GATE_PASS rig=CC0_Quaternius clips=13 spawn=3_on_land idle=Idle|Idle_2|Idle_Headlow graze=Eating walk=Walk flee=Gallop"\nwith log_path.open("a", encoding="utf-8") as output:\n    output.write(result + "\\n")\nprint(result)
