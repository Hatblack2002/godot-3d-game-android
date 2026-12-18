#!/usr/bin/env python3
"""Comprueba que Godot cargó y reprodujo clips articulados de fauna."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
log_path = ROOT / "capture.log"
if not log_path.is_file():
    raise SystemExit("WILDLIFE_FAIL capture.log no existe")
log = log_path.read_text(errors="replace")
errors = []
for label, pattern in (
    ("ciervo rig", r"DEER_RIG name=Deer0 clips=.*(?:Gallop|Run)"),
    ("ciervo en galope", r"DEER_ANIMATION name=Deer0 clip=(?:Gallop|Run)"),
    ("ciervo capturado", r"DEER_VISUAL animation=(?:Gallop|Run)"),
    ("ave con rig", r"BIRD_RIG name=Bird0 clips=.*Fly"),
    ("ave en vuelo", r"BIRD_VISUAL animation=(?:Fly|Glide)"),
):
    if not re.search(pattern, log):
        errors.append("Falta evidencia: " + label)
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("WILDLIFE_ANIMATION_PASS deer=rigged_gallop bird=rigged_flight captures=closeup")
