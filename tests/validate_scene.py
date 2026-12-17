#!/usr/bin/env python3
"""Prueba headless de escena (ORDEN 0.7).

Ejecuta Godot --headless con tests/scene_probe.gd: instancia Main.tscn y exige:
- Player (CharacterBody3D) con su cámara PRIMERA PERSONA como única current;
  cápsula 1.75 m y ojos a 1.65 m (orden 0.7 punto 1, auditoría de escala).
- ViewModel fp_arms.glb: solo brazos/manos, rig >= 55 huesos, NINGUNA malla
  Knight visible (prohibido el cuerpo), fov_override 50-65, z_clip_scale,
  no_depth_test desactivado y AUTOCALIBRACIÓN de manos ejecutada (punto 2).
- Animación PROCEDURAL (>= 9 huesos mapeados); el GLB no trae clips.
- RayCast de interacción, crouch y force_run (punto 6).
- AudioStreamPlayer de pasos (Walk/Run) y nado con streams asignados.
- HUD con cadena de memoria que funciona en Android exportado (punto 5):
  /proc/self/status VmRSS -> OS.get_memory_info -> monitor.
- TouchControls con >= 6 botones, joystick flotante con zona muerta, panel de
  ajustes con slider de sensibilidad y panel de CRÉDITOS con la atribución
  CC-BY 4.0 de DJMaasen (punto 2).
- Mundo: HeightMapShape3D, océano con shader, malla lejana global (punto 4),
  4 muros invisibles, suelo anti-caída, GrassField y CollisionManager.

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
    # scene-probe.log COMPLETO: validate_scale.py necesita las líneas SCALE_AUDIT
    # que el juego imprime al CONSTRUIR la escena (al inicio de la salida).
    (ROOT / "scene-probe.log").write_text(output, encoding="utf-8")
    print(output[-4000:])
    match = re.search(r"SCENE_PROBE (.+)", output)
    if not match:
        errors.append("La sonda no imprimio SCENE_PROBE (Godot fallo al arrancar o al instanciar)")
    else:
        fields = dict(pair.split("=", 1) for pair in match.group(1).split())
        expected_true = ("player", "fp_camera", "aerial_not_current", "arms_viewmodel",
                         "arms_mesh", "no_knight_body", "vm_fov_override",
                         "vm_z_clip", "no_depth_test_off", "vm_calibrated",
                         "procedural_anim", "interact_ray", "crouch", "force_run",
                         "walk_audio", "run_audio", "swim_audio", "hud", "mem_real",
                         "touch_controls", "settings", "credits", "slider",
                         "credits_djmaasen", "joystick_floating", "capsule_ok",
                         "eye_ok", "ocean", "far_mesh", "world_floor", "grass_field",
                         "grass_built", "collision_manager", "ok")
        for key in expected_true:
            if fields.get(key) != "true":
                errors.append(f"SCENE_PROBE {key}={fields.get(key)} (se esperaba true)")
        cameras = int(fields.get("cameras", "0"))
        if cameras < 2:
            errors.append(f"SCENE_PROBE cameras={cameras} < 2 (jugador + aerea diagnostica)")
        arms_bones = int(fields.get("arms_bones", "0"))
        if arms_bones < 55:
            errors.append(f"SCENE_PROBE arms_bones={arms_bones} < 55: el rig fp_arms "
                          "(60 huesos) no se importo completo")
        buttons = int(fields.get("buttons", "0"))
        if buttons < 6:
            errors.append(f"SCENE_PROBE buttons={buttons} < 6 (saltar/correr/agacharse/"
                          "usar/ajustes/créditos — orden 0.7 punto 6)")
        capsule_height = float(fields.get("capsule_height", "0"))
        if abs(capsule_height - 1.75) > 0.01:
            errors.append(f"SCENE_PROBE capsule_height={capsule_height} != 1.75 "
                          "(orden 0.7 punto 1: jugador 1,75 m)")
        eye_height = float(fields.get("eye_height", "0"))
        if abs(eye_height - 1.65) > 0.01:
            errors.append(f"SCENE_PROBE eye_height={eye_height} != 1.65 (ojos a 1,65 m)")
        dead_zone = float(fields.get("dead_zone", "0"))
        if dead_zone < 0.05:
            errors.append("SCENE_PROBE dead_zone<0.05: el joystick no tiene zona muerta")
        if fields.get("fp_camera") != "true":
            errors.append("La camara activa al iniciar no es la primera persona del "
                          "Player")
        if fields.get("aerial_not_current") != "true":
            errors.append("La camara aerea diagnostica sigue siendo current=true")
        if fields.get("no_knight_body") != "true":
            errors.append("Una malla del caballero sigue visible en primera persona "
                          "(prohibido: orden 0.7 punto 2)")
        if fields.get("vm_fov_override") != "true":
            errors.append("Los materiales de los brazos no tienen fov_override 50-65")
        if fields.get("vm_z_clip") != "true":
            errors.append("Los materiales de los brazos no tienen z_clip_scale activo")
        if fields.get("no_depth_test_off") != "true":
            errors.append("Un material del viewmodel usa no_depth_test (prohibido)")
        if fields.get("vm_calibrated") != "true":
            errors.append("La autocalibracion del viewmodel no se ejecuto (manos)")
        if fields.get("swim_audio") != "true":
            errors.append("Falta el AudioStreamPlayer de nado (SwimPlayer con stream)")
        if fields.get("ocean") != "true":
            errors.append("Falta el nodo Ocean")
        if fields.get("far_mesh") != "true":
            errors.append("Falta TerrainFarMesh (malla lejana global, orden 0.7 punto 4)")
        border_walls = int(fields.get("border_walls", "0"))
        if border_walls != 4:
            errors.append(f"border_walls={border_walls} != 4 (muros invisibles del mapa)")
        if fields.get("grass_built") != "true":
            errors.append("El pasto 3D (GrassField) no se construyo")
        if fields.get("collision_manager") != "true":
            errors.append("Falta el CollisionManager de colisiones de proximidad")
        props = int(fields.get("props", "0"))
        if props <= 0:
            errors.append("El registro de props para colisiones esta vacio (arboles/rocas)")
        if fields.get("walk_audio") != "true" or fields.get("run_audio") != "true":
            errors.append("Faltan los AudioStreamPlayer de pasos con stream asignado")
        if fields.get("mem_real") != "true":
            errors.append("El HUD no usa la cadena de memoria Android (/proc/self/status "
                          "+ OS.get_memory_info); MEM: 0.0 MB prohibido")
        if fields.get("credits_djmaasen") != "true":
            errors.append("La pantalla de créditos no acredita a DJMaasen con CC-BY 4.0 "
                          "y la URL de Sketchfab (orden 0.7 punto 2)")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: Main.tscn instancia Player CharacterBody3D con camara PRIMERA")
    print("      PERSONA (capsula 1.75 m, ojos 1.65 m), viewmodel fp_arms")
    print("      calibrado y procedural, controles con 6 botones y ajustes,")
    print("      HUD con memoria Android, malla lejana y colisiones reales.")


if __name__ == "__main__":
    main()
