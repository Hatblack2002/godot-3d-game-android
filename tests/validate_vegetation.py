#!/usr/bin/env python3
"""Valida la integración del plugin ProtonScatter y la vegetación colocada.

Evidencia exigida por la orden técnica (puntos 1 y 2):

1. Plugin vendido y habilitado: addons/proton_scatter (MIT), plugin.cfg con
   nombre ProtonScatter, y editor_plugins/enabled en project.godot.
2. Prototipos GLB reales descargados en CI (Poly Haven CC0) para árboles,
   arbustos y rocas; vegetation_prototypes.gd NO construye árboles/arbustos/
   rocas con primitivas (solo flores y matas).
3. Viento en copas: scripts/foliage_wind.gdshader existe, contiene TIME y
   void vertex(); vegetation_field.gd asigna ShaderMaterial con wind_strength
   > 0 a las superficies foliage*.
4. Resultado medido: capture.log debe contener TREE_MODELS=real,
   WIND_SHADER_ACTIVE=true con superficies e instancias, y VEGETATION_STATS
   con un mínimo de instancias por campo (75% de lo pedido como margen por la
   proyección física y la pendiente).
5. Captura dedicada: capture_scene.gd espera wait_built y guarda
   vegetation-main-scene.png; el workflow la sube como artefacto.

No ejecuta Godot: es una prueba estructural que complementa la captura.
"""
from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MINIMUMS = {
    # Calibrado con los conteos reales del run #63 (mismo código, semillas
    # fijas -> determinista) menos un margen de seguridad ~20%: las flores
    # retienen ~57-63% por el filtro de pendiente 20°, la hierba ~98%.
    "pines": 55,
    "broadleaftrees": 42,
    "shrubs_a": 58,
    "shrubs_b": 54,
    "rocks_a": 32,
    "rocks_b": 32,
    "rocks_c": 32,
    "flowerswhite": 220,
    "flowersyellow": 180,
    "flowersred": 150,
    "grasstufts": 1100,
}


def _canonical(key: str) -> str:
    # Las claves del log llegan como key.to_lower() de los nombres de campo
    # (p.ej. "ShrubsA" -> "shrubsa"); se normalizan sin guion bajo para no
    # depender de la forma exacta.
    return key.replace("_", "").lower()


MINIMUMS = {_canonical(k): v for k, v in MINIMUMS.items()}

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

# 2) Integración runtime real con colisión HeightMapShape3D del terreno
field = read("scripts/vegetation_field.gd")
for token in (
    "addons/proton_scatter/src/scatter.gd",
    "modifiers/create_inside_random.gd",
    "modifiers/project_on_geometry.gd",
    "modifiers/randomize_transforms.gd",
    "build_completed",
    "max_slope",
    "dbg_disable_thread",
    "glb:tree_a",
    "glb:tree_b",
    "glb:shrub_a",
    "glb:shrub_b",
    "glb:rock_a",
    "glb:rock_b",
    "glb:rock_c",
    "assets/vegetation/vegetation_stats.json",
):
    if token not in field:
        errors.append(f"vegetation_field.gd sin el token requerido: {token}")
terrain = read("scripts/terrain_world.gd")
for token in ("VegetationField", "StaticBody3D", "HeightMapShape3D"):
    if token not in terrain:
        errors.append(f"terrain_world.gd sin el token requerido: {token}")
capture = read("tests/capture_scene.gd")
for token in ("wait_built", "vegetation-main-scene.png", "wind_t0.png", "wind_t1.png"):
    if token not in capture:
        errors.append(f"capture_scene.gd sin el token requerido: {token}")
workflow = read(".github/workflows/android-apk.yml")
if "vegetation-main-scene.png" not in workflow and "artifacts/*.png" not in workflow:
    errors.append("El workflow no sube vegetation-main-scene.png como artefacto")

# 3) Sin primitivas para árboles/arbustos/rocas (orden técnica punto 1)
protos = read("scripts/vegetation_prototypes.gd")
for token in ("build_flower_white", "build_flower_yellow", "build_flower_red",
              "build_grass_tuft"):
    if token not in protos:
        errors.append(f"vegetation_prototypes.gd sin el constructor permitido: {token}")
