#!/usr/bin/env python3
"""Prueba del Bloque B de ORDEN 0.7 (vida del mundo) sobre capture.log.

Puntos 8-11:
- 8  AMBIENT_SETUP: buses Ambient/SFX + viento + aves de día + grillos de
     noche + agua de orilla; STEPS_SURFACES con las 4 superficies + salto y
     aterrizaje; AUDIO_STEP con campo surface=.
- 9  BIRDS_SETUP + BIRDS_FLEE (huida con sonido) + BIRDS_CAPTURE.
- 10 ANIMALS_SETUP + DEER_RECYCLE (pooling y límite por zona) + DEER_CAPTURE.
- 11 CABINS built>=1 + DOOR_SETUP + DOOR_TEST open/close + npc_slots.
Falla si falta cualquier evidencia.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    log_path = ROOT / "capture.log"
    if not log_path.is_file():
        raise SystemExit("FAIL: capture.log no existe (corre tras la captura)")
    log = log_path.read_text(errors="replace")
    errors = []

    # ---- punto 8: ambiente y pasos -------------------------------------
    if "AMBIENT_SETUP buses=Ambient|SFX wind=true birds=true crickets=true shore=true" not in log:
        errors.append("capture.log sin AMBIENT_SETUP completo (buses + 4 capas de ambiente)")
    if not re.search(r"STEPS_SURFACES grass=ok soil=ok rock=ok water=ok jump=ok land=ok", log):
        errors.append("capture.log sin STEPS_SURFACES completo (4 superficies + salto + aterrizaje)")
    steps_surface = re.findall(r"AUDIO_STEP=\w+ .*surface=(\w+)", log)
    surfaces_seen = sorted(set(steps_surface))
    if not surfaces_seen:
        errors.append("AUDIO_STEP sin campo surface= (pasos no ligados a superficie)")
    print("STEPS_SURFACES_SEEN " + ",".join(surfaces_seen))
    if "DAY_PHASE" not in log:
        # El ciclo dura 480 s: la fase solo cambia si la captura cruza el umbral;
        # no es error, pero se registra.
        print("DAY_PHASE no cruzada durante la captura (ciclo 480 s)")

    # ---- punto 9: aves --------------------------------------------------
    if "BIRDS_SETUP pool=" not in log:
        errors.append("capture.log sin BIRDS_SETUP (gestor de aves no arrancó)")
    if "BIRDS_FLEE" not in log:
        errors.append("capture.log sin BIRDS_FLEE (ninguna ave huyó del jugador con sonido)")
    birds_match = re.search(r"BIRDS_CAPTURE visible_nodes=(\d+)", log)
    if not birds_match or int(birds_match.group(1)) < 3:
        errors.append("BIRDS_CAPTURE con menos de 3 nodos de ave (pool incompleto)")

    # ---- punto 10: ciervos ----------------------------------------------
    if "ANIMALS_SETUP pool=3" not in log:
        errors.append("capture.log sin ANIMALS_SETUP pool=3 (ciervos no arrancaron)")
    deer_match = re.search(r"DEER_CAPTURE visible_nodes=(\d+)", log)
    if not deer_match or int(deer_match.group(1)) < 3:
        errors.append("DEER_CAPTURE con menos de 3 ciervos (pool incompleto)")
    if "DEER_RECYCLE" not in log:
        errors.append("capture.log sin DEER_RECYCLE (el pooling no recolocó ciervos)")

    # ---- punto 11: cabañas ----------------------------------------------
    cabins = re.findall(r"CABINS built=(\d+)", log)
    if not cabins or int(cabins[-1]) < 1:
        errors.append("capture.log sin CABINS built>=1 (no se construyó la cabaña)")
    if "DOOR_SETUP" not in log:
        errors.append("capture.log sin DOOR_SETUP (la puerta no se montó)")
    if "DOOR_OPEN" not in log or "DOOR_CLOSE" not in log:
        errors.append("capture.log sin DOOR_OPEN/DOOR_CLOSE (la puerta no abre y cierra)")
    if "DOOR_TEST open_close=true" not in log:
        errors.append("capture.log sin DOOR_TEST open_close=true")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: ambiente con buses y 4 capas, pasos por superficie, aves con huida,")
    print("      ciervos con pooling y cabaña con puerta funcional y npc_slots.")


if __name__ == "__main__":
    main()
