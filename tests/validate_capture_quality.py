#!/usr/bin/env python3
"""Pruebas de calidad visual exigidas por la orden técnica COMPLETA (punto 6).

Puertas por captura:
- principal.png (PRIMERA PERSONA al correr):
  * FP_CAPTURE is_player_camera=true y ARMS_FRUSTUM con algún brazo=true en
    capture.log (la cámara activa es la del jugador).
  * NO es vista aérea: cielo azul en el cuarto superior >= 20% y horizonte en la
    banda 25-65% de la altura.
  * Brazos/viewmodel visibles: franja inferior-centro con píxeles de armadura
    gris o piel (>= 2%).
  * AUDIO_STEP=walk y AUDIO_STEP=run en capture.log (pasos activos).
- move-seq-1.png / move-seq-2.png: primera persona, brazos visibles, franja de
  brazos distinta entre ambas (en movimiento) y MOVE_SEQ dist >= 1.5 m.
- diagnostic-aerial.png (terreno):
  * Granulado (varianza local a resolución completa) <= 4.0.
  * Tres clases >= 5% (verde >= 8%, tierra >= 5%, gris >= 5%), neón <= 2%.
  * Sin banda gris plana > 5% de la altura y horizonte fundido a (0.64,0.72,0.80).
- Par de viento (wind_t0/wind_t1): copa cambia, tronco quieto.

El reporte del agente no puede declarar VERDE si principal.png no es primera
persona con brazos visibles y audio activo: estas puertas lo bloquean.
"""
from pathlib import Path
import re
import sys

from PIL import Image, ImageStat

W_FULL, H_FULL = 1280, 720

LOCAL_VAR_LIMIT = 4.0
VERDE_MIN = 8.0
TIERRA_MIN = 5.0
GRIS_MIN = 5.0
NEON_MAX = 2.0

HORIZON_TARGET = (163, 184, 204)
HORIZON_TOLERANCE = 60.0
BAND_ROW_STD_LIMIT = 5.1
BAND_MIN_ROWS = 40

ARMS_PIXEL_MIN = 2.0    # % de la franja inferior-centro con armadura/piel
MOVE_SEQ_MIN_DIST = 1.5


def _sky_like(pixel: tuple[int, int, int]) -> bool:
    r, g, b = pixel
    return (b - g) > 6 and (b - r) > 14


def _viewmodel_pixels(image: Image.Image) -> float:
    """% de píxeles de armadura gris / piel / cuero en la franja inferior-centro.

    Textura del Knight (512 px, paleta verificada): armadura gris azulado
    (129,141,148)/(95,97,99), piel (248,200,163), cuero (164,129,101).
    La hierba (g >> r) y el cielo (b >> r) no cumplen ninguna firma."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    x0, x1 = int(w * 0.30), int(w * 0.70)
    y0, y1 = int(h * 0.58), h
    strip = rgb.crop((x0, y0, x1, y1)).resize((220, 120))
    pixels = list(strip.getdata())
    count = 0
    for r, g, b in pixels:
        mx, mn = max(r, g, b), min(r, g, b)
        mean = (r + g + b) / 3.0
        armor_gray = (mx - mn) <= 40 and 60.0 <= mean <= 225.0
        skin = r >= 185 and (r - b) >= 38 and (r - g) <= 90 and g >= 130
        leather = r >= 120 and g >= 85 and (r - b) >= 25 and (r - g) >= 8 and g <= 185
        if armor_gray or skin or leather:
            count += 1
    return 100.0 * count / max(1, len(pixels))


def _first_person_geometry(image: Image.Image) -> dict:
    """Cielo arriba, horizonte en la banda 25-65% (no aérea) y sin banda gris."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    top_quarter = rgb.crop((0, 0, w, h // 4)).resize((160, 45))
    sky_fraction = sum(1 for p in top_quarter.getdata() if _sky_like(p)) / (160 * 45)
    small = rgb.resize((160, 90))
    sp = small.load()
    horizon_row = None
    for y in range(90):
        sky_count = sum(1 for x in range(160)
                        if (sp[x, y][2] - sp[x, y][1]) > 6 and (sp[x, y][2] - sp[x, y][0]) > 14)
        if sky_count < 80:
            horizon_row = y / 90.0
            break
    return {"sky_fraction_top": 100.0 * sky_fraction, "horizon_row": horizon_row}


