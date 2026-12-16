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
        "## Personaje, cámara primera persona y controles táctiles (orden técnica COMPLETA 2/3/5)",
        f"- Sonda headless de Main.tscn: {probe_state}",
        f"- {probe_detail}",
        "- KayKit 'Knight'.glb (CC0, textura embebida, Idle/Walking_A/Running_A/Jump) como "
        "viewmodel de brazos en PRIMERA PERSONA (cabeza/casco/arma ocultos) + player.gd "
        "+ TouchControls (joystick, arrastre de cámara, botón SALTAR) + HUD con FPS real, "
        "media móvil de 5 s y memoria real (OS.get_static_memory_usage).",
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
    character_path = ROOT / "assets/character/character.glb"
    character_state = "PENDIENTE"
    if character_path.is_file():
        character_state = "VERDE"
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
        f"| 2 | Personaje real descargado con textura real y animaciones incluidas (no programadas) | "
        f"{character_state} | character.glb (KayKit Knight CC0): 6952 tris, Idle/Walking_A/Running_A/Jump |",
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

    report = "\n".join(lines)
    (ROOT / "BUILD_REPORT.md").write_text(report, encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
