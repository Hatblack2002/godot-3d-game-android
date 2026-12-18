#!/usr/bin/env python3
"""Comprueba rig, clips y comportamiento animado de fauna en la captura Godot."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
log_path = ROOT / "capture.log"
if not log_path.is_file():
    raise SystemExit("WILDLIFE_FAIL capture.log no existe")
log = log_path.read_text(errors="replace")
errors = []
checks = (
    ("ciervo rig", r"DEER_RIG name=Deer0 clips=.*(?:Gallop|Run)"),
    ("ciervos distribuidos sobre terreno", r"DEER_SPAWN name=Deer[012] distance=([2-9][0-9]|[1-5][0-9])\.\d ground=(?!0\.00)"),
    ("ciervo con clips originales de pastoreo y locomocion",
     r"DEER_RIG name=Deer0 clips=(?=.*Idle)(?=.*Idle_2)(?=.*Idle_Headlow)(?=.*Eating)(?=.*Walk)(?=.*Gallop).*"),
    ("sistema de alerta y respuesta de manada",
     r"DEER_BEHAVIOR_SETUP alert=22m flee=8m herd_panic=24m graze=Eating rest=Idle_Headlow idle_variant=Idle_2 locomotion=Walk\|Gallop"),
     r"DEER_BEHAVIOR_SETUP alert=22m flee=8m herd_panic=24m graze=Eating rest=Idle_Headlow idle_variant=Idle_2 locomotion=Walk\|Gallop"),
    ("ciervo capturado", r"DEER_VISUAL animation=(?:Gallop|Run)"),
    ("ave con rig", r"BIRD_RIG name=Bird0 clips=.*Fly"),
    ("ave en vuelo", r"BIRD_VISUAL animation=(?:Fly|Glide)"),
    ("vuelo de largo alcance", r"BIRDS_LONG_FLIGHT name=Bird0 distance=(?:[7-9][0-9]|1[0-9][0-9]|2[0-1][0-9])\."),
    ("ave aterrizada", r"BIRDS_PERCH name=Bird0"),
    ("ave picoteando", r"BIRDS_PECK name=Bird0 clip=Peck"),
    ("ave que huye del jugador", r"BIRDS_FLEE name=Bird0 distance=.*target_distance="),
)
for label, pattern in checks:
    if not re.search(pattern, log, re.DOTALL if label == "ciervo con clips originales de pastoreo y locomocion" else 0):
        errors.append("Falta evidencia: " + label)
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("WILDLIFE_ANIMATION_PASS deer=idle+graze+walk+gallop+alert+herd_flee bird=long_flight+perch+peck+player_flee captures=closeup")
print("WILDLIFE_ANIMATION_PASS deer=idle_variants+graze+walk+rest+gallop+alert+herd_flee bird=long_flight+perch+peck+player_flee captures=closeup")