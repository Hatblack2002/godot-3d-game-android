#!/usr/bin/env python3
"""Pruebas de calidad visual de la captura exigidas por el propietario (Fase 2).

1. Granulado (varianza local): media de |pixel - promedio vecinal 5 puntos| a
   RESOLUCION COMPLETA en la region de terreno. Calibrado con capturas reales:
   - build #39 (granulada): 10.94    - #40: 11.93    - #41: 11.99
   - build #42 (mipmaps + anisotropico): 2.44
   El grano fino a escala de pixel se destruye al reducir la imagen: por eso la
   medida debe tomarse a resolucion completa. Limite 4.0 con margen en ambas
   direcciones (limpias ~2.4, granuladas ~11-12).
2. Clases de material: firmas de color en la region de terreno, cada una con
   cobertura minima. Correccion exigida tras el build #43 (cumbres amarillo
   limon, RGB medio 197,201,105) y recalibrada tras el build #46 (niebla que
   lava el campo medio):
   - verde (hierba): g >= r+12 y g >= b+26, >= 8%, medida en la MITAD INFERIOR
     del encuadre (filas 180-360). Alli la niebla es < ~25% (densidad 0.0042
     y terreno desde ~25 m); la firma no se puede exigir a 100 m de distancia
     donde la perspectiva atmosferica legitima lava el color.
   - tierra (marron calido): r >= g, r-g >= 9 y r-b >= 14, >= 5%, misma mitad
     inferior. Calibrado con la captura #56 medida: la tierra del anillo y de
     los nucleos ocupa ~28% del tercio cercano con r-g 9-16 y r-b 14-22 (la
     niebla azulada de la perspectiva atmosferica reduce r-b); el limon del
     #43 medía r-g <= 5 y r-b ~ 92: queda fuera por ambos lados y la puerta
     NEON (r>170, g>170, b<130, max 2%) es la barrera dura del amarillo.
   - gris (roca DESATURADA): max-min <= 28 y 200 <= r+g+b <= 520, >= 5% del
     BANDA COMPLETA (filas 120-360): la roca vive en pendientes lejanas y la
     niebla gris-neutra la conserva; su firma gris debe seguir presente.
   - NEON (amarillo limon antinatural): r > 170, g > 170, b < 130,
     |r-g| < 30 y r-b > 80, en la banda completa 120-360. Maximo 2.0%. La
     captura #43 medía 3.6%; el build #46 con grade() medía 0.0%.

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
TIERRA_MIN = 5.0
GRIS_MIN = 5.0
NEON_MAX = 2.0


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
    counts = {"verde": 0, "tierra": 0, "gris": 0, "neon": 0}
    n_far = 0      # banda 120-360: roca, neon
    n_near = 0     # banda 180-360: hierba y tierra (niebla baja)
    for y in range(120, 360):
        near = y >= 180
        for x in range(w):
            r, g, b = pixels[y * w + x]
            mx = max(r, g, b)
            mn = min(r, g, b)
            s = r + g + b
            n_far += 1
            if near:
                n_near += 1
            if g >= r + 12 and g >= b + 26:
                if near:
                    counts["verde"] += 1
            if r >= g and (r - g) >= 9 and (r - b) >= 14 and (r - b) <= 150:
                if near:
                    counts["tierra"] += 1
            if (mx - mn) <= 28 and 200 <= s <= 520:
                counts["gris"] += 1
            if r > 170 and g > 170 and b < 130 and abs(r - g) < 30 and (r - b) > 80:
                counts["neon"] += 1
    return {
        "verde": 100.0 * counts["verde"] / n_near,
        "tierra": 100.0 * counts["tierra"] / n_near,
        "gris": 100.0 * counts["gris"] / n_far,
        "neon": 100.0 * counts["neon"] / n_far,
    }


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
        + f" (minimos: verde {VERDE_MIN}%, tierra {TIERRA_MIN}%, gris {GRIS_MIN}%; "
        + f"maximo neon {NEON_MAX}%)"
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
            + " clases de material: se requieren verde >= 8%, tierra >= 5% y gris >= 5% "
            "(medido: " + ", ".join(f"{k}={classes[k]:.1f}%" for k in ("verde", "tierra", "gris")) + ")"
        )
    if classes["neon"] > NEON_MAX:
        failures.append(
            f"NEON: {classes['neon']:.1f}% de pixeles amarillo limon saturado "
            f"(> {NEON_MAX:.1f}% maximo; la captura #43 media 3.6% con RGB "
            "(197,201,105)). Bajar saturacion/exposicion hasta tonos naturales."
        )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)
    print("PASS: granulado bajo el umbral, 3 clases de material y sin amarillo neon.")


if __name__ == "__main__":
    main()
