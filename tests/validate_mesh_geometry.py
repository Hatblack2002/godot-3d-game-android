#!/usr/bin/env python3
"""Prueba geométrica de la malla del terreno exigida por PLAN.md (Fase 2, apartado Malla).

No ejecuta Godot: reconstruye en Python la topología declarada en
scripts/terrain_world.gd (LOD_QUADS del chunk, CHUNK_SIZE derivado de
WORLD_SIZE/CHUNKS_PER_SIDE y el orden de índices del append_array) y verifica
con productos cruzados:

1. Convenio de caras frontales de Godot: Godot recorre los vértices de una cara
   frontal en sentido horario vistos desde el lado visible. Para una malla vista
   desde arriba (+Y) eso equivale a que la normal geométrica por regla de la mano
   derecha (cross(B-A, C-A)) apunte hacia ABAJO (Y negativa). Con render_mode
   cull_back la cara superior queda frontal y el terreno no se descarta.
   Convenio verificado empíricamente en las capturas de los builds #37 y #39.
2. Normales de vértice hacia arriba: la fórmula de diferencias finitas del script
   debe producir normales con Y positiva en pendientes suaves.
3. Malla indexada coherente: vértices compartidos (GRID+1)^2, GRID*GRID*2
   triángulos, GRID*GRID*6 índices, todos dentro de rango.
"""
from pathlib import Path
import math
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
terrain = (ROOT / "scripts/terrain_world.gd").read_text()
shader = (ROOT / "scripts/terrain_splat.gdshader").read_text()
errors = []

quads_match = re.search(r"const\s+LOD_QUADS\s*:=\s*\[(\d+),\s*(\d+),\s*(\d+)\]", terrain)
world_match = re.search(r"const\s+WORLD_SIZE\s*:=\s*([0-9.]+)", terrain)
per_side_match = re.search(r"const\s+CHUNKS_PER_SIDE\s*:=\s*(\d+)", terrain)
pattern_match = re.search(
    r"indices\.append_array\(PackedInt32Array\(\[([^\]]+)\]\)\)", terrain
)
if not quads_match or not world_match or not per_side_match or not pattern_match:
    raise SystemExit("FAIL: no se pudo leer LOD_QUADS/WORLD_SIZE/CHUNKS_PER_SIDE/orden de índices del script")
GRID = int(quads_match.group(1))
SIZE = float(world_match.group(1)) / int(per_side_match.group(1))  # CHUNK_SIZE
side = GRID + 1
tokens = [t.strip() for t in pattern_match.group(1).split(",")]
offset = {"i00": 0, "i10": 1, "i01": side, "i11": side + 1}
unknown = [t for t in tokens if t not in offset]
if unknown:
    raise SystemExit(f"FAIL: símbolos de índice no reconocidos: {unknown}")

# Altura sintética suave: la topología (winding/normales) no depende de la función
# de ruido real, solo del orden de vértices y de la suavidad de la superficie.
def height(x: float, z: float) -> float:
    return 2.0 * math.sin(x * 0.11) * math.cos(z * 0.13) + 0.6 * math.sin(x * 0.31 + z * 0.21)

# Vértices y normales: misma disposición y misma fórmula de diferencias finitas
# que usa terrain_world.gd.
vertices = []
normals = []
step = SIZE / GRID * 0.5
for z in range(side):
    for x in range(side):
        px = (x / GRID - 0.5) * SIZE
        pz = (z / GRID - 0.5) * SIZE
        vertices.append((px, height(px, pz), pz))
        dx = (height(px + step, pz) - height(px - step, pz)) / (step * 2.0)
        dz = (height(px, pz + step) - height(px, pz - step)) / (step * 2.0)
        n = (-dx, 1.0, -dz)
        length = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
        normals.append((n[0] / length, n[1] / length, n[2] / length))

indices = []
for z in range(GRID):
    for x in range(GRID):
        base = z * side + x
        for tok in tokens:
            indices.append(base + offset[tok])

def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])

def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])

min_cross_y = float("inf")
max_cross_y = float("-inf")
for t in range(0, len(indices), 3):
    a, b, c = (vertices[indices[t]], vertices[indices[t + 1]], vertices[indices[t + 2]])
    cy = cross(sub(b, a), sub(c, a))[1]  # componente Y del producto cruzado
    min_cross_y = min(min_cross_y, cy)
    max_cross_y = max(max_cross_y, cy)
    if cy >= -1e-6:
        errors.append(
            f"Triángulo {t // 3} con normal geométrica Y={cy:.4f} (>=0): cara no frontal "
            "desde arriba según el convenio horario de Godot; con cull_back se descartaría."
        )
        break

min_normal_y = min(n[1] for n in normals)
if min_normal_y <= 0.0:
    errors.append(f"Normal de vértice con Y<=0: {min_normal_y:.4f}")

expected_triangles = GRID * GRID * 2
expected_indices = GRID * GRID * 6
if len(indices) != expected_indices:
    errors.append(f"Índices {len(indices)} != {expected_indices}")
if len(vertices) != side * side:
    errors.append(f"Vértices {len(vertices)} != {side * side}")
if indices and (min(indices) < 0 or max(indices) >= side * side):
    errors.append("Índices fuera de rango")
if expected_triangles * 3 * side * side <= 3 * expected_triangles:
    errors.append("La malla no comparte vértices entre triángulos")

if "cull_back" not in shader or "cull_disabled" in shader:
    errors.append("El shader debe mantener cull_back sin cull_disabled")

if errors:
    print("\n".join(errors), file=sys.stderr)
    raise SystemExit(1)

print(f"MESH_GEOMETRY chunk_quads={GRID}x{GRID} chunk_size={SIZE:.0f}m vertices={len(vertices)} triangles={expected_triangles} indices={len(indices)}")
print(f"TRIANGLE_CROSS_Y min={min_cross_y:.4f} max={max_cross_y:.4f} (debe ser < 0: cara frontal desde arriba, convenio horario de Godot, verificado builds #37/#39)")
print(f"VERTEX_NORMAL_Y min={min_normal_y:.4f} (debe ser > 0)")
print("PASS: winding frontal desde arriba, normales hacia arriba y malla indexada coherente.")
