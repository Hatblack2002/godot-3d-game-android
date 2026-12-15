#!/usr/bin/env python3
"""Pruebas de calidad visual de la captura exigidas por el propietario (Fase 2).

1. Granulado (varianza local): media de |pixel - promedio vecinal 5 puntos| a
   RESOLUCION COMPLETA en la region de terreno. Calibrado con capturas reales:
   - build #39 (granulada): 10.94    - #40: 11.93    - #41: 11.99
   - build #42 (mipmaps + anisotropico): 2.44
   El grano fino a escala de pixel se destruye al reducir la imagen: por eso la
   medida debe tomarse a resolucion completa. Limite 4.0 con margen en ambas
   direcciones (limpias ~2.4, granuladas ~11-12).
2. Clases de material: tres firmas de color en la region de terreno, cada una
   con cobertura minima:
   - verde (hierba): g >= r+12 y g >= b+30, >= 8%   (#39: 98.5%, #42: 20.4%)
   - tierra (tierra calida): r >= g y r-b >= 30, >= 8%   (#41: 0.5%, #42: 37.0%)
   - gris (roca desaturada): max-min <= 28 y 200 <= r+g+b <= 520, >= 5%
     (#41: 0.8%, #42: 10.7%)
   Las capturas con un solo material visible (#39/#40/#41) solo cumplen la firma
   verde y deben fallar.

Region de terreno: filas 240-710 de la imagen original 1280x720 (el HUD oscuro,
arriba a la izquierda, queda fuera de esa banda).
"""
from pathlib import Path
import sys

from PIL import Image

TERRAIN_TOP_FULL = 240   # fila inicial de terreno en la imagen completa (sin HUD)
W_FULL, H_FULL = 1280, 720

LOCAL_VAR_LIMIT = 4.0    # resolucion completa: limpias ~2.4, granuladas ~11-12

VERDE_MIN = 8.0
TIERRA_MIN = 8.0
GRIS_MIN = 5.0


def _fullres_local_variance(image: Image.Image) -> float:
    gray = list(image.convert("L").getdata())
    w, h = image.size
    total = 0.0
    count = 0
    for y in range(TERRAIN_TOP_FULL, h - 10, 2):
        for x in range(10, w - 10, 2):
            i = y * w + x
            neigh = (gray[i - 1] + gray[i + 1] + gray[i - w] + gray[i + w] + gray[i]) / 5.0
            total += abs(gray[i] - neigh)
            count += 1
    return total / count


def _material_classes(image: Image.Image) -> dict:
    resized = image.convert("RGB").resize((640, 360))
    pixels = list(resized.getdata())
    w = 640
    counts = {"verde": 0, "tierra": 0, "gris": 0}
    n = 0
    for y in range(120, 360):
        for x in range(w):
            r, g, b = pixels[y * w + x]
            n += 1
            mx = max(r, g, b)
            mn = min(r, g, b)
            s = r + g + b
            if g >= r + 12 and g >= b + 30:
                counts["verde"] += 1
            if r >= g and (r - b) >= 30:
                counts["tierra"] += 1
            if (mx - mn) <= 28 and 200 <= s <= 520:
                counts["gris"] += 1
    return {k: 100.0 * v / n for k, v in counts.items()}


def main() -> None:
    path = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts/main-scene.png")
    image = Image.open(path)
    if image.size != (W_FULL, H_FULL):
        raise SystemExit(f"FAIL: se esperaba captura 1280x720, se obtuvo {image.size}")

    variance = _fullres_local_variance(image)
    classes = _material_classes(image)
    print(f"GRANULATION_METRICS local_variance_fullres={variance:.2f} (limite {LOCAL_VAR_LIMIT})")
    print(
        "MATERIAL_CLASSES " + " ".join(f"{k}={v:.1f}%" for k, v in classes.items())
        + f" (minimos: verde {VERDE_MIN}%, tierra {TIERRA_MIN}%, gris {GRIS_MIN}%)"
    )

    failures = []
    if variance > LOCAL_VAR_LIMIT:
        failures.append(
            f"Granulado: varianza local a resolucion completa {variance:.2f} > {LOCAL_VAR_LIMIT} "
            "(los builds granulados #39/#40/#41 median 10.9-12.0; con mipmaps+aniso, 2.44)"
        )

    present = []
    if classes["verde"] >= VERDE_MIN:
        present.append("verde")
    if classes["tierra"] >= TIERRA_MIN:
        present.append("tierra")
    if classes["gris"] >= GRIS_MIN:
        present.append("gris")
    if len(present) < 3:
        failures.append(
            "Solo se reconocen "
            + (", ".join(present) if present else "ninguna")
            + " clases de material: se requieren verde >= 8%, tierra >= 8% y gris >= 5% "
            "(medido: " + ", ".join(f"{k}={classes[k]:.1f}%" for k in ("verde", "tierra", "gris")) + ")"
        )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)
    print("PASS: granulado bajo el umbral y 3 clases de material reconocibles en el terreno.")


if __name__ == "__main__":
    main()
