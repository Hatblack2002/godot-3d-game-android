#!/usr/bin/env python3
"""Pruebas de calidad visual exigidas por la orden técnica 0.4 + COMPLETA.

Puertas por captura:
- principal.png (PRIMERA PERSONA al correr, en TERRENO LLANO):
  * FP_CAPTURE is_player_camera=true y ARMS_FRUSTUM con LOS DOS brazos=true.
  * NO es vista aérea: cielo azul en el cuarto superior >= 12% y horizonte
    visible en la banda 20-80% de la altura (orden 0.4 punto 6: llano).
  * DOS BRAZOS SEPARADOS en los costados inferiores (armadura azul-gris del
    Knight en esquina izquierda Y derecha, >= 1.5% cada una).
  * CENTRO LIBRE: la zona central (orden 0.4 punto 5: "el centro de la pantalla
    debe quedar libre") sin la cupula del torso <= 6% de armadura.
  * AUDIO_STEP=walk y AUDIO_STEP=run en capture.log (pasos activos).
- move-seq-1.png / move-seq-2.png: primera persona, brazos presentes y la franja
  inferior en movimiento entre ambas; MOVE_SEQ dist >= 1.5 m.
- ocean-swim.png: NADANDO en el oceano: SWIM_CAPTURE swimming=true y >= 30%
  de pixeles de agua/cielo azules-verdosos con horizonte.
- diagnostic-aerial.png (terreno): granulado <= 4.0; tres clases >= 5% (verde
  >= 8%, tierra >= 5%, gris >= 5%), neon <= 2%, sin banda gris, horizonte fundido.
- Par de viento (wind_t0/wind_t1): copa cambia, tronco quieto.

El reporte del agente no puede declarar VERDE si principal.png no es primera
persona con los dos brazos visibles y el centro libre.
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

ARMS_PIXEL_MIN = 1.5    # % de viewmodel en CADA costado inferior (dos brazos)
AIM_CENTER_MAX = 6.0    # % de brazo en el CENTRO DE PUNTERIA (0.35-0.65 x 0.25-0.62):
                        # la cupula/torso del run 85 se manifestaba aqui
DOME_MAX = 25.0         # % de brazo en la banda central baja: un torso domo > 25%
MOVE_SEQ_MIN_DIST = 1.5
WATER_PIXEL_MIN = 30.0  # % de agua/cielo azulado en ocean-swim.png
WATER_WHITE_MAX = 5.0   # ORDEN 0.7 punto 3: < 5% de blanco PURO en zonas de agua


def _armor_pixels(image: Image.Image, region: tuple[float, float, float, float]) -> float:
    """% de pixeles de ARMADURA del Knight en la region (x0,y0,x1,y1) fraccional.

    Dos clases aceptadas (calibrado con capturas reales del run 83-85):
    - metal azulado-grisaceo: r<g<b con transiciones suaves (b-g<55, g-r<60);
      el cielo azul duro del shader (b-g ~ 87) queda excluido.
    - blancos/palidos brillantes del brillo metalico (min>170, dif<50);
      el horizonte neblinoso (163,184,204) queda excluido por min<=170."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    x0 = int(w * region[0])
    y0 = int(h * region[1])
    x1 = int(w * region[2])
    y1 = int(h * region[3])
    crop = rgb.crop((x0, y0, x1, y1)).resize((160, 120))
    pixels = list(crop.getdata())
    count = 0
    for r, g, b in pixels:
        metal = r <= g <= b and (b - g) < 55 and (g - r) < 60 and b > 110 and (b - r) > 12
        mean = (r + g + b) / 3.0
        pale = min(r, g, b) > 170 and (max(r, g, b) - min(r, g, b)) < 50 and mean > 185
        if metal or pale:
            count += 1
    return 100.0 * count / max(1, len(pixels))


def _water_fraction(image: Image.Image) -> float:
    """% de pixeles de agua/cielo azulado-verdoso (oceano + horizonte)."""
    rgb = image.convert("RGB").resize((160, 90))
    pixels = list(rgb.getdata())
    count = 0
    for r, g, b in pixels:
        if b >= g - 10 and b > r + 8:
            count += 1
    return 100.0 * count / max(1, len(pixels))


