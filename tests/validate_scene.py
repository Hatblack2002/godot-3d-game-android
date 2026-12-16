#!/usr/bin/env python3
"""Prueba headless de escena (orden técnica COMPLETA, punto 2/4/5).

Ejecuta Godot --headless con tests/scene_probe.gd: instancia Main.tscn y exige:
- Player (CharacterBody3D) con su cámara PRIMERA PERSONA como única current
  (altura de ojos 1.65 m, fov 75, near 0.05, far 500; sin cámara aérea current).
- ArmsViewmodel (nodo de brazos/viewmodel en primera persona) con mallas del GLB.
- AudioStreamPlayer de pasos (Walk/Run) con streams asignados.
- AnimationPlayer del personaje con clips idle/walk/run (incluidos en el GLB).
- HUD (DebugScreen) con memoria REAL (OS.get_static_memory_usage, no MEM: 0.0).
- Joystick táctil, botón de salto y colisión HeightMapShape3D del terreno.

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
        expected_true = ("player", "fp_camera", "aerial_not_current", "arms_viewmodel",
                         "arms_mesh", "arms_only_visible", "vm_fov_override",
                         "vm_z_clip", "no_depth_test_off", "walk_audio", "run_audio",
                         "swim_audio", "hud", "mem_real", "joystick", "jump",
                         "touch_controls", "animplayer", "heightmap", "idle", "walk",
                         "run", "ocean", "world_floor", "grass_field", "grass_built",
                         "collision_manager", "ok")
        for key in expected_true:
            if fields.get(key) != "true":
                errors.append(f"SCENE_PROBE {key}={fields.get(key)} (se esperaba true)")
        cameras = int(fields.get("cameras", "0"))
        if cameras < 2:
            errors.append(f"SCENE_PROBE cameras={cameras} < 2 (jugador + aerea diagnostica)")
        anims = int(fields.get("anims", "0"))
        if anims < 3:
            errors.append(f"SCENE_PROBE anims={anims} < 3: el GLB debe traer idle/walk/run")
        if fields.get("fp_camera") != "true":
            errors.append("La camara activa al iniciar no es la primera persona del "
                          "Player (orden tecnica COMPLETA, punto 2)")
        if fields.get("aerial_not_current") != "true":
            errors.append("La camara aerea diagnostica sigue siendo current=true")
        if fields.get("arms_only_visible") != "true":
            errors.append("El viewmodel muestra partes prohibidas (cuerpo/cabeza/"
                          "piernas) o falta ArmLeft/ArmRight (orden 0.4, punto 5)")
        if fields.get("vm_fov_override") != "true":
            errors.append("Los materiales de los brazos no tienen fov_override 50-65 "
                          "(orden 0.4, punto 5)")
        if fields.get("vm_z_clip") != "true":
            errors.append("Los materiales de los brazos no tienen z_clip_scale activo")
        if fields.get("no_depth_test_off") != "true":
            errors.append("Un material del viewmodel usa no_depth_test (prohibido)")
        if fields.get("swim_audio") != "true":
            errors.append("Falta el AudioStreamPlayer de nado (SwimPlayer con stream)")
        if fields.get("ocean") != "true":
            errors.append("Falta el nodo Ocean (orden 0.4, punto 2)")
        border_walls = int(fields.get("border_walls", "0"))
        if border_walls != 4:
            errors.append(f"border_walls={border_walls} != 4 (muros invisibles del mapa)")
        if fields.get("grass_built") != "true":
            errors.append("El pasto 3D (GrassField) no se construyo (orden 0.4, punto 4)")
        if fields.get("collision_manager") != "true":
            errors.append("Falta el CollisionManager de colisiones de proximidad")
        props = int(fields.get("props", "0"))
        if props <= 0:
            errors.append("El registro de props para colisiones esta vacio (arboles/rocas)")
        if fields.get("walk_audio") != "true" or fields.get("run_audio") != "true":
            errors.append("Faltan los AudioStreamPlayer de pasos con stream asignado")
        if fields.get("mem_real") != "true":
            errors.append("El HUD no usa memoria real (OS.get_static_memory_usage); "
                          "MEM: 0.0 MB prohibido")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: Main.tscn instancia Player CharacterBody3D con camara PRIMERA")
    print("      PERSONA como unica current, ArmsViewmodel con mallas del GLB,")
    print("      AudioStreamPlayer de pasos, HUD con memoria real, joystick y")
    print("      boton de salto, y colision HeightMapShape3D del terreno.")


if __name__ == "__main__":
    main()
