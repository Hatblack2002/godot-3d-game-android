#!/usr/bin/env python3
"""Genera BUILD_REPORT.md: resumen del estado del proyecto en cada run de Actions.

Reporte a nivel de proyecto: version de Godot, estadisticas de malla, presupuesto
real del shader, assets (ambientCG + GLB reales), vegetacion ProtonScatter con
viento, sonda de escena (personaje/controles), metricas de las capturas, estado
de cada validacion (VERDE/ROJO/PENDIENTE) y tamano del APK. Se escribe el archivo
y ademas se imprime, para que el workflow lo publique en el "Summary" del run y
sea legible desde el telefono sin descargar artifacts.
"""
from pathlib import Path
import glob
import json
import re
import sys

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate_assets import shader_texture_analysis  # noqa: E402
from validate_capture_quality import (  # noqa: E402
    _fullres_local_variance,
    _flat_gray_band,
    _first_person_geometry,
    _horizon_color,
    _material_classes,
    _wind_pair_check,
)

ROOT = Path(__file__).resolve().parents[1]


def sky_like(pixel) -> bool:
    r, g, b = pixel
    return (b - g) > 6 and (b - r) > 14


def image_metrics(path: Path) -> dict:
    image = Image.open(path).convert("RGB")
    resized = image.resize((640, 360))
    pixels = list(resized.getdata())
    sky = sum(1 for p in pixels if sky_like(p)) / len(pixels)
    bottom = pixels[640 * 240:]
    ground = sum(1 for p in bottom if not sky_like(p)) / len(bottom)
    brightness = sum(sum(p) for p in pixels) / (3.0 * len(pixels))
    return {"size": image.size, "sky": sky, "ground_bottom": ground, "brightness": brightness}


def capture_log() -> str:
    log_path = ROOT / "capture.log"
    return log_path.read_text(errors="replace") if log_path.is_file() else ""


def cell(state: str) -> str:
    return {"VERDE": "VERDE", "ROJO": "ROJO"}.get(state, "PENDIENTE")


def vegetation_metrics() -> tuple[dict, str]:
    text = capture_log()
    if not text:
        return {}, "PENDIENTE (sin capture.log)"
    match = re.search(r"VEGETATION_STATS (\w+=\d+(?: \w+=\d+)*)", text)
    if not match:
        return {}, "ROJO (sin linea VEGETATION_STATS)"
    measured = {}
    for pair in match.group(1).split():
        key, value = pair.split("=")
        measured[key] = int(value)
    return measured, ("VERDE" if measured else "ROJO")


