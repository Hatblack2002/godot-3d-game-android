#!/usr/bin/env python3
"""Prueba headless de colisiones reales y limites del mundo (orden 0.4).

Ejecuta Godot --headless con tests/collision_probe.gd y exige:
- COLLISION_TEST x5 (tree_a, tree_b, rock_a, rock_b, rock_c): el jugador corre
  contra un prop de cada tipo y NO lo atraviesa (arbol = cilindro de tronco;
  roca = hull convexo, no una caja).
- WATER_TEST: en agua profunda el estado de nado se activa y la velocidad es
  menor que al correr (punto 2).
- BORDER_TEST: el muro invisible de 560 m bloquea al jugador y nunca cae por
  debajo de -17 m (suelo mundial anti-caida).

Variables de entorno: GODOT_BIN.
"""
from pathlib import Path
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GODOT_BIN = os.environ.get("GODOT_BIN", "./Godot_v4.8-stable_linux.x86_64")
REQUIRED_PROTOS = {"tree_a", "tree_b", "rock_a", "rock_b", "rock_c"}


def main() -> None:
    probe = ROOT / "tests/collision_probe.gd"
    if not probe.is_file():
        raise SystemExit("FAIL: falta tests/collision_probe.gd")
    command = [
        GODOT_BIN, "--headless", "--path", str(ROOT),
        "--script", "res://tests/collision_probe.gd",
    ]
    result = subprocess.run(command, capture_output=True, text=True, timeout=420,
                            cwd=str(ROOT))
    output = (result.stdout or "") + (result.stderr or "")
    # Salida COMPLETA: el workflow hace grep de los 5 COLLISION_TEST en este log.
    print(output)
    errors = []
    tests = re.findall(r"COLLISION_TEST proto=(\S+) kind=(\S+) min_dist=([0-9.]+) "
                       r"penetrations=(\d+) required_max=[0-9.]+ crossed=(\w+) blocked=(\w+)", output)
    protos = {t[0] for t in tests}
    missing = REQUIRED_PROTOS - protos
    if missing:
        errors.append(f"Faltan pruebas de colision para: {sorted(missing)}")
    for proto, kind, min_dist, penetrations, crossed, blocked in tests:
        if int(penetrations) > 0:
            errors.append(
                f"COLLISION_TEST {proto}: el jugador PENETRA el volumen del objeto "
                f"({penetrations} frames con penetracion, min_dist={min_dist} m)")
        if blocked != "true":
            errors.append(f"COLLISION_TEST {proto}: blocked={blocked}")
    if "WATER_TEST swim=true" not in output:
        errors.append("WATER_TEST: el estado de nado no se activo en agua profunda")
    speed = re.search(r"WATER_TEST swim=\w+ speed=([0-9.]+) speed_ok=(\w+)", output)
    if not speed or speed.group(2) != "true":
        errors.append("WATER_TEST: la velocidad de nado no cumple (< 3.5 m/s y > 0.4)")
    border = re.search(r"BORDER_TEST max_x=([0-9.]+) \(muro=560 cara=540\) min_y=(-?[0-9.]+) "
                       r"\(suelo=-18\) contained=(\w+)", output)
    if not border or border.group(3) != "true":
        errors.append("BORDER_TEST: el jugador salio del mapa o cayo al vacio "
                      "(muro invisible / plano mundial)")
    summary = re.search(r"COLLISION_PROBE ok=(\w+)", output)
    if not summary or summary.group(1) != "true":
        errors.append("COLLISION_PROBE ok=false")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print(f"PASS: 5 tipos de prop con colision real ({', '.join(sorted(protos))}); "
          "nado activo y mas lento que correr; muro invisible y suelo mundial "
          "contienen al jugador.")


if __name__ == "__main__":
    main()
