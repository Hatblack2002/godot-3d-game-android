#!/usr/bin/env python3
"""Prueba headless de escena (orden técnica, punto 3, aceptación).

Ejecuta Godot --headless con tests/scene_probe.gd: instancia Main.tscn y exige
Player (CharacterBody3D), 2 cámaras (mundo + tercera persona del jugador),
joystick táctil, botón de salto, TouchControls, AnimationPlayer con al menos
una animación y la colisión HeightMapShape3D del terreno.

Variables de entorno: GODOT_BIN (ruta al binario de Godot), GODOT_PROJECT
(directorio del proyecto; por defecto el repo).
"""
from pathlib import Path
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GODOT_BIN = os.environ.get("GODOT_BIN", "./Godot_v4.8-stable_linux.x86_64")


def main() -> None:
    errors = []
    probe = ROOT / "tests/scene_probe.gd"
    if not probe.is_file():
        raise SystemExit("FAIL: falta tests/scene_probe.gd")
    command = [
        GODOT_BIN, "--headless", "--path", str(ROOT),
        "--script", "res://tests/scene_probe.gd",
    ]
    result = subprocess.run(command, capture_output=True, text=True, timeout=300,
                            cwd=str(ROOT))
    output = (result.stdout or "") + (result.stderr or "")
    print(output[-4000:])
    match = re.search(r"SCENE_PROBE (.+)", output)
    if not match:
        errors.append("La sonda no imprimio SCENE_PROBE (Godot fallo al arrancar o al instanciar)")
    else:
        fields = dict(pair.split("=", 1) for pair in match.group(1).split())
        expected_true = ("player", "joystick", "jump", "touch_controls",
                         "animplayer", "heightmap", "character_mesh",
                         "idle", "walk", "run", "ok")
        for key in expected_true:
            if fields.get(key) != "true":
                errors.append(f"SCENE_PROBE {key}={fields.get(key)} (se esperaba true)")
        cameras = int(fields.get("cameras", "0"))
        if cameras < 2:
            errors.append(f"SCENE_PROBE cameras={cameras} < 2 (mundo + jugador)")
        anims = int(fields.get("anims", "0"))
        if anims < 1:
            errors.append(f"SCENE_PROBE anims={anims} < 1: el GLB del personaje no trae animaciones")
        if fields.get("character_mesh") != "true":
            errors.append("SCENE_PROBE character_mesh=false: el GLB del personaje no se instancio")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: Main.tscn instancia Player CharacterBody3D con GLB animado,")
    print("      camara tercera persona, joystick tactil, boton de salto y")
    print("      colision HeightMapShape3D del terreno.")


if __name__ == "__main__":
    main()
