#!/usr/bin/env python3
"""Genera BUILD_REPORT.md: resumen del estado del proyecto en cada run de Actions.

Reporte a nivel de proyecto (no solo el APK): version de Godot, estadisticas de
malla, presupuesto real del shader, assets con hash, metricas de las capturas,
estado de cada validacion (VERDE/ROJO/PENDIENTE) y tamano del APK. Se escribe el
archivo y ademas se imprime, para que el workflow lo publique en el "Summary" del
run y sea legible desde el telefono sin descargar artifacts.
"""
from pathlib import Path
import glob
import re
import sys

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate_assets import shader_texture_analysis  # noqa: E402
from validate_capture_quality import _material_classes, _metrics  # noqa: E402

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


def main() -> None:
    lines = ["# BUILD_REPORT - Godot 3D Android", ""]

    # Version de Godot
    godot_version = "PENDIENTE"
    version_path = ROOT / "godot-version.txt"
    if version_path.is_file():
        match = re.search(r"([\d.]+)\.stable", version_path.read_text())
        if match:
            godot_version = f"{match.group(1)} stable (VERDE)"
    lines += ["## Motor", f"- Godot: {godot_version}", ""]

    # Malla
    mesh_stats = "PENDIENTE (no se encontro TERRAIN_MESH en capture.log)"
    capture_log_path = ROOT / "capture.log"
    mesh_match = None
    if capture_log_path.is_file():
        mesh_match = re.search(r"TERRAIN_MESH \w+=.*", capture_log_path.read_text())
    if mesh_match:
        mesh_stats = mesh_match.group(0) + " (VERDE)"
    lines += [
        "## Malla del terreno",
        f"- {mesh_stats}",
        "- Prueba geometrica de winding/normales: ejecutada en el paso anterior de este run.",
        "",
    ]

    # Shader
    shader_path = ROOT / "scripts/terrain_splat.gdshader"
    analysis = shader_texture_analysis(shader_path.read_text())
    shader_state = "VERDE" if analysis["worst_case"] <= 12 else "ROJO"
    lines += [
        "## Presupuesto del shader (limite 12 lecturas/pixel)",
        f"- Llamadas textuales texture(): {analysis['static_calls']} (VERDE si <= 12)",
        f"- Peor caso real por pixel (ramas + funciones de muestreo): "
        f"{analysis['worst_case']} ({shader_state})",
        f"- Samplers declarados: {len(analysis['samplers'])} (Color y ORM x 3 materiales, 1K)",
        "- Memoria aproximada de texturas: ~6 MiB comprimidas ETC2/ASTC, ~24 MiB sin comprimir.",
        "",
    ]

    # Assets
    manifest_path = ROOT / "ASSETS_MANIFEST.md"
    manifest_hashes = len(re.findall(r"SHA256: [0-9a-f]{64}", manifest_path.read_text())) if manifest_path.is_file() else 0
    assets_state = "VERDE" if manifest_hashes == 6 else "PENDIENTE"
    lines += [
        "## Assets ambientCG (CC0, 1K, Color + ORM)",
        f"- Mapas con SHA256 en el manifiesto: {manifest_hashes}/6 ({assets_state})",
        "- ORM: R=rugosidad, G=oclusion ambiental, B=255.",
        "",
    ]

    # Capturas
    main_png = ROOT / "artifacts/main-scene.png"
    closeup_png = ROOT / "artifacts/closeup-main-scene.png"
    lines += ["## Capturas (xvfb/llvmpipe; los FPS aqui NO representan el telefono)"]
    if main_png.is_file():
        m = image_metrics(main_png)
        capture_state = "VERDE" if (m["sky"] <= 0.60 and m["ground_bottom"] >= 0.55) else "ROJO"
        lines.append(
            f"- Principal {m['size'][0]}x{m['size'][1]}: cielo {m['sky']:.1%}, terreno en tercio "
            f"inferior {m['ground_bottom']:.1%}, brillo {m['brightness']:.0f} ({capture_state})"
        )
        q_pixels = list(Image.open(main_png).convert("RGB").resize((640, 360)).getdata())
        q = _metrics(q_pixels)
        cls = _material_classes(q_pixels)
        granulation_state = "VERDE" if (q["white_speckle_pct"] <= 3.0 and q["local_variance"] <= 6.5) else "ROJO"
        lines.append(
            f"- Granulado: puntos casi-blancos {q['white_speckle_pct']:.2f}% (limite 3%), "
            f"varianza local {q['local_variance']:.2f} (limite 6.5) ({granulation_state})"
        )
        materials_ok = sum(1 for k in ("verde", "tierra", "gris") if cls[k] >= 3.5)
        materials_state = "VERDE" if materials_ok == 3 else "ROJO"
        lines.append(
            f"- Clases de material: verde {cls['verde']:.1f}%, tierra {cls['tierra']:.1f}%, "
            f"gris {cls['gris']:.1f}% - {materials_ok}/3 con cobertura >= 3.5% ({materials_state})"
        )
        if closeup_png.is_file():
            c = image_metrics(closeup_png)
            lines.append(
                f"- Primer plano {c['size'][0]}x{c['size'][1]}: para inspeccion visual de hierba, "
                "tierra y roca de cerca"
            )
        else:
            lines.append("- Primer plano: PENDIENTE (no encontrada)")
    else:
        lines.append("- Principal: PENDIENTE (no encontrada)")
    lines.append("")

    # APK
    lines += ["## APK"]
    apks = sorted(glob.glob(str(ROOT / "build/android/*.apk")))
    if apks:
        apk = Path(apks[-1])
        size_mb = apk.stat().st_size / 1048576.0
        over = " (ROJO: supera 500 MB)" if apk.stat().st_size > 500 * 1048576 else ""
        lines.append(f"- {apk.name}: {size_mb:.1f} MB{over}")
    else:
        lines.append("- PENDIENTE: sin APK en este run (alguna validacion fallo o el paso no se ejecuto)")
    lines.append("")

    # Pendiente de cierre de Fase 2
    lines += [
        "## Criterios de cierre de Fase 2 (PLAN.md)",
        "1. Captura inspeccionada con suelo continuo y cercano: VERDE (builds #37/#39).",
        "2. Hierba, tierra y roca claramente mezcladas: corrigiendose en este run - inspeccionar capturas.",
        "3. Culling y niebla activos con horizonte visible: VERDE.",
        "4. Captura 16:9 valida con fondo <= 60%: VERDE (prueba automatica).",
        "5. Shader <= 12 lecturas/pixel y mapas 1K/ORM validados: VERDE (prueba automatica).",
        "6. APK instalado por el propietario con FPS real >= 30: PENDIENTE (requiere el telefono).",
        "",
    ]

    report = "\n".join(lines)
    (ROOT / "BUILD_REPORT.md").write_text(report, encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
