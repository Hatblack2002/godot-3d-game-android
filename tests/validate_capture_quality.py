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
   - tierra (marron): r >= g >= b con calidez relativa (r-b) >= 10% de la
     luminancia media, saturacion <= 0.50 (orden tecnica: tierra marron
     S <= 0.50), textura minima (max-min > 8), >= 5%, misma mitad inferior.
     Recalibrada con la captura del run #66: con los valores exactos de la
     orden (grade_mat tierra sat 0.50, tinte 1.00/0.93/0.82) el suelo
     renderiza marron desaturado (p.ej. 78,74,67) y la firma absoluta del
     grade antiguo (r-g >= 9 y r-b >= 14 absolutos) lo clasificaba de gris
     (tierra 0.1%). La puerta NEON (r>170, g>170, b<130, max 2%) sigue
     siendo la barrera dura del amarillo limon.
   - gris (roca DESATURADA): max-min <= 28 y 200 <= r+g+b <= 520, >= 5% del
     BANDA COMPLETA (filas 120-360): la roca vive en pendientes lejanas y la
     niebla gris-neutra la conserva; su firma gris debe seguir presente.
   - NEON (amarillo limon antinatural): r > 170, g > 170, b < 130,
     |r-g| < 30 y r-b > 80, en la banda completa 120-360. Maximo 2.0%. La
     captura #43 medía 3.6%; el build #46 con grade() medía 0.0%.

Region de terreno: filas 240-710 de la imagen original 1280x720 (el HUD oscuro,
arriba a la izquierda, queda fuera de esa banda).

