#!/usr/bin/env python3
"""Auditoría de escala en el juego exportado (ORDEN 0.7 punto 1).

Lee el log de la sonda de escena (scene-probe.log, generado por Godot headless
con el MISMO Main.tscn que se exporta al APK) y comprueba la tabla de alturas
objetivo:

  jugador     1,75 m  (cápsula)  con ojos a 1,65 m
  pasto       0,30 - 0,60 m  — y la PRUEBA EXIGIDA: FALLA si el pasto supera
                la MITAD de la altura de los ojos (1.65/2 = 0.825 m)
  flores      0,20 - 0,50 m
  rocas       0,40 - 2,00 m
  arbustos    0,80 - 1,50 m
  pinos       10 - 20 m
  frondosos   6 - 12 m

Las cifras provienen de SCALE_AUDIT que imprime el propio juego a partir de
las mallas nativas reales (GLB) y sus escalas por instancia — no de valores
declarados. La sonda también pasa los mismos datos a validate_assets para
auditar en el APK: cualquier desviación ROMPE el build.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]

# kind -> (min_m, max_m)
TARGETS = {
        "grass":           (0.30, 0.60),
        "flowerswhite":    (0.20, 0.50),
        "flowersyellow":   (0.20, 0.50),
        "flowersred":      (0.20, 0.50),
        "rocksa":          (0.40, 2.00),
        "rocksb":          (0.40, 2.00),
        "rocksc":          (0.40, 2.00),
        "shrubsa":         (0.80, 1.50),
        "shrubsb":         (0.80, 1.50),
        "pines":           (10.0, 20.0),
        "broadleaftrees":  (6.0, 12.0),
}

EYE_HEIGHT = 1.65
HALF_EYE = EYE_HEIGHT / 2.0
CAPSULE_TARGET = 1.75
EYE_TARGET = 1.65


def read_logs() -> str:
    texts = []
    for name in ("scene-probe.log", "capture.log", "startup.log"):
        path = ROOT / name
        if path.is_file():
            texts.append(path.read_text(errors="replace"))
    if not texts:
        raise SystemExit("FAIL: no hay scene-probe.log ni capture.log ni startup.log; "
                         "ejecuta validate_scene.py antes de validate_scale.py")
    return "\n".join(texts)


def main() -> None:
    log = read_logs()
    errors = []
    audits = {}
    for match in re.finditer(r"SCALE_AUDIT kind=(\w+) min=([\d.]+) max=([\d.]+)", log):
        audits[match.group(1)] = (float(match.group(2)), float(match.group(3)))

    print("Auditoría de escala (medida sobre las mallas nativas reales):")
    table_rows = []
    for kind, (lo, hi) in TARGETS.items():
        if kind not in audits:
            errors.append(f"SCALE_AUDIT sin datos para {kind} "
                          "(el juego no imprimió la auditoría de escala)")
            continue
        a_min, a_max = audits[kind]
        in_range = a_min >= lo - 0.01 and a_max <= hi + 0.01
        status = "OK" if in_range else "FUERA"
        table_rows.append((kind, a_min, a_max, lo, hi, status))
        print(f"  {kind:<16} medido {a_min:.2f}-{a_max:.2f} m   objetivo {lo:.2f}-{hi:.2f} m   {status}")
        if not in_range:
            errors.append(f"SCALE_AUDIT {kind}: medido {a_min:.2f}-{a_max:.2f} m, "
                          f"objetivo {lo:.2f}-{hi:.2f} m")

    # PRUEBA EXIGIDA: el pasto no puede superar la MITAD de la altura de los ojos.
    if "grass" in audits:
        grass_max = audits["grass"][1]
        print(f"  prueba anti-pasto-alto: max={grass_max:.3f} m vs mitad de los ojos "
              f"({HALF_EYE:.3f} m) -> {'OK' if grass_max <= HALF_EYE else 'FALLO'}")
        if grass_max > HALF_EYE:
            errors.append(f"EL PASTO SUPERA LA MITAD DE LA ALTURA DE LOS OJOS: "
                          f"max {grass_max:.3f} m > {HALF_EYE:.3f} m (orden 0.7 punto 1)")

    # Cápsula y ojos del jugador (medidos en la escena real).
    probe = re.search(r"SCENE_PROBE .+capsule_height=([\d.]+) .*eye_height=([\d.]+)", log)
    if probe:
        capsule = float(probe.group(1))
        eye = float(probe.group(2))
        print(f"  jugador          cápsula {capsule:.2f} m (objetivo {CAPSULE_TARGET:.2f}), "
              f"ojos {eye:.2f} m (objetivo {EYE_TARGET:.2f})")
        if abs(capsule - CAPSULE_TARGET) > 0.01:
            errors.append(f"cápsula del jugador {capsule:.2f} != {CAPSULE_TARGET} m")
        if abs(eye - EYE_TARGET) > 0.01:
            errors.append(f"altura de ojos {eye:.2f} != {EYE_TARGET} m")
    else:
        errors.append("SCENE_PROBE sin capsule_height/eye_height (jugador no auditado)")

    if len(audits) < len(TARGETS):
        missing = sorted(set(TARGETS) - set(audits))
        errors.append(f"auditoría incompleta: faltan {', '.join(missing)}")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: todas las alturas medidas respetan la tabla objetivo; el pasto no "
          "supera la mitad de la altura de los ojos (0.825 m).")


if __name__ == "__main__":
    main()