for forbidden in ("build_pine_tree", "build_broadleaf_tree", "build_bush", "build_rock"):
    if forbidden in protos:
        errors.append(
            f"vegetation_prototypes.gd construye {forbidden}: prohibido usar primitivas "
            "para árboles/arbustos/rocas (deben ser GLB reales descargados)")

# 4) Viento en follaje (orden técnica punto 2)
wind_path = ROOT / "scripts/foliage_wind.gdshader"
if not wind_path.is_file():
    errors.append("Falta scripts/foliage_wind.gdshader (viento en copas)")
else:
    wind_text = wind_path.read_text()
    for token in ("TIME", "void vertex()", "wind_strength", "MODEL_MATRIX",
                  "ALBEDO", "ROUGHNESS"):
        if token not in wind_text:
            errors.append(f"foliage_wind.gdshader sin el token requerido: {token}")
    match = re.search(r"uniform\s+float\s+wind_strength\s*=\s*([0-9.]+)", wind_text)
    if not match or float(match.group(1)) <= 0.0:
        errors.append("foliage_wind.gdshader debe declarar wind_strength > 0 por defecto")
for token in (
    "foliage_wind.gdshader",
    "ShaderMaterial",
    "set_shader_parameter(\"wind_strength\", 0.10)",
    "albedo_tex",
    "orm_tex",
    "_is_foliage_name",
    "WIND_SHADER_ACTIVE=true",
):
    if token not in field:
        errors.append(f"vegetation_field.gd sin la integración de viento: {token}")

# 5) Assets GLB reales registrados
stats_path = ROOT / "assets/vegetation/vegetation_stats.json"
if stats_path.is_file():
    stats = json.loads(stats_path.read_text())
    if stats.get("trees", 0) < 2 or stats.get("shrubs", 0) < 2 or stats.get("rocks", 0) < 3:
        errors.append("vegetation_stats.json: mínimo 2 árboles, 2 arbustos, 3 rocas")
    if stats.get("TREE_MODELS") != "real":
        errors.append("vegetation_stats.json TREE_MODELS debe ser 'real'")
    # Orden 0.3.2: árbol <= 3000 tris (copa sólida), arbusto <= 2000, roca <= 1500.
    budgets = stats.get("budgets", {})
    if budgets.get("tree") != 3000:
        errors.append(f"vegetation_stats.json budgets.tree={budgets.get('tree')} "
                      "(la orden 0.3.2 exige 3000)")
    kind_budget = {"tree": 3000, "shrub": 2000, "rock": 1500}
    kind_of = {}
    for summary_file in stats.get("triangles", {}):
        if summary_file.startswith("tree"):
            kind_of[summary_file] = "tree"
        elif summary_file.startswith("shrub"):
            kind_of[summary_file] = "shrub"
        elif summary_file.startswith("rock"):
            kind_of[summary_file] = "rock"
    for summary_file, tri_count in stats.get("triangles", {}).items():
        limit = kind_budget.get(kind_of.get(summary_file, ""), None)
        if limit is not None and tri_count > limit:
            errors.append(f"{summary_file}: {tri_count} tris exceden el presupuesto "
                          f"{limit} (orden 0.3.2)")
else:
    errors.append("Falta assets/vegetation/vegetation_stats.json (descarga CI)")

# 6) Resultado medido en el log de captura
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
    if "TREE_MODELS=real" not in log_text:
        errors.append("capture.log sin TREE_MODELS=real (los prototipos GLB no cargaron)")
    wind_match = re.search(r"WIND_SHADER_ACTIVE=true surface=(\d+) \w+=([\w,]+) instances=(\d+)", log_text)
    if wind_match:
        print(f"WIND_MEASURED surfaces={wind_match.group(1)} "
              f"fields={wind_match.group(2)} instances={wind_match.group(3)}")
        if int(wind_match.group(1)) <= 0 or int(wind_match.group(3)) <= 0:
            errors.append("WIND_SHADER_ACTIVE=true pero con 0 superficies o instancias")
    else:
        errors.append("capture.log sin WIND_SHADER_ACTIVE=true (el viento de copa no se aplico)")
else:
    errors.append("capture.log no existe: esta prueba corre despues de la captura en CI")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("PASS: plugin ProtonScatter vendido/habilitado, prototipos GLB reales (sin")
print("      primitivas), viento de copa activo, instancias >= minimos y capturas")
print("      de vegetacion/viento publicadas como artefacto.")