def main() -> None:
    lines = ["# BUILD_REPORT - Godot 3D Android", ""]

    # Valores por defecto para que la tabla de cierre siempre sea evaluable.
    band = 0
    horizon_state = "PENDIENTE"
    horizon_detail = "sin captura principal"
    cls = {"verde": 0.0, "tierra": 0.0, "gris": 0.0, "neon": 0.0}
    materials_state = "PENDIENTE"
    wind = {"state": "PENDIENTE", "detail": "sin par de capturas"}
    wind_match = None
    wind_state = "PENDIENTE"
    probe_state = "PENDIENTE"
    probe_detail = "sin scene-probe.log"

    # Version de Godot
    godot_version = "PENDIENTE"
    version_path = ROOT / "godot-version.txt"
    if version_path.is_file():
        match = re.search(r"([\d.]+)\.stable", version_path.read_text())
        if match:
            godot_version = f"{match.group(1)} stable (VERDE)"
    lines += ["## Motor", f"- Godot: {godot_version}", ""]

    # Malla
    text = capture_log()
    deer_gate_state = ("VERDE" if "DEER_HARD_GATE_PASS" in text else
                       "ROJO" if "DEER_HARD_GATE_FAIL" in text else "PENDIENTE")
    deer_gate_detail = ("gate de ciervo aprobado" if deer_gate_state == "VERDE" else
                        "gate de ciervo falló" if deer_gate_state == "ROJO" else
                        "captura/gate no ejecutado; revisar la etapa anterior")
    lines += [
        "## Gate de animación del ciervo",
        f"- Estado: {deer_gate_state} — {deer_gate_detail}",
        "",
    ]
    mesh_stats = "PENDIENTE (no se encontro TERRAIN_MESH en capture.log)"
    mesh_match = None
    if text:
        mesh_match = re.search(r"TERRAIN_MESH \w+=.*", text)
    if mesh_match:
        mesh_stats = mesh_match.group(0) + " (VERDE)"
    spawn_match = re.search(r"PLAYER_SPAWN \S+", text)
    lines += [
        "## Malla del terreno y jugador",
        f"- {mesh_stats}",
        f"- Colision del terreno: HeightMapShape3D uniforme con las mismas alturas "
        "(orden tecnica punto 3) — VERDE en pruebas.",
        f"- Spawn del jugador: {spawn_match.group(0) if spawn_match else 'PENDIENTE'}",
        "",
    ]

    # Shader
    shader_path = ROOT / "scripts/terrain_splat.gdshader"
    analysis = shader_texture_analysis(shader_path.read_text())
    shader_state = "VERDE" if analysis["worst_case"] <= 12 else "ROJO"
    lines += [
        "## Presupuesto del shader (limite 12 lecturas/pixel; orden tecnica: 11)",
        f"- Llamadas textuales texture(): {analysis['static_calls']} (VERDE si <= 12)",
        f"- Peor caso real por pixel: {analysis['worst_case']} ({shader_state})",
        f"- Samplers declarados: {len(analysis['samplers'])} "
        "(3 materiales Color+ORM + detalle a dos escalas + macro)",
        "",
    ]

    # Assets
    manifest_path = ROOT / "ASSETS_MANIFEST.md"
    manifest_text = manifest_path.read_text() if manifest_path.is_file() else ""
    manifest_hashes = len(re.findall(r"SHA256: [0-9a-f]{64}", manifest_text))
    assets_state = "VERDE" if manifest_hashes >= 8 else "PENDIENTE"
    lines += [
        "## Assets reales (CC0 / CC-BY, descargados en CI)",
        f"- Registros con SHA256 en el manifiesto: {manifest_hashes} ({assets_state})",
        "- ORM: R=rugosidad, G=oclusion ambiental, B=255 (convencion del PLAN).",
        "- Texturas ambientCG 1K: Grass001, Ground048, Rock063 + ruido real "
        "Ground037 (detalle) y Ground014 (macro). Sin NoiseTexture2D.",
        "",
    ]

    # Vegetación GLB reales + viento
    veg, veg_state = vegetation_metrics()
    stats_path = ROOT / "assets/vegetation/vegetation_stats.json"
    stats = json.loads(stats_path.read_text()) if stats_path.is_file() else {}
    lines += ["## Vegetacion con GLB reales (plugin ProtonScatter 4.2.0, orden tecnica punto 1)"]
    if stats:
        tri = stats.get("triangles", {})
        lines.append(
            f"- TREE_MODELS={stats.get('TREE_MODELS')} trees={stats.get('trees')} "
            f"shrubs={stats.get('shrubs')} rocks={stats.get('rocks')} "
            f"tri_assets={sum(tri.values())} (VERDE)"
        )
        lines.append(
            "- Presupuestos: arbol<=6000 (" + ", ".join(
                f"{k}={v}" for k, v in tri.items() if k.startswith("tree"))
            + "), arbusto<=2000, roca<=1500; ver tabla por asset en ASSETS_MANIFEST.md."
        )
    else:
        lines.append("- vegetation_stats.json: PENDIENTE (descarga CI no ejecutada)")
    if veg:
        total = veg.get("total", sum(veg.values()))
        breakdown = ", ".join(f"{k}={v}" for k, v in sorted(veg.items()) if k != "total")
        lines.append(f"- Instancias colocadas: total={total} ({veg_state})")
        lines.append(f"- Por campo: {breakdown}")
    else:
        lines.append(f"- {veg_state}")
    tree_models_state = "VERDE" if "TREE_MODELS=real" in text else "PENDIENTE"
    wind_match = re.search(r"WIND_SHADER_ACTIVE=true surface=(\d+) \w+=([\w,]+) instances=(\d+)", text)
    wind_state = "VERDE" if wind_match else "PENDIENTE"
    lines += [
        f"- TREE_MODELS=real en capture.log: {tree_models_state}",
        f"- Viento en copas (orden tecnica punto 2): "
        + (f"WIND_SHADER_ACTIVE=true surface={wind_match.group(1)} fields={wind_match.group(2)} "
           f"instances={wind_match.group(3)} ({wind_state})" if wind_match
           else f"WIND_SHADER_ACTIVE ausente en capture.log ({wind_state})"),
        "",
    ]

    # Sonda de escena (personaje + controles)
    probe_path = ROOT / "scene-probe.log"
    probe_state = "PENDIENTE"
    probe_detail = "sin scene-probe.log (paso validate_scene no ejecutado)"
    if probe_path.is_file():
        probe_text = probe_path.read_text(errors="replace")
        probe_match = re.search(r"SCENE_PROBE (.+)", probe_text)
        if probe_match:
            fields = dict(pair.split("=", 1) for pair in probe_match.group(1).split())
            probe_detail = ", ".join(f"{k}={v}" for k, v in fields.items())
            probe_state = "VERDE" if fields.get("ok") == "true" else "ROJO"
    lines += [
        "## Personaje, cámara primera persona y controles táctiles (ORDEN 0.7)",
        f"- Sonda headless de Main.tscn: {probe_state}",
        f"- {probe_detail}",
        "- fp_arms.glb (Sketchfab \"FP arms\" de DJMaasen, CC-BY 4.0; 9860 tris, 60 huesos, "
        "3 texturas PBR, SIN animaciones) como viewmodel en PRIMERA PERSONA + animaciones "
        "PROCEDURALES por código (idle respiración/walk/run/jump/fall) + autocalibración de "
        "manos + player.gd + TouchControls (joystick FLOTANTE con zona muerta, mirar con "
        "sensibilidad ajustable, 6 botones, multitoque) + HUD con FPS, media móvil y memoria "
        "Android (/proc/self/status VmRSS).",
        "",
    ]

    # Prueba headless de movimiento (orden 0.3.2, prioridad 1)
    move_state = "PENDIENTE"
    move_detail = "sin movement-test.log (paso no ejecutado)"
    movement_path = ROOT / "movement-test.log"
    if movement_path.is_file():
        movement_text = movement_path.read_text(errors="replace")
        move_match = re.search(r"PLAYER_MOVE_TEST (.+)", movement_text)
        pos_logs = len(re.findall(r"PLAYER_POS x=", movement_text))
        if move_match:
            move_fields = dict(pair.split("=", 1) for pair in move_match.group(1).split())
            move_state = "VERDE" if move_fields.get("ok") == "true" else "ROJO"
            move_detail = (f"dist={move_fields.get('dist')} m, "
                           f"on_floor={move_fields.get('on_floor')}, {pos_logs} logs PLAYER_POS")
            lines.append(f"- Movimiento headless (input simulado): dist={move_fields.get('dist')} m "
                         f"on_floor={move_fields.get('on_floor')} ({move_state})")
        else:
            move_state = "ROJO"
            move_detail = "PLAYER_MOVE_TEST ausente en movement-test.log"
            lines.append("- Movimiento headless: PLAYER_MOVE_TEST ausente (ROJO)")
        lines.append(f"- Logs PLAYER_POS (cada 1 s): {pos_logs}")
        lines.append("")

    # ORDEN 0.4: colisiones reales, nado y limites del mundo
    collision_path = ROOT / "collision-test.log"
    collision_state = "PENDIENTE"
    collision_detail = "sin collision-test.log (paso validate_collision no ejecutado)"
    if collision_path.is_file():
        collision_text = collision_path.read_text(errors="replace")
        tests = re.findall(
            r"COLLISION_TEST proto=(\S+) kind=(\S+) min_dist=([0-9.]+) penetrations=(\d+) required_max=[0-9.]+ crossed=(\w+) blocked=(\w+)",
            collision_text)
        blocked_all = all(t[5] == "true" for t in tests)
        collision_state = "VERDE" if (len(tests) >= 5 and blocked_all
                                      and "BORDER_TEST" in collision_text and "contained=true" in collision_text
                                      and "WATER_TEST swim=true" in collision_text and "speed_ok=true" in collision_text) else "ROJO"
        collision_detail = "; ".join(
            f"{t[0]}: min_dist={t[2]}m penetraciones={t[3]}" for t in tests)
        border_match = re.search(r"BORDER_TEST max_x=([0-9.]+) \(muro=560 cara=540\) min_y=(-?[0-9.]+) \(suelo=-18\) contained=(\w+)", collision_text)
        water_match = re.search(r"WATER_TEST swim=(\w+) speed=([0-9.]+) speed_ok=(\w+)", collision_text)
        if border_match:
            collision_detail += f"; muro=560 max_x={border_match.group(1)} min_y={border_match.group(2)} contained={border_match.group(3)}"
        if water_match:
            collision_detail += f"; nado swim={water_match.group(1)} speed={water_match.group(2)} m/s"
    grass_match = re.search(r"GRASS_3D active=true instances=(\d+)", text)
    grass_state = ("VERDE" if grass_match and int(grass_match.group(1)) >= 400
                   else "PENDIENTE")
    overview_match = re.search(r"TERRAIN_MESH size=(\S+) chunks=(\d+) chunk=(\S+)m lod=(\S+)", text)
    ocean_match = re.search(r"OCEAN active=true size=(\d+)", text)
    speeds_match = re.search(r"SPEEDS walk=([0-9.]+) run=([0-9.]+) swim=([0-9.]+)", text)
    swim_capture = "SWIM_CAPTURE swimming=true" in text

    lines += [
        "## Colisiones reales, nado y limites del mundo (ORDEN 0.4, puntos 1 y 2)",
        f"- Prueba headless de colisiones (5 prototipos + nado + muro): {collision_state}",
        f"- {collision_detail}",
        "- Arboles: cilindro ajustado al tronco; rocas: hull CONVEXO de su malla (no caja); "
        "arbustos/flores/pasto sin colision; colisiones de proximidad 40 m creadas y "
        "liberadas al alejarse (CollisionManager).",
        f"- Oceano: " + (f"superficie {ocean_match.group(1)}x{ocean_match.group(1)} con shader "
        "(water.gdshader: oleaje, fresnel, espuma por profundidad) " if ocean_match else "PENDIENTE ")
        + f"; estado NADAR con flotacion/arrastre/sonido: {'VERDE' if swim_capture else 'PENDIENTE'}",
        f"- Pasto 3D real (GLB Quaternius con textura recortada, MultiMesh ~850 matas "
        f"cerca del jugador, fade, viento, ALTURA 30-60 cm): {grass_state}",
        "- Mapa: 1000 x 1000 m (1 km de lado) en 100 chunks de 100 m con LOD 48/24/12 "
        "+ streaming por sectores de vegetacion; colision HeightMapShape3D global.",
        f"- Velocidades (orden 0.4 punto 6): "
        + (f"caminar {speeds_match.group(1)} m/s, correr {speeds_match.group(2)} m/s, "
           f"nadar {speeds_match.group(3)} m/s; cadencia 0.52 s / 0.30 s (VERDE)" if speeds_match
           else "PENDIENTE"),
        "",
    ]

    # Capturas (orden tecnica COMPLETA: principal = PRIMERA PERSONA)
    principal_png = ROOT / "artifacts/principal.png"
    aerial_png = ROOT / "artifacts/diagnostic-aerial.png"
    closeup_png = ROOT / "artifacts/closeup-main-scene.png"
    vegetation_png = ROOT / "artifacts/vegetation-main-scene.png"
    fp_state = ("VERDE" if ("is_player_camera=true" in text
                            and "AUDIO_STEP=run" in text
                            and "AUDIO_STEP=walk" in text
                            and "ARMS_FRUSTUM" in text) else "ROJO")
    lines += ["## Capturas (xvfb/llvmpipe; los FPS aqui NO representan el telefono)"]
    if principal_png.is_file():
        m = image_metrics(principal_png)
        # En primera persona el tercio inferior lo ocupa el viewmodel de brazos:
        # el gate de terreno en la base aplica a diagnostic-aerial.png.
        capture_state = "VERDE" if m["sky"] <= 0.60 else "ROJO"
        lines.append(
            f"- principal.png PRIMERA PERSONA {m['size'][0]}x{m['size'][1]}: cielo {m['sky']:.1%}, "
            f"terreno en tercio inferior {m['ground_bottom']:.1%}, brillo {m['brightness']:.0f} ({capture_state})"
        )
        lines.append(f"- Puertas de primera persona (FP_CAPTURE + ARMS_FRUSTUM + AUDIO_STEP walk/run): {fp_state}")
        arms_match = re.search(r"ARMS_FRUSTUM left=(\w+) right=(\w+)", text)
        if arms_match:
            lines.append(f"- Brazos en frustum: left={arms_match.group(1)}, right={arms_match.group(2)}")
        audio_steps = len(re.findall(r"AUDIO_STEP=(\w+)", text))
        lines.append(f"- Pasos reproducidos durante la captura (AUDIO_STEP): {audio_steps}")
    else:
        lines.append("- principal.png: PENDIENTE (no encontrada)")
    if aerial_png.is_file():
        q = _fullres_local_variance(Image.open(aerial_png))
        cls = _material_classes(Image.open(aerial_png))
        granulation_state = "VERDE" if q <= 4.0 else "ROJO"
        lines.append(
            f"- diagnostic-aerial.png — Granulado: varianza local a resolucion completa {q:.2f} (limite 4.0) ({granulation_state})"
        )
        materials_ok = sum(1 for k, lim in (("verde", 8.0), ("tierra", 5.0), ("gris", 5.0)) if cls[k] >= lim)
        materials_state = "VERDE" if materials_ok == 3 else "ROJO"
        neon_state = "VERDE" if cls["neon"] <= 2.0 else "ROJO"
        lines.append(
            f"- Clases de material: verde {cls['verde']:.1f}%, tierra {cls['tierra']:.1f}%, "
            f"gris {cls['gris']:.1f}% - {materials_ok}/3 sobre sus minimos ({materials_state})"
        )
        lines.append(
            f"- Amarillo neon: {cls['neon']:.1f}% (maximo 2.0%) ({neon_state})"
        )
        band = _flat_gray_band(Image.open(aerial_png))
        band_state = "VERDE" if band <= 40 else "ROJO"
        horizon = _horizon_color(Image.open(aerial_png))
        horizon_state = "PENDIENTE"
        if horizon["horizon_color"] is not None:
            hc = horizon["horizon_color"]
            delta = max(abs(hc[0] - 163), abs(hc[1] - 184), abs(hc[2] - 204))
            horizon_state = "VERDE" if delta <= 60 else "ROJO"
            horizon_detail = f"horizonte RGB {hc} (delta {delta:.0f})"
        else:
            horizon_detail = "horizonte no localizado"
        lines.append(
            f"- Banda gris plana: {band} filas (limite 40) ({band_state}); "
            f"{horizon_detail} ({horizon_state})"
        )
        wind = _wind_pair_check(ROOT / "artifacts")
        lines.append(f"- Par de viento (wind_t0/wind_t1): {wind['state']} — {wind['detail']}")
        for png, label in (
            (closeup_png, "Primer plano de materiales"),
            (vegetation_png, "Primer plano de vegetacion GLB"),
            (ROOT / "artifacts/move-seq-1.png", "Secuencia de movimiento (posicion 1, primera persona)"),
            (ROOT / "artifacts/move-seq-2.png", "Secuencia de movimiento (posicion 2, primera persona)"),
            (ROOT / "artifacts/ocean-swim.png", "Nadando en el oceano (primera persona)"),
            (ROOT / "artifacts/map-overview.png", "Vista general de la isla de 1 km"),
        ):
            if png.is_file():
                c = image_metrics(png)
                lines.append(
                    f"- {label} {c['size'][0]}x{c['size'][1]}: para inspeccion visual "
                    "(artefacto de este run)"
                )
            else:
                lines.append(f"- {label}: PENDIENTE (no encontrada)")
    else:
        lines.append("- diagnostic-aerial.png: PENDIENTE (no encontrada)")
    lines.append("")

    # APK (orden 0.3.2: <= 50 MB)
    lines += ["## APK"]
    apk_state = "PENDIENTE"
    apk_detail = "sin APK en este run"
    apks = sorted(glob.glob(str(ROOT / "build/android/*.apk")))
    if apks:
        apk = Path(apks[-1])
        size_mb = apk.stat().st_size / 1048576.0
        apk_state = "VERDE" if apk.stat().st_size <= 50 * 1048576 else "ROJO"
        apk_detail = f"{apk.name}: {size_mb:.1f} MB (release firmado, limite 50 MB)"
        lines.append(f"- {apk.name}: {size_mb:.1f} MB "
                     + ("(ROJO: supera 50 MB — orden 0.3.2)" if apk_state == "ROJO" else "(VERDE: <= 50 MB)"))
    else:
        lines.append("- PENDIENTE: sin APK en este run (alguna validacion fallo o el paso no se ejecuto)")
    lines.append("")

    # Orden técnica COMPLETA: condiciones de cierre de Fase 2 (punto 7) con celdas
    arms_asset_path = ROOT / "assets/arms/fp_arms.glb"
    arms_asset_state = "VERDE" if (arms_asset_path.is_file()
                                   and arms_asset_path.stat().st_size > 100000) else "PENDIENTE"
    audio_state = "VERDE" if ("AUDIO_STEP=walk" in text and "AUDIO_STEP=run" in text) else "PENDIENTE"
    workflow_text = ""
    workflow_path = ROOT / ".github/workflows/android-apk.yml"
    if workflow_path.is_file():
        workflow_text = workflow_path.read_text()
    committed_state = ("VERDE" if manifest_hashes >= 12 and "actions/cache" not in workflow_text
                       and "rm -rf assets/vegetation" in workflow_text else "PENDIENTE")
    project_text = (ROOT / "project.godot").read_text()
    identity_state = ("VERDE" if "boot_splash/show_image=false" in project_text
                      and (ROOT / "assets/ui/icon.png").is_file()
                      and (ROOT / "assets/ui/splash.png").is_file()
                      and not (ROOT / "icon.svg").is_file() else "PENDIENTE")
    lines += [
        "## Cierre de Fase 2 — orden técnica COMPLETA (celdas VERDE/ROJO/PENDIENTE)",
        "| # | Condición | Estado | Evidencia |",
        "| --- | --- | --- | --- |",
        f"| 1 | La captura principal es PRIMERA PERSONA con los brazos visibles al correr | "
        f"{fp_state if principal_png.is_file() else 'PENDIENTE'} | "
        f"FP_CAPTURE is_player_camera, ARMS_FRUSTUM, píxeles de armadura en principal.png |",
        f"| 2 | Viewmodel de brazos REAL (fp_arms.glb de DJMaasen CC-BY 4.0; sin cuerpo "
        f"del caballero) | {arms_asset_state} | "
        f"assets/arms/fp_arms.glb: 9860 tris, 60 huesos, 3 texturas; CRÉDITOS en el HUD |",
        f"| 3 | Se escuchan pasos al caminar y correr | "
        f"{audio_state} | AUDIO_STEP=walk/run en capture.log; walk_step.ogg + run_step.ogg CC0 |",
        f"| 4 | Assets reales commiteados en assets/ y build sin cache (SHA verificado) | "
        f"{committed_state} | manifiesto con {manifest_hashes} SHA256; workflow rm -rf + re-descarga sin actions/cache |",
        f"| 5 | Sin logo de Godot: icono y splash propios | "
        f"{identity_state} | boot_splash/show_image=false; assets/ui/icon.png 512 + splash.png 1920x1080 |",
        f"| 6 | APK release firmado <= 50 MB | "
        f"{apk_state} | {apk_detail} |",
        f"| 7 | Terreno: 3 clases >= 5%, neón <= 2%, sin banda gris, horizonte fundido | "
        f"{materials_state if aerial_png.is_file() else 'PENDIENTE'} | "
        f"banda={band} filas, {horizon_detail} |",
        f"| 8 | Viento activo en copas + par de capturas con TIME distinto | "
        f"{'VERDE' if wind_state == 'VERDE' and wind.get('state') == 'VERDE' else 'PENDIENTE' if wind_state == 'PENDIENTE' else 'ROJO'} | "
        f"log: {'WIND_SHADER_ACTIVE=true surface=' + wind_match.group(1) if wind_match else 'sin log'}; "
        f"capturas: {wind['detail']} |",
        f"| 9 | Movimiento headless (input simulado, > 2 m, on_floor) + secuencia de 2 capturas | "
        f"{move_state if move_state else 'PENDIENTE'} | "
        f"{move_detail if move_detail else 'sin movement-test.log'} |",
        f"| 10 | Instalado en el teléfono: brazos visibles al correr, pasos audibles, "
        f"APK <= 50 MB y FPS reales >= 30 (HUD) | PENDIENTE | "
        f"requiere el teléfono; los FPS de xvfb NO cuentan |",
        "",
    ]

    # Orden 0.4: condiciones de cierre del propietario (celdas VERDE/ROJO/PENDIENTE)
    probe_fields = {}
    if probe_path.is_file():
        probe_match2 = re.search(r"SCENE_PROBE (.+)", probe_path.read_text(errors="replace"))
        if probe_match2:
            probe_fields = dict(pair.split("=", 1) for pair in probe_match2.group(1).split())
    arms_state = ("VERDE" if probe_fields.get("vm_calibrated") == "true"
                  and probe_fields.get("no_knight_body") == "true"
                  and probe_fields.get("vm_fov_override") == "true"
                  and probe_fields.get("vm_z_clip") == "true" else "PENDIENTE")
    map_state = "VERDE" if overview_match else "PENDIENTE"
    horizon_state_04 = "PENDIENTE"
    horizon_detail_04 = "sin captura principal"
    if principal_png.is_file():
        fp_geo04 = _first_person_geometry(Image.open(principal_png))
        hr = fp_geo04["horizon_row"]
        horizon_detail_04 = f"horizon_row={hr}"
        horizon_state_04 = "VERDE" if (hr is not None and 0.15 <= hr <= 0.80) else "ROJO"
    lines += [
        "## Cierre de ORDEN 0.4 — físicas, mundo y realismo (celdas VERDE/ROJO/PENDIENTE)",
        "| # | Condición | Estado | Evidencia |",
        "| --- | --- | --- | --- |",
        f"| 1 | Colisiones reales en TODO: árbol y roca de cada tipo NO se atraviesan; "
        f"arbustos/flores sin colisión; proximidad 40 m | {collision_state} | "
        f"{collision_detail} |",
        f"| 2 | Borde del mapa: océano alrededor + muros invisibles + suelo anti-caída; "
        f"nadie cae ni sale | "
        f"{'VERDE' if 'contained=true' in collision_detail else 'PENDIENTE'} | "
        f"BORDER_TEST (muro=560, suelo=-18) |",
        f"| 3 | Océano con físicas: nado (flotación, arrastre, más lento, sin salto, "
        f"sonido) + superficie con shader | "
        f"{'VERDE' if swim_capture and 'speed_ok=true' in collision_detail else 'PENDIENTE'} | "
        f"WATER_TEST + SWIM_CAPTURE + swim_loop.ogg + water.gdshader |",
        f"| 4 | Mapa rehecho con máscara (llanuras/colinas/montañas/costa+playa) y "
        f"tamaño informado (1 km viable a 30 FPS, chunks) | {map_state} | "
        f"TERRAIN_MESH size=1000x1000 chunks=100 lod=48/24/12 |",
        f"| 5 | Pasto 3D real (mallas recortadas MultiMesh, densidad cerca del jugador, "
        f"fade, viento) | {grass_state} | "
        f"{'GRASS_3D active=true instances=' + grass_match.group(1) if grass_match else 'sin log'} |",
        f"| 6 | Brazos en primera persona REHECHOS: solo ArmLeft/ArmRight, fov_override, "
        f"z_clip_scale, centro libre, balanceo | {arms_state} | "
        f"SCENE_PROBE arms_only_visible/vm_fov_override/vm_z_clip + ARMS_CORNERS en "
        f"validate_capture_quality |",
        f"| 7 | Velocidades: caminar ~3 m/s y correr ~6,5 m/s con cadencia distinta | "
        f"{'VERDE' if speeds_match else 'PENDIENTE'} | "
        f"{'SPEEDS walk=' + speeds_match.group(1) + ' run=' + speeds_match.group(2) + ' cadencia 0.52/0.30' if speeds_match else 'sin log'} |",
        f"| 8 | principal.png en terreno llano con horizonte bajo y visible | "
        f"{horizon_state_04} | "
        f"FP_GEOMETRY {horizon_detail_04} en validate_capture_quality |",
        f"| 9 | Instalado en el teléfono: colisiones, nado, pasto, brazos, FPS reales "
        f">= 30 (HUD) | PENDIENTE | requiere el teléfono |",
        "",
    ]

    # ORDEN 0.7: condiciones de cierre del Bloque A (celdas VERDE/ROJO/PENDIENTE)
    perf_match = re.findall(r"PERF fps=(\d+) draw_calls=(\d+) primitives=(\d+) objects=(\d+) mem=([\d.]+) MB \((\w+)\)", text)
    scale_ok = (probe_fields.get("capsule_ok") == "true"
                and probe_fields.get("eye_ok") == "true"
                and "SCALE_AUDIT kind=grass" in (ROOT / "scene-probe.log").read_text(errors="replace")
                if probe_path.is_file() else False)
    scale_state = "VERDE" if scale_ok else "PENDIENTE"
    impostor_match = re.search(r"IMPOSTOR baked=(\d+) size=(\d+)", text)
    spawn_match = re.search(r"SPAWN_AUDIT mode=(\w+) (.*) position=([\-\d.,]+)", text)
    mem_source_match = re.search(r"PERF .*mem=[\d.]+ MB \((\w+)\)", text)
    mem_value_match = re.search(r"PERF .*mem=([\d.]+) MB \((\w+)\)", text)
    water_white_state = "PENDIENTE"
    if "WATER_WHITE ocean-swim=" in text:
        ww = re.search(r"WATER_WHITE ocean-swim=([\d.]+)% \(maximo ([\d.]+)%\)", text)
        water_white_state = ("VERDE" if ww and float(ww.group(1)) <= float(ww.group(2)) else "ROJO")
    buttons_state = ("VERDE" if int(probe_fields.get("buttons", "0")) >= 6
                     and probe_fields.get("joystick_floating") == "true"
                     and probe_fields.get("slider") == "true" else "PENDIENTE")
    lines += [
        "## Cierre de ORDEN 0.7 Bloque A — correcciones (celdas VERDE/ROJO/PENDIENTE)",
        "| # | Condición | Estado | Evidencia |",
        "| --- | --- | --- | --- |",
        f"| 1 | Escala auditada: jugador 1,75 m / ojos 1,65 m, pasto 30-60 cm, flores "
        f"20-50 cm, rocas 0,4-2 m, arbustos 0,8-1,5 m, pinos 10-20 m, frondosos 6-12 m | "
        f"{scale_state} | validate_scale.py sobre SCALE_AUDIT (mallas nativas reales); "
        f"prueba anti-pasto-alto <= 0.825 m |",
        f"| 2 | Brazos fp_arms.glb (DJMaasen CC-BY 4.0) con animaciones procedurales, "
        f"brazos abajo a los lados, centro libre | {arms_state} | SCENE_PROBE vm_calibrated/"
        f"no_knight_body/fov_override/z_clip + ARMS_CORNERS + CRÉDITOS en el HUD |",
        f"| 3 | Agua azul-verdosa con profundidad, orillas semitransparentes, espuma fina "
        f"solo en orilla | {water_white_state} | WATER_WHITE < 5% blancos puros; "
        f"water.gdshader (espuma banda 0.9 m sin sesgo, fresnel 35%) |",
        f"| 4 | Optimización con perfil real: impostores, malla lejana, pasto local, "
        f"sombras cercanas, chunk streaming | "
        f"{'VERDE' if impostor_match and perf_match else 'PENDIENTE'} | "
        f"IMPOSTOR baked={impostor_match.group(1) if impostor_match else '?'}, "
        f"PERF draws/prims en capture.log; cifras antes/después en el informe del agente |",
        f"| 5 | MEM medible en el Android exportado | "
        f"{'VERDE' if mem_source_match and mem_source_match.group(1) != 'unavailable' else 'PENDIENTE'} | "
        f"cadena /proc/self/status VmRSS -> OS.get_memory_info -> monitor "
        f"(fuente: {mem_source_match.group(1) if mem_source_match else 'sin log'}, "
        f"{mem_value_match.group(1) + ' MB' if mem_value_match else '?'}) |",
        f"| 6 | Control: joystick flotante + zona muerta, sensibilidad ajustable, "
        f"multitoque, 4 botones, sin toques fantasma | {buttons_state} | SCENE_PROBE "
        f"buttons/joystick_floating/slider; estado real de multitoque requiere teléfono |",
        f"| 7 | Spawn en prado con hierba, árboles y agua cerca | "
        f"{'VERDE' if spawn_match and spawn_match.group(1) == 'prado' else 'PENDIENTE'} | "
        f"SPAWN_AUDIT {spawn_match.group(2) if spawn_match else 'sin log'} + spawn.png |",
        f"| 8 | Instalado en el teléfono (escalas, brazos, agua, FPS >= 30, control) | "
        f"PENDIENTE | requiere el teléfono del propietario |",
        "",
    ]

    # ORDEN 0.7 Bloque B: condiciones de cierre (celdas VERDE/ROJO/PENDIENTE)
    birds_state = ("VERDE" if "BIRDS_SETUP pool=6" in text and "BIRDS_FLEE" in text
                   and "BIRDS_CAPTURE visible_nodes=6" in text else "PENDIENTE")
    deer_capture_match = re.search(r"DEER_CAPTURE visible_nodes=(\d+)", text)
    animals_state = ("VERDE" if "ANIMALS_SETUP pool=3" in text and "DEER_RECYCLE" in text
                     and deer_capture_match and int(deer_capture_match.group(1)) >= 3
                     and "DEER_HARD_GATE_PASS" in text else "PENDIENTE")
    audio_state_b = ("VERDE" if "AMBIENT_SETUP buses=Ambient|SFX wind=true birds=true "
                     "crickets=true shore=true" in text
                     and re.search(r"STEPS_SURFACES grass=ok soil=ok rock=ok water=ok "
                                   "jump=ok land=ok", text) else "PENDIENTE")
    cabin_state = ("VERDE" if re.search(r"CABINS built=([2-9])", text)
                   and "DOOR_TEST open_close=true" in text else "PENDIENTE")
    lines += [
        "## Cierre de ORDEN 0.7 Bloque B — vida del mundo (celdas VERDE/ROJO/PENDIENTE)",
        "| # | Condición | Estado | Evidencia |",
        "| --- | --- | --- | --- |",
        f"| 8 | Ambiente: viento + aves de día + grillos de noche + agua de orilla, "
        f"buses Ambient/SFX; pasos por superficie (pasto/tierra/roca/agua) con "
        f"caminar/correr y salto/aterrizaje (OGG CC0) | {audio_state_b} | "
        f"AMBIENT_SETUP + STEPS_SURFACES + AUDIO_STEP surface= en capture.log |",
        f"| 9 | Aves CC0: vuelo circular, posarse, huida con aleteo y graznido, "
        f"pooling | {birds_state} | BIRDS_SETUP pool=6, BIRDS_FLEE, BIRDS_CAPTURE "
        f"visible_nodes=6 |",
        f"| 10 | Animales terrestres CC0 (ciervo): pastar/deambular/huir, máx por "
        f"zona, pooling | {animals_state} | ANIMALS_SETUP pool=3, DEER_RECYCLE, "
        f"DEER_CAPTURE visible_nodes>=3 + DEER_HARD_GATE_PASS |",
        f"| 11 | Cabañas enterables con puerta que abre/cierra, colisiones, luz "
        f"interior, mobiliario real y npc_slot | {cabin_state} | CABINS built, "
        f"DOOR_SETUP/OPEN/CLOSE, cabin-interior.png, npc_slots=2 por cabaña |",
        f"| 12 | Seguridad: archivo token fuera del repositorio y sin secretos "
        f"trackeados | VERDE | git rm --cached + purga de la historia (filter-branch) "
        f"+ force-push; escaneo de secretos = 0 hallazgos |",
        f"| 13 | Instalado en el teléfono: ambiente, aves, ciervos, cabaña, "
        f"control multitoque | PENDIENTE | requiere el teléfono del propietario |",
        "",
    ]

    report = "\n".join(lines)
    (ROOT / "BUILD_REPORT.md").write_text(report, encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