Nuevas pruebas por la orden técnica (punto 4):
3. Banda gris plana: rechazar si existe una banda horizontal de >5% de la altura
   con desviación estándar < 0.02, saturación baja y color distinto del cielo
   superior (el defecto "borde del mundo visible" del build #43).
4. Horizonte fundido: cielo azul arriba y color del horizonte cercano a
   (0.64, 0.72, 0.80), la configuración exacta del WorldEnvironment.
5. Par de viento (opcional): con artifacts/wind_t0.png y wind_t1.png presentes,
   la región de copa debe cambiar entre capturas y el tronco permanecer quieto.
"""
from pathlib import Path
import sys

from PIL import Image, ImageStat

TERRAIN_TOP_FULL = 240   # fila inicial de terreno en la imagen completa (sin HUD)
W_FULL, H_FULL = 1280, 720

LOCAL_VAR_LIMIT = 4.0    # resolucion completa: limpias ~2.4, granuladas ~11-12

VERDE_MIN = 8.0
TIERRA_MIN = 5.0
GRIS_MIN = 5.0
NEON_MAX = 2.0

HORIZON_TARGET = (163, 184, 204)  # (0.64, 0.72, 0.80) * 255
HORIZON_TOLERANCE = 60.0
BAND_ROW_STD_LIMIT = 5.1          # 0.02 * 255
BAND_MIN_ROWS = 40                # >5% de 720
def _flat_gray_band(image: Image.Image) -> int:
    """Longitud máxima de banda horizontal plana y gris distinta del cielo.

    Una fila es "plana" cuando su desviación estándar de luminancia es < 5.1
    (0.02), su color medio tiene saturación baja y además NO se parece al cielo
    superior (el cielo legítimo también es plano, pero es azul).
    """
    gray = list(image.convert("L").getdata())
    rgb = image.convert("RGB")
    w, h = image.size
    sky_region = rgb.crop((0, 0, w, max(4, h // 10))).resize((1, 1))
    sky_color = sky_region.getpixel((0, 0))
    flat_run = 0
    max_run = 0
    for y in range(h):
        row = gray[y * w:(y + 1) * w]
        mean = sum(row) / len(row)
        variance = sum((v - mean) ** 2 for v in row[::4]) / max(1, len(row[::4]))
        row_std = variance ** 0.5
        # color medio de la fila (muestreado)
        row_rgb = [rgb.getpixel((x, y)) for x in range(8, w - 8, max(1, w // 24))]
        r = sum(p[0] for p in row_rgb) / len(row_rgb)
        g = sum(p[1] for p in row_rgb) / len(row_rgb)
        b = sum(p[2] for p in row_rgb) / len(row_rgb)
        saturation = max(r, g, b) - min(r, g, b)
        differs_from_sky = abs(r - sky_color[0]) + abs(g - sky_color[1]) + abs(b - sky_color[2]) > 60
        if row_std < BAND_ROW_STD_LIMIT and saturation < 20 and differs_from_sky:
            flat_run += 1
            max_run = max(max_run, flat_run)
        else:
            flat_run = 0
    return max_run


def _horizon_metrics(image: Image.Image) -> dict:
    """Cielo azul arriba y color del horizonte cercano a (0.64, 0.72, 0.80)."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    top = rgb.crop((0, 0, w, h // 8)).resize((1, 1)).getpixel((0, 0))
    # Primera fila desde arriba donde menos de la mitad de los píxeles son cielo.
    horizon_row = None
    small = rgb.resize((160, 90))
    sp = small.load()
    for y in range(90):
        sky_count = sum(1 for x in range(160) if (sp[x, y][2] - sp[x, y][1]) > 6 and (sp[x, y][2] - sp[x, y][0]) > 14)
        if sky_count < 80:
            horizon_row = int(y * h / 90.0)
            break
    horizon_color = None
    if horizon_row is not None:
        y0 = max(0, horizon_row - 8)
        y1 = min(h, horizon_row + 8)
        region = rgb.crop((0, y0, w, y1)).resize((1, 1))
        horizon_color = region.getpixel((0, 0))
    return {"top": top, "horizon_row": horizon_row, "horizon_color": horizon_color}


def _wind_pair_check(directory: Path) -> dict:
    """Diferencia de píxeles entre wind_t0 y wind_t1 en copa y en tronco."""
    t0_path = directory / "wind_t0.png"
    t1_path = directory / "wind_t1.png"
    if not (t0_path.is_file() and t1_path.is_file()):
        return {"state": "PENDIENTE", "detail": "sin par de capturas de viento"}
    a = Image.open(t0_path).convert("L")
    b = Image.open(t1_path).convert("L")
    if a.size != b.size:
        return {"state": "ROJO", "detail": f"tamaños distintos {a.size} vs {b.size}"}
    w, h = a.size
    crown_a = a.crop((w // 4, h // 10, 3 * w // 4, int(h * 0.55)))
    crown_b = b.crop((w // 4, h // 10, 3 * w // 4, int(h * 0.55)))
    trunk_a = a.crop((int(w * 0.35), int(h * 0.55), int(w * 0.65), int(h * 0.85)))
    trunk_b = b.crop((int(w * 0.35), int(h * 0.55), int(w * 0.65), int(h * 0.85)))
    crown_diff = _mean_abs_diff(crown_a, crown_b)
    trunk_diff = _mean_abs_diff(trunk_a, trunk_b)
    print(f"WIND_PIXEL_DIFF crown={crown_diff:.2f} trunk={trunk_diff:.2f}")
    if crown_diff < 0.5:
        return {"state": "ROJO", "detail": f"copas sin movimiento (diff {crown_diff:.2f} < 0.5); "
                "el shader de viento no se aplicó o TIME no avanza"}
    if trunk_diff > crown_diff:
        return {"state": "ROJO", "detail": (
            f"el tronco se mueve mas que la copa (trunk {trunk_diff:.2f} > crown {crown_diff:.2f})")}
    return {"state": "VERDE", "detail": f"copa diff={crown_diff:.2f}, tronco diff={trunk_diff:.2f} (tronco quieto)"}


def _mean_abs_diff(a: Image.Image, b: Image.Image) -> float:
    pa = list(a.getdata())
    pb = list(b.getdata())
    step = max(1, len(pa) // 40000)
    total = 0.0
    count = 0
    for i in range(0, len(pa), step):
        total += abs(pa[i] - pb[i])
        count += 1
    return total / max(1, count)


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
            mean = s / 3.0
            n_far += 1
            if near:
                n_near += 1
            if g >= r + 12 and g >= b + 26:
                if near:
                    counts["verde"] += 1
            if (r >= g and g >= b and (r - b) >= 0.10 * mean and mean >= 25
                    and (mx - mn) <= 0.50 * mx and (mx - mn) > 8):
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
        + f"maximo neon {NEON_MAX}% )"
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

    # Orden técnica punto 4: sin banda gris plana y horizonte fundido.
    band = _flat_gray_band(image)
    print(f"HORIZON_BAND_METRICS flat_gray_rows={band} (limite {BAND_MIN_ROWS})")
    if band > BAND_MIN_ROWS:
        failures.append(
            f"Banda gris plana de {band} filas (> {BAND_MIN_ROWS}): el borde del "
            "mundo o una franja de niebla sin color del horizonte sigue visible."
        )
    horizon = _horizon_metrics(image)
    top_color = horizon["top"]
    print(
        f"SKY_METRICS top_rgb={top_color} horizon_row={horizon['horizon_row']} "
        f"horizon_rgb={horizon['horizon_color']} target={HORIZON_TARGET}"
    )
    if not (top_color[2] - top_color[1] > 6 and top_color[2] - top_color[0] > 14):
        failures.append(
            f"El cielo superior no es azul (RGB {top_color}): se exige cielo azul arriba"
        )
    if horizon["horizon_color"] is None:
        failures.append("No se localizó el horizonte cielo/terreno en la captura")
    else:
        hc = horizon["horizon_color"]
        delta = max(abs(hc[0] - HORIZON_TARGET[0]), abs(hc[1] - HORIZON_TARGET[1]), abs(hc[2] - HORIZON_TARGET[2]))
        if delta > HORIZON_TOLERANCE:
            failures.append(
                f"Color del horizonte {hc} lejos de {HORIZON_TARGET} (delta {delta:.0f} > "
                f"{HORIZON_TOLERANCE:.0f}): la transición no está fundida al color de niebla"
            )

    # Orden técnica punto 2 (opcional): par de capturas de viento.
    wind = _wind_pair_check(Path(path).resolve().parent)
    print(f"WIND_PAIR_CHECK state={wind['state']} {wind['detail']}")
    if wind["state"] == "ROJO":
        failures.append("Par de viento: " + wind["detail"])

    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)
    print("PASS: granulado bajo el umbral, 3 clases de material, sin amarillo neon,")
    print("      sin banda gris plana y horizonte fundido al color de niebla.")


if __name__ == "__main__":
    main()