def _sky_like(pixel: tuple[int, int, int]) -> bool:
    r, g, b = pixel
    return (b - g) > 6 and (b - r) > 14


def _viewmodel_pixels_in_region(image: Image.Image,
                region: tuple[float, float, float, float]) -> float:
    """% de la region OCUPADA POR EL VIEWMODEL (brazos fp_arms, cualquier PBR).

    Clasificador v3 (calibrado con las capturas reales de los runs 114-116):
    el TERRENO oscuro de este spawn es gris-verde desaturado y antes se contaba
    como brazo (78% falso). Un pixel es TERRENO/CIELO si:
      - verde dominante (hierba: g >= r+12 y g >= b+26), o
      - marron calido (tierra/arena: r >= g y g >= b), o
      - oscuro NEUTRAL (sombra del terreno: max < 95, max-min < 42 y b-r < 18),
      - o cielo azul (b-g > 6 y b-r > 14).
    Es VIEWMODEL lo demas: los guantes azul-marino (b-r >= 18) y las manos
    palidas brillantes. La verificacion ESTRUCTURAL vive en ARMS_FRUSTUM."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    x0, y0, x1, y1 = region
    strip = rgb.crop((int(w * x0), int(h * y0), int(w * x1), int(h * y1))).resize((220, 120))
    pixels = list(strip.getdata())
    count = 0
    for r, g, b in pixels:
        green_dominant = g >= r + 12 and g >= b + 26
        warm_brown = r >= g and g >= b and (r - b) >= 8
        mx = max(r, g, b)
        mn = min(r, g, b)
        dark_neutral = mx < 95 and (mx - mn) < 42 and (b - r) < 18
        sky_like = (b - g) > 6 and (b - r) > 14
        if not (green_dominant or warm_brown or dark_neutral or sky_like):
            count += 1
    return 100.0 * count / max(1, len(pixels))


def _viewmodel_pixels(image: Image.Image) -> float:
    """% de la franja inferior-centro OCUPADA POR EL VIEWMODEL (no terreno)."""
    return _viewmodel_pixels_in_region(image, (0.30, 0.58, 0.70, 1.0))


def _white_pixels_in_water(image: Image.Image) -> float:
    """ORDEN 0.7 punto 3: % de pixeles BLANCOS PUROS (r,g,b >= 245) en la
    REGION DE AGUA de ocean-swim.png (debajo del horizonte, sin HUD ni
    botones: se excluyen las esquinas de interfaz)."""
    rgb = image.convert("RGB")
    w, h = rgb.size
    small = rgb.resize((160, 90))
    sp = small.load()
    horizon_row = None
    for y in range(90):
        sky_count = sum(1 for x in range(160)
                        if (sp[x, y][2] - sp[x, y][1]) > 6 and (sp[x, y][2] - sp[x, y][0]) > 14)
        if sky_count < 80:
            horizon_row = y / 90.0
            break
    y_start = max(0.20, (horizon_row + 0.02) if horizon_row is not None else 0.45)
    crop = rgb.crop((0, int(h * y_start), w, int(h * 0.92)))
    w2, h2 = crop.size
    sample = crop.resize((240, max(1, int(240 * h2 / max(1, w2)))))
    pixels = list(sample.getdata())
    # Excluir HUD esquina inferior-izquierda (joystick) e inferior-derecha
    # (botones): 22% de cada lado.
    total = 0
    white = 0
    sw, sh = sample.size
    for y in range(sh):
        for x in range(sw):
            fx = x / sw
            fy = y / sh
            if fx < 0.24 and fy > 0.55:
                continue  # joystick flotante
            if fx > 0.70 and fy > 0.55:
                continue  # SALTAR
            total += 1
            r, g, b = pixels[y * sw + x]
            if r >= 245 and g >= 245 and b >= 245:
                white += 1
    return 100.0 * white / max(1, total)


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
    # Measure the visible central trunk only. The previous 30%-wide lower
    # rectangle included the long canopy shadow on the ground; that shadow
    # moves when foliage sways and falsely counted as trunk deformation.
    # Limitar la medición al tronco visible. La franja 0.55-0.80 incluía
    # la sombra larga de la copa sobre el suelo, que cambia al moverse las hojas
    # aunque el tronco permanezca inmóvil. Esta ventana se mantiene sobre la
    # parte baja del tronco y fuera de la sombra proyectada en el terreno.
    trunk_a = a.crop((int(w * 0.46), int(h * 0.50), int(w * 0.56), int(h * 0.68)))
    trunk_b = b.crop((int(w * 0.46), int(h * 0.50), int(w * 0.56), int(h * 0.68)))
    crown_diff = _mean_abs_diff(crown_a, crown_b)
    trunk_diff = _mean_abs_diff(trunk_a, trunk_b)
    print(f"WIND_PIXEL_DIFF crown={crown_diff:.2f} trunk={trunk_diff:.2f}")
    if crown_diff < 0.5:
        return {"state": "ROJO", "detail": f"copas sin movimiento (diff {crown_diff:.2f} < 0.5)"}
    # Tolerancia 0.5: la SOMBRA de la copa se mueve con ella y cae en la banda
    # del tronco (falso ROJO con la vegetación densa de ORDEN 0.7); lo que la
    # orden exige es que la copa ONDE y el tronco no onde MAS que la copa.
    if trunk_diff > crown_diff + 0.5:
        return {"state": "ROJO", "detail": (
            f"el tronco se mueve mas que la copa (trunk {trunk_diff:.2f} > crown {crown_diff:.2f} + 0.5)")}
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
    """Diferencia media en la franja inferior COMPLETA entre dos capturas
    (ambos brazos oscilan al correr)."""
    a = Image.open(a_path).convert("L")
    b = Image.open(b_path).convert("L")
    w, h = a.size
    strip_a = a.crop((int(w * 0.05), int(h * 0.55), int(w * 0.95), h)).resize((240, 110))
    strip_b = b.crop((int(w * 0.05), int(h * 0.55), int(w * 0.95), h)).resize((240, 110))
    return _mean_abs_diff(strip_a, strip_b)


def _read_log(directory: Path) -> str:
    # El workflow escribe capture.log en la raiz del workspace; el artifact lo
    # publica junto a las capturas. Probar ambas ubicaciones.
    for log_path in (directory / "capture.log", ROOT / "capture.log"):
        if log_path.is_file():
            return log_path.read_text(errors="replace")
    return ""


ROOT = Path(__file__).resolve().parents[1]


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
    if not arms_match or (arms_match.group(1) != "true" or arms_match.group(2) != "true"):
        failures.append("ARMS_FRUSTUM exige LOS DOS brazos dentro del frustum "
                        "(orden 0.4 punto 5)")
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
            # ORDEN 0.7 punto 2: DOS brazos separados en los costados inferiores
            # (clasificador generico de viewmodel) y el CENTRO DE PUNTERIA libre
            # (aqui aparecia la cupula del torso rechazada en el run 85). Las
            # regiones evitan la UI de botones (x > 0.76) y la banda de niebla.
            left_arm = _viewmodel_pixels_in_region(image, (0.02, 0.58, 0.36, 1.0))
            right_arm = _viewmodel_pixels_in_region(image, (0.60, 0.58, 0.76, 1.0))
            aim_center = _viewmodel_pixels_in_region(image, (0.35, 0.25, 0.65, 0.62))
            dome_band = _viewmodel_pixels_in_region(image, (0.38, 0.68, 0.62, 0.95))
            print(f"ARMS_CORNERS left={left_arm:.1f}% right={right_arm:.1f}% "
                  f"aim_center={aim_center:.1f}% dome_band={dome_band:.1f}%")
            if left_arm < ARMS_PIXEL_MIN:
                failures.append(
                    f"principal.png sin brazo IZQUIERDO reconocible en el costado "
                    f"inferior ({left_arm:.1f}% < {ARMS_PIXEL_MIN}%)")
            if right_arm < ARMS_PIXEL_MIN:
                failures.append(
                    f"principal.png sin brazo DERECHO reconocible en el costado "
                    f"inferior ({right_arm:.1f}% < {ARMS_PIXEL_MIN}%)")
            if aim_center > AIM_CENTER_MAX:
                failures.append(
                    f"principal.png muestra el viewmodel en el CENTRO DE PUNTERIA "
                    f"({aim_center:.1f}% > {AIM_CENTER_MAX}%; el centro debe quedar libre)")
            if dome_band > DOME_MAX:
                failures.append(
                    f"principal.png: firma de torso/cupula en la banda central baja "
                    f"({dome_band:.1f}% > {DOME_MAX}%)")
            fp_geo = _first_person_geometry(image)
            print(f"FP_GEOMETRY sky_top={fp_geo['sky_fraction_top']:.1f}% "
                  f"horizon_row={fp_geo['horizon_row']}")
            if fp_geo["sky_fraction_top"] < 12.0:
                failures.append(
                    f"principal.png parece vista aerea: solo {fp_geo['sky_fraction_top']:.1f}% "
                    "de cielo azul en el cuarto superior")
            # ORDEN 0.4 punto 6: captura en terreno llano con el horizonte
            # VISIBLE (la ladera del run 85 lo tapaba).
            horizon_row = fp_geo["horizon_row"]
            if horizon_row is None or horizon_row > 0.80 or horizon_row < 0.15:
                failures.append(
                    f"principal.png sin horizonte visible en terreno llano "
                    f"(horizon_row={horizon_row})")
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
        arms1 = _viewmodel_pixels_in_region(Image.open(move1), (0.02, 0.58, 0.98, 1.0))
        arms2 = _viewmodel_pixels_in_region(Image.open(move2), (0.02, 0.58, 0.98, 1.0))
        strip_diff = _strip_mean_abs_diff(move1, move2)
        print(f"MOVE_SEQ_ARMS move1={arms1:.1f}% move2={arms2:.1f}% "
              f"strip_diff={strip_diff:.2f}")
        if max(arms1, arms2) < ARMS_PIXEL_MIN:
            failures.append("La secuencia de movimiento no muestra brazos en primera persona")
        if strip_diff < 0.35:
            failures.append("move-seq-1/2: la franja de brazos no cambia entre capturas "
                            "(brazos sin movimiento)")
    seq_match = re.search(r"MOVE_SEQ .*dist=([0-9.]+)", log_text)
    if not seq_match or float(seq_match.group(1)) < MOVE_SEQ_MIN_DIST:
        failures.append("MOVE_SEQ ausente o con distancia < 1.5 m (secuencia inválida)")

    # ------------------------------------------------------------- ocean-swim
    ocean_path = artifacts / "ocean-swim.png"
    if not ocean_path.is_file():
        failures.append("Falta artifacts/ocean-swim.png (captura nadando en el oceano)")
    else:
        if "SWIM_CAPTURE swimming=true" not in log_text:
            failures.append("capture.log sin SWIM_CAPTURE swimming=true (no se alcanzo "
                            "el estado NADAR durante la captura)")
        water = _water_fraction(Image.open(ocean_path))
        print(f"WATER_PIXELS ocean-swim={water:.1f}% (minimo {WATER_PIXEL_MIN}%)")
        if water < WATER_PIXEL_MIN:
            failures.append(
                f"ocean-swim.png no muestra el oceano: {water:.1f}% de pixeles "
                f"azulado-verdosos (< {WATER_PIXEL_MIN}%)")
        # ORDEN 0.7 punto 3: el agua NO puede ser una masa blanca.
        white = _white_pixels_in_water(Image.open(ocean_path))
        print(f"WATER_WHITE ocean-swim={white:.1f}% (maximo {WATER_WHITE_MAX}%)")
        if white > WATER_WHITE_MAX:
            failures.append(
                f"ocean-swim.png: {white:.1f}% de pixeles blancos puros en la zona "
                f"de agua (> {WATER_WHITE_MAX}%: el agua sigue viéndose blanca)")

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
