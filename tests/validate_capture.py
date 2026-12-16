#!/usr/bin/env python3
"""Valida la captura: 16:9 horizontal, sin fondo plano dominante y con terreno segmentado.

Mejora exigida por PLAN.md (Fase 2, Captura y validación visual): segmentar el
terreno para no confundir un cielo legítimo con fondo vacío. Clasificación por
píxel: un píxel es "cielo/niebla" cuando el azul domina sobre el verde y sobre el
rojo (el cielo procedural y la niebla clara cumplen esto; la hierba, la tierra y
la roca no). El HUD oscuro no se clasifica como cielo, así que no distorsiona la
banda inferior.
"""
from collections import Counter
from pathlib import Path
import sys

from PIL import Image

MIN_SKY_FRACTION = 0.008   # debe verse algo de cielo/horizonte (captura #39: 2.2%)
MAX_SKY_FRACTION = 0.60    # techo PLAN: fondo/cielo/niebla no puede superar el 60%
MIN_BOTTOM_GROUND = 0.55   # el terreno debe ocupar el tercio inferior (captura #39: 100%)


def sky_like(pixel: tuple[int, int, int]) -> bool:
    r, g, b = pixel
    return (b - g) > 6 and (b - r) > 14


def main() -> None:
    path = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts/principal.png")
    # --fp: la captura es PRIMERA PERSONA — el tercio inferior contiene el
    # viewmodel de brazos (armadura gris-azulada que la firma de cielo clasifica
    # como cielo), así que el gate de terreno en la base solo aplica a las
    # capturas de terreno (diagnostic-aerial).
    first_person = "--fp" in sys.argv[2:]
    image = Image.open(path).convert("RGB")
    if image.width <= image.height or not 1.70 <= image.width / image.height <= 1.80:
        raise SystemExit(f"FAIL: se esperaba captura horizontal 16:9, se obtuvo {image.size}")

    resized = image.resize((640, 360))
    pixels = list(resized.getdata())
    total = len(pixels)

    # 1) Color plano dominante (cuantizado en niveles de 16) <= 60%.
    bins = Counter(tuple(channel // 16 for channel in pixel) for pixel in pixels)
    _, dominant_count = bins.most_common(1)[0]
    dominant_ratio = dominant_count / total

    # 2) Segmentación cielo/terreno.
    sky_total = sum(1 for pixel in pixels if sky_like(pixel)) / total
    bottom_third = pixels[640 * 240 :]
    ground_bottom = sum(1 for pixel in bottom_third if not sky_like(pixel)) / len(bottom_third)

    print(
        f"CAPTURE_METRICS dominant_flat={dominant_ratio:.1%} sky_total={sky_total:.1%} "
        f"ground_bottom_third={ground_bottom:.1%} size={image.size}"
    )

    failures = []
    if dominant_ratio > 0.60:
        failures.append(f"Color plano dominante {dominant_ratio:.1%} > 60%: fondo vacío o niebla total")
    if sky_total > MAX_SKY_FRACTION:
        failures.append(f"Cielo/niebla {sky_total:.1%} > {MAX_SKY_FRACTION:.0%} del encuadre")
    if sky_total < MIN_SKY_FRACTION:
        failures.append(
            f"Cielo/niebla {sky_total:.1%} < {MIN_SKY_FRACTION:.1%}: sin horizonte visible o cielo lavado"
        )
    if first_person:
        print("FP_CAPTURE_GATE terreno en base omitido (el viewmodel ocupa el tercio inferior; "
              "el terreno se verifica en diagnostic-aerial.png)")
    elif ground_bottom < MIN_BOTTOM_GROUND:
        failures.append(
            f"Solo {ground_bottom:.1%} de terreno en el tercio inferior (< {MIN_BOTTOM_GROUND:.0%}): "
            "el terreno no ocupa la base del encuadre"
        )
    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)

    if first_person:
        print(
            "PASS: primera persona 16:9, color plano <= 60%, horizonte visible "
            "(brazos/viewmodel verificados por validate_capture_quality)."
        )
    else:
        print(
            "PASS: 16:9, color plano <= 60%, horizonte visible y terreno ocupando la base del encuadre."
        )


if __name__ == "__main__":
    main()
