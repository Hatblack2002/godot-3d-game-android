#!/usr/bin/env python3
"""Prueba headless de movimiento del jugador (orden 0.3.2, prioridad 1).

Ejecuta Godot --headless con tests/movement_probe.gd: instancia Main.tscn,
escribe player.input_dir (igual que el joystick táctil), simula 150 frames de
física y EXIGE que el CharacterBody3D cambie de posición (> 2 m) apoyado en
la colisión HeightMapShape3D. También valida que el log PLAYER_POS (1 s)
apareció al menos una vez.

Variables de entorno: GODOT_BIN, GODOT_PROJECT (por defecto el repo).
"""
from pathlib import Path
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GODOT_BIN = os.environ.get("GODOT_BIN", "./Godot_v4.8-stable_linux.x86_64")


def main() -> None:
    probe = ROOT / "tests/movement_probe.gd"
    if not probe.is_file():
        raise SystemExit("FAIL: falta tests/movement_probe.gd")
    command = [
        GODOT_BIN, "--headless", "--path", str(ROOT),
        "--script", "res://tests/movement_probe.gd",
    ]
    result = subprocess.run(command, capture_output=True, text=True, timeout=420,
                            cwd=str(ROOT))
    output = (result.stdout or "") + (result.stderr or "")
    print(output[-5000:])
    errors = []
    match = re.search(r"PLAYER_MOVE_TEST (.+)", output)
    if not match:
        errors.append("La sonda no imprimio PLAYER_MOVE_TEST (Godot fallo al arrancar)")
    else:
        fields = dict(pair.split("=", 1) for pair in match.group(1).split())
        if fields.get("ok") != "true":
            errors.append(f"PLAYER_MOVE_TEST ok={fields.get('ok')} "
                          f"dist={fields.get('dist')} on_floor={fields.get('on_floor')}")
        dist = float(fields.get("dist", "0"))
        if dist <= 2.0:
            errors.append(f"El jugador se movio {dist:.2f} m en 150 frames (se exige > 2.0)")
    pos_logs = len(re.findall(r"PLAYER_POS x=", output))
    if pos_logs < 1:
        errors.append("Sin log PLAYER_POS (el registro de posicion cada 1 s no funciona)")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print(f"PASS: el joystick virtual mueve al CharacterBody3D ({pos_logs} logs "
          f"PLAYER_POS); posicion cambia sobre HeightMapShape3D.")


if __name__ == "__main__":
    main()
