#!/usr/bin/env python3
"""Valida la integración del plugin ProtonScatter y la vegetación colocada.

Evidencia exigida tras el encargo del propietario (captura con árboles,
arbustos, flores y rocas mediante un plugin de Godot):

1. Plugin vendido y habilitado: addons/proton_scatter (MIT), plugin.cfg con
   nombre ProtonScatter, y editor_plugins/enabled en project.godot.
2. Integración real en runtime: vegetation_field.gd construye nodos
   ProtonScatter con Create Inside (Random) + Project On Colliders
   (max_slope) + Randomize Transforms, y el terreno tiene StaticBody3D con
   trimesh para que la proyección por física funcione.
3. Resultado medido: capture.log debe contener VEGETATION_STATS con un mínimo
   de instancias por campo (80% de lo pedido como margen por la proyección).
4. Captura dedicada: capture_scene.gd espera wait_built y guarda
   vegetation-main-scene.png; el workflow la sube como artefacto.

No ejecuta Godot: es una prueba estructural que complementa la captura.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MINIMUMS = {
    "pines": 100,
    "broadleaftrees": 80,
    "bushes": 190,
    "flowerswhite": 200,
    "flowersyellow": 155,
    "flowersred": 125,
    "grasstufts": 700,
    "rocks": 115,
}

errors = []


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8", errors="replace")


# 1) Plugin vendido y habilitado
plugin_cfg = ROOT / "addons/proton_scatter/plugin.cfg"
if not plugin_cfg.is_file():
    errors.append("Falta addons/proton_scatter/plugin.cfg (plugin no vendido)")
else:
    cfg_text = plugin_cfg.read_text()
    if 'name="ProtonScatter"' not in cfg_text:
        errors.append("plugin.cfg no declara name=ProtonScatter")
    if not (ROOT / "addons/proton_scatter/LICENSE").is_file():
        errors.append("Falta la licencia MIT del plugin (addons/proton_scatter/LICENSE)")
project_godot = read("project.godot")
if "addons/proton_scatter/plugin.cfg" not in project_godot:
    errors.append("project.godot no habilita el plugin ProtonScatter (editor_plugins/enabled)")

# 2) Integración runtime real
field = read("scripts/vegetation_field.gd")
for token in (
    "addons/proton_scatter/src/scatter.gd",
    "modifiers/create_inside_random.gd",
    "modifiers/project_on_geometry.gd",
    "modifiers/randomize_transforms.gd",
    "build_completed",
    "max_slope",
    "dbg_disable_thread",
):
    if token not in field:
        errors.append(f"vegetation_field.gd sin el token requerido: {token}")
terrain = read("scripts/terrain_world.gd")
for token in ("VegetationField", "StaticBody3D", "create_trimesh_shape"):
    if token not in terrain:
        errors.append(f"terrain_world.gd sin el token requerido: {token}")
size_match = re.search(r"const\s+TERRAIN_SIZE\s*:=\s*([0-9.]+)", terrain)
if not size_match or float(size_match.group(1)) < 300.0:
    errors.append("TERRAIN_SIZE debe ser >= 300 m para fundir el borde con la niebla")
capture = read("tests/capture_scene.gd")
for token in ("wait_built", "vegetation-main-scene.png"):
    if token not in capture:
        errors.append(f"capture_scene.gd sin el token requerido: {token}")
workflow = read(".github/workflows/android-apk.yml")
if "vegetation-main-scene.png" not in workflow:
    errors.append("El workflow no sube vegetation-main-scene.png como artefacto")

# 3) Resultado medido en el log de captura
log_path = ROOT / "capture.log"
if log_path.is_file():
    log_text = log_path.read_text(errors="replace")
    stats_match = re.search(r"VEGETATION_STATS (\w+=\d+(?: \w+=\d+)*)", log_text)
    if not stats_match:
        errors.append("capture.log sin la linea VEGETATION_STATS (la vegetacion no reporto instancias)")
    else:
        measured = {}
        for pair in stats_match.group(1).split():
            key, value = pair.split("=")
            measured[key] = int(value)
        print("VEGETATION_MEASURED " + " ".join(f"{k}={v}" for k, v in sorted(measured.items())))
        for key, minimum in MINIMUMS.items():
            value = measured.get(key, 0)
            if value < minimum:
                errors.append(
                    f"Vegetacion '{key}': {value} instancias < minimo {minimum} "
                    "(proyeccion fisica o build del scatter fallo)"
                )
else:
    errors.append("capture.log no existe: esta prueba corre despues de la captura en CI")

# 4) Prototipos: procedurales, sin descargas externas
protos = read("scripts/vegetation_prototypes.gd")
for token in ("build_pine_tree", "build_broadleaf_tree", "build_bush", "build_flower_white",
              "build_flower_yellow", "build_flower_red", "build_grass_tuft", "build_rock"):
    if token not in protos:
        errors.append(f"vegetation_prototypes.gd sin el constructor: {token}")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: plugin ProtonScatter vendido/habilitado, integracion runtime con fisica,")
print("      instancias >= minimos por campo y captura de vegetacion publicada como artefacto.")