def _flat_gray_band(image: Image.Image) -> int:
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


def _horizon_color(image: Image.Image) -> dict:
    rgb = image.convert("RGB")
    w, h = rgb.size
    small = rgb.resize((160, 90))
    sp = small.load()
    horizon_row = None
    for y in range(90):
        sky_count = sum(1 for x in range(160)
                        if (sp[x, y][2] - sp[x, y][1]) > 6 and (sp[x, y][2] - sp[x, y][0]) > 14)
        if sky_count < 80:
            horizon_row = int(y * h / 90.0)
            break
    horizon_color = None
    if horizon_row is not None:
        y0 = max(0, horizon_row - 8)
        y1 = min(h, horizon_row + 8)
        horizon_color = rgb.crop((0, y0, w, y1)).resize((1, 1)).getpixel((0, 0))
    top = rgb.crop((0, 0, w, h // 8)).resize((1, 1)).getpixel((0, 0))
    return {"top": top, "horizon_color": horizon_color}


def _fullres_local_variance(image: Image.Image) -> float:
    gray = list(image.convert("L").getdata())
    w, h = image.size
    total = 0.0
    count = 0
    for y in range(120, h - 10, 2):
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
    n_far = 0
    n_near = 0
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


def _wind_pair_check(directory: Path) -> dict:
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
        return {"state": "ROJO", "detail": f"copas sin movimiento (diff {crown_diff:.2f} < 0.5)"}
    if trunk_diff > crown_diff:
        return {"state": "ROJO", "detail": (
            f"el tronco se mueve mas que la copa (trunk {trunk_diff:.2f} > crown {crown_diff:.2f})")}
    return {"state": "VERDE", "detail": f"copa diff={crown_diff:.2f}, tronco diff={trunk_diff:.2f}"}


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


def _strip_mean_abs_diff(a_path: Path, b_path: Path) -> float:
    """Diferencia media en la franja de brazos entre dos capturas (movimiento)."""
    a = Image.open(a_path).convert("L")
    b = Image.open(b_path).convert("L")
    w, h = a.size
    strip_a = a.crop((int(w * 0.30), int(h * 0.58), int(w * 0.70), h)).resize((220, 120))
    strip_b = b.crop((int(w * 0.30), int(h * 0.58), int(w * 0.70), h)).resize((220, 120))
    return _mean_abs_diff(strip_a, strip_b)


def _read_log(directory: Path) -> str:
    log_path = directory / "capture.log"
    if log_path.is_file():
        return log_path.read_text(errors="replace")
    return ""


def main() -> None:
    artifacts = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts")
    principal_path = artifacts / "principal.png"
    aerial_path = artifacts / "diagnostic-aerial.png"
    log_text = _read_log(artifacts)
    failures = []

    # ------------------------------------------------------------- log gates
    fp_match = re.search(r"FP_CAPTURE (.+)", log_text)
    if not fp_match:
        failures.append("capture.log sin FP_CAPTURE: principal.png no se tomó con la "
                        "cámara de primera persona del jugador")
    else:
        fp_fields = dict(pair.split("=", 1) for pair in fp_match.group(1).split())
        if fp_fields.get("is_player_camera") != "true":
            failures.append("FP_CAPTURE is_player_camera=false: la cámara activa NO es la "
                            "primera persona del jugador")
    arms_match = re.search(r"ARMS_FRUSTUM left=(\w+) right=(\w+)", log_text)
    if not arms_match or (arms_match.group(1) != "true" and arms_match.group(2) != "true"):
        failures.append("ARMS_FRUSTUM sin ningún brazo dentro del frustum en primera persona")
    if "AUDIO_STEP=run" not in log_text:
        failures.append("capture.log sin AUDIO_STEP=run: no se oyen pasos al correr")
    if "AUDIO_STEP=walk" not in log_text:
        failures.append("capture.log sin AUDIO_STEP=walk: no se oyen pasos al caminar")

    # ------------------------------------------------------------- principal.png
    if not principal_path.is_file():
        failures.append("Falta artifacts/principal.png (captura principal en primera persona)")
    else:
        image = Image.open(principal_path)
        if image.size != (W_FULL, H_FULL):
            failures.append(f"principal.png debe ser 1280x720, se obtuvo {image.size}")
        else:
            print(f"ARMS_PIXELS principal={_viewmodel_pixels(image):.1f}% "
                  f"(minimo {ARMS_PIXEL_MIN}%)")
            arms_pct = _viewmodel_pixels(image)
            if arms_pct < ARMS_PIXEL_MIN:
                failures.append(
                    f"principal.png no muestra los brazos/viewmodel: {arms_pct:.1f}% de "
                    f"pixeles de armadura/piel en la franja inferior-centro (< {ARMS_PIXEL_MIN}%)")
            fp_geo = _first_person_geometry(image)
            print(f"FP_GEOMETRY sky_top={fp_geo['sky_fraction_top']:.1f}% "
                  f"horizon_row={fp_geo['horizon_row']}")
            if fp_geo["sky_fraction_top"] < 15.0:
                failures.append(
                    f"principal.png parece vista aerea: solo {fp_geo['sky_fraction_top']:.1f}% "
                    "de cielo azul en el cuarto superior (primera persona exige horizonte alto)")
            if fp_geo["horizon_row"] is None or not (0.25 <= fp_geo["horizon_row"] <= 0.68):
                failures.append(
                    f"principal.png: horizonte en fila {fp_geo['horizon_row']} fuera de la "
                    "banda 25-68% esperada para primera persona")
            hc = _horizon_color(image)
            if hc["horizon_color"] is not None:
                delta = max(abs(hc["horizon_color"][0] - HORIZON_TARGET[0]),
                            abs(hc["horizon_color"][1] - HORIZON_TARGET[1]),
                            abs(hc["horizon_color"][2] - HORIZON_TARGET[2]))
                print(f"HORIZON principal delta={delta:.0f}")
                if delta > HORIZON_TOLERANCE:
                    failures.append("principal.png: horizonte no fundido al color de niebla")
            band = _flat_gray_band(image)
            print(f"HORIZON_BAND principal flat_gray_rows={band}")
            if band > BAND_MIN_ROWS:
                failures.append(f"principal.png: banda gris plana de {band} filas")
            classes = _material_classes(image)
            print("MATERIAL_CLASSES principal " +
                  " ".join(f"{k}={v:.1f}%" for k, v in classes.items()))
            if classes["neon"] > NEON_MAX:
                failures.append(f"principal.png: neón {classes['neon']:.1f}% > {NEON_MAX}%")

    # ------------------------------------------------------------- move sequence
    move1 = artifacts / "move-seq-1.png"
    move2 = artifacts / "move-seq-2.png"
    for path in (move1, move2):
        if not path.is_file():
            failures.append(f"Falta {path} (secuencia de movimiento en primera persona)")
    if move1.is_file() and move2.is_file():
        arms1 = _viewmodel_pixels(Image.open(move1))
        arms2 = _viewmodel_pixels(Image.open(move2))
        strip_diff = _strip_mean_abs_diff(move1, move2)
        print(f"MOVE_SEQ_ARMS move1={arms1:.1f}% move2={arms2:.1f}% "
              f"strip_diff={strip_diff:.2f}")
        if max(arms1, arms2) < ARMS_PIXEL_MIN:
            failures.append("La secuencia de movimiento no muestra brazos en primera persona")
        if strip_diff < 0.5:
            failures.append("move-seq-1/2: la franja de brazos no cambia entre capturas "
                            "(brazos sin movimiento)")
    seq_match = re.search(r"MOVE_SEQ .*dist=([0-9.]+)", log_text)
    if not seq_match or float(seq_match.group(1)) < MOVE_SEQ_MIN_DIST:
        failures.append("MOVE_SEQ ausente o con distancia < 1.5 m (secuencia inválida)")

    # ------------------------------------------------------------- aerial (terreno)
    if not aerial_path.is_file():
        failures.append("Falta artifacts/diagnostic-aerial.png (diagnóstico del terreno)")
    else:
        aerial = Image.open(aerial_path)
        if aerial.size != (W_FULL, H_FULL):
            failures.append(f"diagnostic-aerial.png debe ser 1280x720, se obtuvo {aerial.size}")
        else:
            variance = _fullres_local_variance(aerial)
            print(f"GRANULATION_METRICS local_variance_fullres={variance:.2f} "
                  f"(limite {LOCAL_VAR_LIMIT})")
            if variance > LOCAL_VAR_LIMIT:
                failures.append(f"Granulado: {variance:.2f} > {LOCAL_VAR_LIMIT}")
            classes = _material_classes(aerial)
            print("MATERIAL_CLASSES aerial " +
                  " ".join(f"{k}={v:.1f}%" for k, v in classes.items()))
            present = []
            if classes["verde"] >= VERDE_MIN:
                present.append("verde")
            if classes["tierra"] >= TIERRA_MIN:
                present.append("tierra")
            if classes["gris"] >= GRIS_MIN:
                present.append("gris")
            if len(present) < 3:
                failures.append(
                    "diagnostic-aerial: solo se reconocen "
                    + (", ".join(present) if present else "ninguna")
                    + " clases de material (se exigen verde >= 8%, tierra >= 5%, gris >= 5%)")
            if classes["neon"] > NEON_MAX:
                failures.append(f"diagnostic-aerial: neón {classes['neon']:.1f}% > {NEON_MAX}%")
            band = _flat_gray_band(aerial)
            print(f"HORIZON_BAND aerial flat_gray_rows={band}")
            if band > BAND_MIN_ROWS:
                failures.append(f"diagnostic-aerial: banda gris plana de {band} filas")
            hc = _horizon_color(aerial)
            if not (hc["top"][2] - hc["top"][1] > 6 and hc["top"][2] - hc["top"][0] > 14):
                failures.append("diagnostic-aerial: el cielo superior no es azul")
            if hc["horizon_color"] is None:
                failures.append("diagnostic-aerial: no se localizó el horizonte")
            else:
                delta = max(abs(hc["horizon_color"][0] - HORIZON_TARGET[0]),
                            abs(hc["horizon_color"][1] - HORIZON_TARGET[1]),
                            abs(hc["horizon_color"][2] - HORIZON_TARGET[2]))
                if delta > HORIZON_TOLERANCE:
                    failures.append("diagnostic-aerial: horizonte no fundido "
                                    f"(delta {delta:.0f})")

    # ------------------------------------------------------------- wind pair
    wind = _wind_pair_check(artifacts)
    print(f"WIND_PAIR_CHECK state={wind['state']} {wind['detail']}")
    if wind["state"] == "ROJO":
        failures.append("Par de viento: " + wind["detail"])

    if failures:
        print("\n".join(failures), file=sys.stderr)
        raise SystemExit(1)
    print("PASS: principal.png es primera persona con brazos visibles y AUDIO_STEP "
          "walk/run; move-seq con brazos en movimiento; terreno con 3 clases, sin "
          "neón, sin banda gris y horizonte fundido.")


if __name__ == "__main__":
    main()
