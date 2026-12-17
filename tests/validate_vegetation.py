#!/usr/bin/env python3
"""Valida la vegetación colocada y el pasto 3D (orden técnica 0.4).

Evidencia exigida:

1. Plugin vendido y habilitado: addons/proton_scatter (MIT), plugin.cfg con
   nombre ProtonScatter, y editor_plugins/enabled en project.godot. NOTA orden
   0.4: la colocación runtime ahora es el scatter determinista propio de
   vegetation_field.gd (MultiMesh por sectores con streaming de visibilidad);
   el plugin sigue vendido en addons/ como herramienta de editor.
2. Prototipos GLB reales descargados en CI (Quaternius CC0) para árboles,
   arbustos y rocas; vegetation_prototypes.gd NO construye árboles/arbustos/
   rocas con primitivas (solo flores).
3. Viento en copas: scripts/foliage_wind.gdshader existe, contiene TIME y
   void vertex(); vegetation_field.gd asigna ShaderMaterial con wind_strength
   > 0 a las superficies foliage*.
4. Colisiones (orden 0.4 punto 1): vegetation_field.gd publica props_registry
   y proto_shapes (tronco = cilindro; roca = hull convexo) para el
   CollisionManager de proximidad.
5. Pasto 3D real (orden 0.4 punto 4): grass_field.gd con MultiMesh, fade y
   viento; los GLB de pasto están en el manifiesto.
6. Resultado medido: capture.log debe contener TREE_MODELS=real,
   WIND_SHADER_ACTIVE=true, VEGETATION_STATS con un mínimo de instancias por
   campo (55% de lo pedido como margen) y GRASS_3D con instancias.
"""
from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
# Orden 0.4: objetivos por campo en un mapa de 1 km; minimos conservadores
# tras calibrar con los candidatos reales de la mascara de terreno (runs 90-91).
# de altura/pendiente descartan puntos de la rejilla determinista).
MINIMUMS = {
    "pines": 60,
    "broadleaftrees": 55,
    "shrubs_a": 150,
    "shrubs_b": 130,
    "rocks_a": 50,
    "rocks_b": 50,
    "rocks_c": 50,
    "flowerswhite": 120,
    "flowersyellow": 100,
    "flowersred": 80,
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

# 2) Integración runtime real con el terreno y registro de colisiones (0.4.1)
field = read("scripts/vegetation_field.gd")
for token in (
    "props_registry",
    "proto_shapes",
    "rock_hulls.json",
    "hull_radius",
    "trunk_radius",
    "max_slope",
    "SECTOR_VIS_DIST",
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
    "set_shader_parameter(\"wind_strength\", WIND_STRENGTH)",
    "albedo_tex",
    "orm_tex",
    "_is_foliage_name",
    "WIND_SHADER_ACTIVE=true",
):
    if token not in field:
        errors.append(f"vegetation_field.gd sin la integración de viento: {token}")

# 4b) Pasto 3D real (orden 0.4 punto 4): MultiMesh + fade + viento.
grass = read("scripts/grass_field.gd")
for token in ("GRASS_3D active=true", "RESCATTER", "fade_distance", "grass_a.glb",
              "grass_b.glb", "MultiMesh", "cast_shadow"):
    if token not in grass:
        errors.append(f"grass_field.gd sin el token requerido: {token}")
manager = read("scripts/collision_manager.gd")
for token in ("CREATE_RADIUS", "RELEASE_RADIUS", "CylinderShape3D",
              "ConvexPolygonShape3D", "COLLISION_REGISTRY", "PROXIMITY_COLLISION"):
    if token not in manager:
        errors.append(f"collision_manager.gd sin el token requerido: {token}")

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
    grass_match = re.search(r"GRASS_3D active=true instances=(\d+)", log_text)
    if grass_match:
        print(f"GRASS_MEASURED instances={grass_match.group(1)}")
        if int(grass_match.group(1)) < 600:
            errors.append("GRASS_3D con menos de 600 instancias (pasto 3D insuficiente; "
                          "el diseño ORDEN 0.7 son ~850 en radio 26 m)")
    else:
        errors.append("capture.log sin GRASS_3D active=true (el pasto 3D no se construyo)")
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
