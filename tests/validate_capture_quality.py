#!/usr/bin/env python3
"""Pruebas de calidad visual de la captura exigidas por el propietario (Fase 2).

1. Granulado/varianza local: mide la varianza local de alta frecuencia de la
   region de terreno y la fraccion de puntos casi-blancos de aliasing, y falla
   si superan sus umbrales. Calibrado con capturas reales:
   - build #39 (granulada): puntos casi-blancos 4.78% (cutoff 630), varianza local 3.88
   - build #40: 0.01% / 4.29    - build #41: 0.05% / 4.36
   El detector de puntos blancos es el gate real del granulado (el moteado de #39
   era aliasing casi blanco); la varianza local queda como gate de regresion gruesa.
   El cutoff 630 evita falsos positivos con roca clara a pleno sol.
2. Clases de material: clasifica los pixeles del terreno en familias de color
   (verde= hierba, tierra= tierra, gris= roca, cielo_niebla, otro) y exige al
   menos 3 clases de material con cobertura >= 3.5% cada una. En #39/#40/#41 la
   familia verde cubria 94-100% y tierra/gris ~0%: con un solo material visible
   esta prueba debe fallar.

Region de terreno: filas 120-360 de la imagen reducida a 640x360 (dos tercios
inferiores, el HUD oscuro queda fuera).
"""
from pathlib import Path
import sys

from PIL import Image

TERRAIN_TOP = 120  # fila inicial de la region de terreno en 640x360
W, H = 640, 360

WHITE_SUM_CUTOFF = 630     # r+g+b > 630 ~ pixel casi blanco (promedio > 210)
WHITE_SPECKLE_LIMIT = 3.0  # % maximo; #39 tenia 4.78% (cutoff 630), limpias 0.01-0.05%
LOCAL_VAR_LIMIT = 6.5      # media |px - promedio vecinal 5 ptos|; limpias 4.3-4.4

MATERIAL_MIN_COVERAGE = 3.5  # % minimo por clase de material (verde/tierra/gris)


def _terrain_pixels(image: Image.Image):
    resized = image.convert("RGB").resize((W, H))
    return list(resized.getdata())


def _metrics(pixels) -> dict:
    gray = [(r + g + b) / 3.0 for r, g, b in pixels]
    n = 0
    white = 0
    var_sum = 0.0
    for y in range(TERRAIN_TOP, H - 1):
        row = y * W
        for x in range(1, W - 1):
            i = row + x
            n += 1
            r, g, b = pixels[i]
            if r + g + b > WHITE_SUM_CUTOFF:
                white += 1
            neigh = (gray[i - 1] + gray[i + 1] + gray[i - W] + gray[i + W] + gray[i]) / 5.0
            var_sum += abs(gray[i] - neigh)
    return {
        "white_speckle_pct": 100.0 * white / n,
        "local_variance": var_sum / n,
    }


def _material_classes(pixels) -> dict:
    fam = {"verde": 0, "tierra": 0, "gris": 0, "cielo_niebla": 0, "otro": 0}
    n = 0
    for y in range(TERRAIN_TOP, H):
        row = y * W
        for x in range(W):
            r, g, b = pixels[row + x]
            n += 1
            if (b - g) > 6 and (b - r) > 14:
                fam["cielo_niebla"] += 1
            elif g > r + 8 and g >= b:
                fam["verde"] += 1
            elif r > g and r >= b and (r - b) > 15:
                fam["tierra"] += 1
            elif abs(r - g) <= 14 and abs(g - b) <= 14:
                fam["gris"] += 1
            else:
                fam["otro"] += 1
    return {k: 100.0 * v / n for k, v in fam.items()}


def main() -> None:
    path = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts/main-scene.png")
    image = Image.open(path)
    pixels = _terrain_pixels(image)

    m = _metrics(pixels)
    classes = _material_classes(pixels)
    print(
        f"GRANULATION_METRICS white_speckle={m['white_speckle_pct']:.2f}% "
        f"(limite {WHITE_SPECKLE_LIMIT}%) local_variance={m['local_variance']:.2f} "
        f"(limite {LOCAL_VAR_LIMIT})"
    )
    print(
        "MATERIAL_CLASSES " + " ".join(f"{k}={v:.1f}%" for k, v in classes.items())
    )

    failures = []
    if m["white_speckle_pct"] > WHITE_SPECKLE_LIMIT:
        failures.append(
            f"Granulado: {m['white_speckle_pct']:.2f}% de puntos casi-blancos en el terreno "
            f"(limite {WHITE_SPECKLE_LIMIT}%; el build #39 fallido tenia 4.78% al cutoff 630)"
        )
    if m["local_variance"] > LOCAL_VAR_LIMIT:
        failures.append(
            f"Varianza local de alta frecuencia {m['local_variance']:.2f} > {LOCAL_VAR_LIMIT}"
        )

    material_families = ["verde", "tierra", "gris"]
    present = [k for k in material_families if classes[k] >= MATERIAL_MIN_COVERAGE]
    if len(present) < 3:
        failures.append(
            "Solo se reconocen "
            + (", ".join(present) if present else "ninguna")
            + " clases de material (verde/tierra/gris) con cobertura >= "
            f"{MATERIAL_MIN_COVERAGE}%: se requieren las 3 (medido: "
            + ", ".join(f"{k}={classes[k]:.1f}%" for k in material_families)
            + ")"
        )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)
    print(
        "PASS: granulado bajo el umbral y 3 clases de material reconocibles en el terreno."
    )


if __name__ == "__main__":
    main()
