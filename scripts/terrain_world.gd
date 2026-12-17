extends Node3D
# ORDEN TECNICA 0.4 — mundo, ocean y colisiones.
#
# Punto 3: mapa REHECHO con mascara: llanuras planas y amplias (centro), colinas
# suaves, montañas SOLO en la zona oeste, costa y playa. Tamano elegido y
# informado al propietario: 1000 x 1000 m (1 km de lado), viable a 30 FPS en un
# telefono de gama media con streaming por chunks (ver PLAN.md).
#
# Punto 2: el mapa es una isla rodeada de oceano por los cuatro lados. Muros
# invisibles de colision a 560 m del centro (60 m dentro del agua) + suelo
# mundial a -18 m: nadie puede caer al vacio ni salir del mapa. El oceano tiene
# superficie con shader propio (scripts/water.gdshader: oleaje, reflejo fresnel
# y espuma de orilla por profundidad) y el jugador nada (player.gd).
#
# Toda la altura del mundo sale de UNA rejilla precalculada (401x401, celda
# 2.5 m) con interpolacion bilineal: la colision HeightMapShape3D y las mallas
# de los chunks leen la MISMA rejilla, asi que el suelo visual y el fisico
# coinciden. La vegetacion, el pasto y las pruebas usan height_at().

const WORLD_SIZE := 1000.0
const HALF := WORLD_SIZE * 0.5
const SEA_LEVEL := 0.0
const COLLISION_CELLS := 400  # 401x401 alturas -> celda de 2.5 m
const CHUNKS_PER_SIDE := 10
const CHUNK_SIZE := WORLD_SIZE / float(CHUNKS_PER_SIDE)  # 100 m por chunk
const LOD_QUADS := [48, 24, 12]
const LOD_DISTANCE_NEAR := 170.0
const LOD_DISTANCE_MID := 430.0
const FAR_CHUNK_HIDE := 460.0   # más lejos: UNA malla tosca global (1 draw call)
const FAR_MESH_QUADS := 36      # 36x36 = 2592 tris para todo el mapa lejano
const FAR_MESH_DROPOFF := 0.8   # 0.8 m abajo: los chunks cercanos la ocultan
const OCEAN_SIZE := 4200.0
const BORDER_AT := 560.0     # muro invisible a 560 m del centro
const FLOOR_Y := -18.0       # plano mundial bajo el oceano (anti-caida)

const MATERIAL_SHADER := preload("res://scripts/terrain_splat.gdshader")
const WaterShader := preload("res://scripts/water.gdshader")
const VegetationFieldScript := preload("res://scripts/vegetation_field.gd")
const GrassFieldScript := preload("res://scripts/grass_field.gd")
const CollisionManagerScript := preload("res://scripts/collision_manager.gd")
const AmbientAudioScript := preload("res://scripts/ambient_audio.gd")
const AnimalManagerScript := preload("res://scripts/animal_manager.gd")
const BirdManagerScript := preload("res://scripts/bird_manager.gd")
const CabinScript := preload("res://scripts/cabin.gd")

var noise_plains := FastNoiseLite.new()
var noise_detail := FastNoiseLite.new()
var noise_hills := FastNoiseLite.new()
var noise_zone := FastNoiseLite.new()
var noise_mountains := FastNoiseLite.new()

var height_grid := PackedFloat32Array()
var grid_side := COLLISION_CELLS + 1
var cell := WORLD_SIZE / float(COLLISION_CELLS)
var _min_height := INF
var _max_height := -INF
var _chunk_nodes: Dictionary = {}   # Vector2i -> MeshInstance3D
var _chunk_lods: Dictionary = {}    # Vector2i -> Array[ArrayMesh]
var _far_mesh: MeshInstance3D
var _lod_timer := 0.0
var _lod_log := ""
var spawn_position := Vector3.ZERO  # lo lee vegetation_field (zona libre)


func _ready() -> void:
        add_to_group("world")
        _setup_noise()
        _build_height_grid()
        _create_sky()
        _create_terrain()
        _create_ocean()
        _create_border()
        # El jugador se coloca ANTES de la vegetación para que el scatter conozca
        # el spawn y mantenga una zona libre (sin árboles/rocas en la ruta de
        # captura ni del movimiento).
        _place_player()
        _create_vegetation()
        _create_collision_manager()
        _create_grass()
        _create_cabins()
        _create_bloque_b_managers()


func _setup_noise() -> void:
        noise_plains.noise_type = FastNoiseLite.TYPE_SIMPLEX
        noise_plains.fractal_type = FastNoiseLite.FRACTAL_FBM
        noise_plains.fractal_octaves = 4
        noise_plains.frequency = 0.006
        noise_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX
        noise_detail.fractal_type = FastNoiseLite.FRACTAL_FBM
        noise_detail.fractal_octaves = 3
        noise_detail.frequency = 0.02
        noise_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX
        noise_hills.fractal_type = FastNoiseLite.FRACTAL_FBM
        noise_hills.fractal_octaves = 4
        noise_hills.frequency = 0.011
        noise_zone.noise_type = FastNoiseLite.TYPE_SIMPLEX
        noise_zone.fractal_type = FastNoiseLite.FRACTAL_FBM
        noise_zone.fractal_octaves = 3
        noise_zone.frequency = 0.0022
        noise_mountains.noise_type = FastNoiseLite.TYPE_SIMPLEX
        noise_mountains.fractal_type = FastNoiseLite.FRACTAL_RIDGED
        noise_mountains.fractal_octaves = 5
        noise_mountains.frequency = 0.006


func _raw_height(x: float, z: float) -> float:
        # Altura analitica del mundo (solo se usa para construir la rejilla).
        var r := sqrt(x * x + z * z) / HALF
        # Isla: costa entre 0.62 y 0.84 del radio (310..420 m); oceano fuera.
        var land_mask := 1.0 - smoothstep(0.62, 0.84, r)
        var ocean_mask := 1.0 - land_mask
        # Llanuras amplias (orden 0.4 punto 3): base suave de 0 a ~4 m.
        var plains := noise_plains.get_noise_2d(x, z) * 3.2 + noise_detail.get_noise_2d(x, z) * 0.8
        # Colinas suaves repartidas por zonas (amplitud <= 9 m).
        var hills_zone := smoothstep(-0.05, 0.35, noise_zone.get_noise_2d(x * 1.7 + 300.0, z * 1.7 - 190.0))
        var hills := noise_hills.get_noise_2d(x, z) * 9.0 * hills_zone
        # Montañas SOLO en algunas zonas: mitad oeste y lejos del spawn.
        var west := smoothstep(120.0, -180.0, x)
        var away := smoothstep(150.0, 260.0, sqrt(x * x + z * z))
        var mountain_zone := smoothstep(0.26, 0.55, noise_zone.get_noise_2d(x, z)) * west * away
        var mountains := maxf(noise_mountains.get_noise_2d(x, z) * 30.0 + 12.0, 0.0) * mountain_zone
        var land_h := plains + hills + mountains
        # Domo de isla: el interior sube suavemente (~3.5 m en el centro) para que
        # las llanuras tengan tierra media (pendiente del domo < 1 grado: siguen
        # siendo llanuras planas y amplias) y la vegetacion tenga bandas donde
        # vivir. Defecto del run 91: el interior casi plano a 0-2 m dejaba a los
        # campos sin candidatos.
        land_h += 3.5 * (1.0 - smoothstep(0.30, 0.62, r))
        if land_h < 0.0:
                land_h *= 0.25
        # Playa: banda aplanada SOLO junto a la costa (r > ~200 m). El interior de
        # las llanuras conserva su altura natural (0 a 4 m) para que haya tierra
        # media y montes donde vivir para la vegetación (defecto detectado en el
        # run 90: el aplanado arrastraba TODAS las llanuras a ~1.5 m).
        var beach_t := smoothstep(3.4, 0.9, land_h) * smoothstep(0.40, 0.58, r)
        land_h = lerp(land_h, 1.5, beach_t * 0.75)
        land_h *= land_mask
        # Fondo oceánico con pendiente suave hacia -15 m.
        var ocean_h: float = lerp(-1.2, -15.0, smoothstep(0.68, 1.05, r)) + noise_detail.get_noise_2d(x + 500.0, z - 500.0) * 1.2
        return lerp(land_h, ocean_h, ocean_mask)


func _build_height_grid() -> void:
        height_grid.resize(grid_side * grid_side)
        for z in range(grid_side):
                var pz := -HALF + float(z) * cell
                for x in range(grid_side):
                        var px := -HALF + float(x) * cell
                        var h := _raw_height(px, pz)
                        height_grid[z * grid_side + x] = h
                        if h < _min_height:
                                _min_height = h
                        if h > _max_height:
                                _max_height = h
        print("TERRAIN_HEIGHTS grid=%dx%d cell=%.2f heights=[%.1f, %.1f] sea_level=%.1f" % [
                        grid_side, grid_side, cell, _min_height, _max_height, SEA_LEVEL])


func height_at(x: float, z: float) -> float:
        # Interpolacion bilineal de la rejilla: la MISMA altura para malla visual,
        # colision, vegetacion, pasto, nado y pruebas.
        var fx := clampf((x + HALF) / cell, 0.0, float(grid_side - 1))
        var fz := clampf((z + HALF) / cell, 0.0, float(grid_side - 1))
        var x0 := int(fx)
        var z0 := int(fz)
        var x1 := mini(x0 + 1, grid_side - 1)
        var z1 := mini(z0 + 1, grid_side - 1)
        var tx := fx - float(x0)
        var tz := fz - float(z0)
        var h00 := height_grid[z0 * grid_side + x0]
        var h10 := height_grid[z0 * grid_side + x1]
        var h01 := height_grid[z1 * grid_side + x0]
        var h11 := height_grid[z1 * grid_side + x1]
        return lerp(lerp(h00, h10, tx), lerp(h01, h11, tx), tz)


func slope_at(x: float, z: float) -> float:
        var d := 1.5
        var dx := (height_at(x + d, z) - height_at(x - d, z)) / (2.0 * d)
        var dz := (height_at(x, z + d) - height_at(x, z - d)) / (2.0 * d)
        return sqrt(1.0 + dx * dx + dz * dz)


func slope_angle_deg(x: float, z: float) -> float:
        # Pendiente en grados (0 = plano, 90 = pared).
        var d := 1.5
        var dx := (height_at(x + d, z) - height_at(x - d, z)) / (2.0 * d)
        var dz := (height_at(x, z + d) - height_at(x, z - d)) / (2.0 * d)
        return rad_to_deg(atan(sqrt(dx * dx + dz * dz)))


func find_flat_spot(max_radius := 220.0) -> Vector3:
        # Llano para la captura principal (orden 0.4 punto 6): terreno con
        # pendiente < 3 grados, sobre el nivel del mar, cerca del centro.
        var best := Vector3(0.0, height_at(0.0, 0.0), 0.0)
        var best_slope := 90.0
        for attempt in range(240):
                var angle := float(attempt) * 2.39996  # espiral dorada
                var radius := 8.0 + max_radius * sqrt(float(attempt) / 240.0)
                var x := cos(angle) * radius
                var z := sin(angle) * radius
                var h := height_at(x, z)
                if h < 2.2:
                        continue
                var s := slope_angle_deg(x, z)
                if s < best_slope:
                        best_slope = s
                        best = Vector3(x, h, z)
                        if s < 1.5:
                                break
        print("FLAT_SPOT position=%.1f,%.1f,%.1f slope=%.2f" % [best.x, best.y, best.z, best_slope])
        return best


func grass_weight(x: float, z: float, h: float, slope: float) -> float:
        # Replica DETERMINISTA de los pesos del splat (sin texturas): sirve para
        # elegir el spawn en un prado real de hierba y para auditoría (orden 0.7
        # punto 7). macro_noise se aproxima a 0.5 (neutro).
        var alt := clampf((h - _min_height) / maxf(_max_height - _min_height, 0.001), 0.0, 1.0)
        var sl := clampf(1.0 - cos(deg_to_rad(slope)), 0.0, 1.0)
        var sand_w := (1.0 - smoothstep(SEA_LEVEL + 0.85, SEA_LEVEL + 2.35, h)) * (1.0 - smoothstep(0.26, 0.46, sl))
        var meadow := smoothstep(0.30, 0.46, alt) * (1.0 - smoothstep(0.58, 0.78, alt)) \
                        * (1.0 - smoothstep(0.10, 0.18, sl))
        var organic_patch := 0.5 * 0.56 + 0.5 * 0.24 \
                        + (0.5 + 0.25 * sin(x * 0.13 + 2.6) + 0.25 * cos(z * 0.11 - 2.3)) * 0.20
        var soil_core := smoothstep(0.55, 0.73, organic_patch)
        var rock_w := smoothstep(0.28, 0.54, sl + (alt - 0.56) * 0.50) * (1.0 - sand_w * 0.85)
        var soil_w := soil_core * (1.0 - smoothstep(0.20, 0.32, sl)) * 0.86
        soil_w *= (1.0 - rock_w) * (1.0 - sand_w)
        var grass_w := maxf(1.0 - sand_w - soil_w - rock_w, 0.0)
        grass_w = maxf(grass_w, meadow * (1.0 - soil_core) * (1.0 - sand_w) * (1.0 - rock_w) * 0.94)
        return clampf(grass_w, 0.0, 1.0)


func _water_distance(x: float, z: float) -> float:
        # Distancia mínima a agua (altura < -0.3) barriendo 12 direcciones.
        var best := INF
        for i in range(12):
                var angle := TAU * float(i) / 12.0
                var dir := Vector2(cos(angle), sin(angle))
                for step in range(90):
                        var sample := Vector2(x, z) + dir * (float(step) + 1.0) * 2.0
                        if absf(sample.x) > HALF or absf(sample.y) > HALF:
                                continue
                        if height_at(sample.x, sample.y) < -0.3:
                                best = minf(best, (float(step) + 1.0) * 2.0)
                                break
        return best


func find_spawn() -> Vector3:
        # ORDEN 0.7 punto 7: el spawn DEJA de ser un descampado marrón. Se elige
        # un PRADO: llano (< 3 grados), con peso de hierba replicado del splat,
        # cerca de agua y en la banda de altura donde viven los pinos para que
        # haya árboles alrededor. Umbrales relajados tras el run 114 (el modo
        # estricto caía siempre al fallback flat).
        var best := Vector3.ZERO
        var best_score := -INF
        var best_report := ""
        for attempt in range(900):
                var angle := float(attempt) * 2.39996
                var radius := 40.0 + 380.0 * sqrt(float(attempt) / 900.0)
                var x := cos(angle) * radius
                var z := sin(angle) * radius
                var h := height_at(x, z)
                if h < 2.2 or h > 16.0:
                        continue
                var slope := slope_angle_deg(x, z)
                if slope > 3.0:
                        continue
                var gw := grass_weight(x, z, h, slope)
                if gw < 0.20:
                        continue
                var water_d := _water_distance(x, z)
                if water_d > 300.0:
                        continue
                # Puntuación: más hierba, más cerca del agua (no pegado), llano.
                var score := gw * 3.0 \
                                + (1.0 - absf(water_d - 110.0) / 300.0) * 2.0 \
                                + (3.0 - slope) * 0.4
                if score > best_score:
                        best_score = score
                        best = Vector3(x, h, z)
                        best_report = "grass=%.2f water=%.0fm slope=%.2f" % [gw, water_d, slope]
        if best_score == -INF:
                var fallback := find_flat_spot(300.0)
                print("SPAWN_AUDIT mode=fallback_flat grass=%s" % "n/a")
                return fallback
        print("SPAWN_AUDIT mode=prado %s position=%.1f,%.1f,%.1f" % [
                        best_report, best.x, best.y, best.z])
        return best


func shore_point() -> Dictionary:
        # Punto de playa en +X: sobre arena seca mirando diagonalmente hacia el mar.
        for i in range(460):
                var x := 200.0 + float(i) * 1.0
                var z := 40.0
                var h := height_at(x, z)
                if h < -0.5:
                        var sx := x - 8.0
                        return {
                                "position": Vector3(sx, maxf(height_at(sx, z), 0.35), z),
                                "water": Vector3(x + 26.0, 0.0, z + 26.0),
                        }
        return {"position": Vector3(430.0, 1.2, 0.0), "water": Vector3(465.0, 0.0, 25.0)}


func deep_water_point() -> Vector3:
        # Agua profunda cerca de la costa para la prueba de nado.
        for i in range(300):
                var x := 380.0 + float(i) * 1.0
                var h := height_at(x, 40.0)
                if h < -4.5:
                        return Vector3(x, 0.0, 40.0)
        return Vector3(480.0, 0.0, 40.0)


func _create_terrain() -> void:
        var material := _create_splat_material()
        var vertex_total := 0
        var tri_total := 0
        for cz in range(CHUNKS_PER_SIDE):
                for cx in range(CHUNKS_PER_SIDE):
                        var origin := Vector3(-HALF + float(cx) * CHUNK_SIZE, 0.0, -HALF + float(cz) * CHUNK_SIZE)
                        var lods: Array[ArrayMesh] = []
                        for lod_index in range(LOD_QUADS.size()):
                                lods.append(_build_chunk_mesh(origin, LOD_QUADS[lod_index]))
                        var chunk := MeshInstance3D.new()
                        chunk.name = "Chunk_%d_%d" % [cx, cz]
                        chunk.mesh = lods[0]
                        chunk.material_override = material
                        chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
                        add_child(chunk)
                        var key := Vector2i(cx, cz)
                        _chunk_nodes[key] = chunk
                        _chunk_lods[key] = lods
                        vertex_total += (LOD_QUADS[0] + 1) * (LOD_QUADS[0] + 1)
                        tri_total += LOD_QUADS[0] * LOD_QUADS[0] * 2
        # Colision global del heightmap: la MISMA rejilla que la malla visual.
        # GodotPhysics no soporta escala no uniforme: escala uniforme (cell) con
        # alturas pre-escaladas 1/cell (docs de HeightMapShape3D).
        var collider := StaticBody3D.new()
        collider.name = "TerrainCollider"
        var collision_shape := CollisionShape3D.new()
        collision_shape.name = "TerrainCollisionShape"
        var shape := HeightMapShape3D.new()
        shape.map_width = grid_side
        shape.map_depth = grid_side
        var heights := PackedFloat32Array()
        heights.resize(grid_side * grid_side)
        for i in range(height_grid.size()):
                heights[i] = height_grid[i] / cell
        shape.map_data = heights
        collision_shape.shape = shape
        collision_shape.scale = Vector3(cell, cell, cell)
        collider.add_child(collision_shape)
        add_child(collider)
        _create_far_mesh(material)
        print("TERRAIN_MESH size=%.0fx%.0f chunks=%d chunk=%.0fm lod=%s collision=%dx%d heights=[%.1f, %.1f] lod0_tris=%d far_mesh=1" % [
                        WORLD_SIZE, WORLD_SIZE, CHUNKS_PER_SIDE * CHUNKS_PER_SIDE, CHUNK_SIZE,
                        "%d/%d/%d" % [LOD_QUADS[0], LOD_QUADS[1], LOD_QUADS[2]],
                        grid_side, grid_side, _min_height, _max_height, tri_total])
        var _unused := vertex_total


func _build_chunk_mesh(origin: Vector3, quads: int) -> ArrayMesh:
        var side := quads + 1
        var step := CHUNK_SIZE / float(quads)
        var vertices := PackedVector3Array()
        var normals := PackedVector3Array()
        var indices := PackedInt32Array()
        vertices.resize(side * side)
        normals.resize(side * side)
        for z in range(side):
                for x in range(side):
                        var px := origin.x + float(x) * step
                        var pz := origin.z + float(z) * step
                        var index := z * side + x
                        vertices[index] = Vector3(px, height_at(px, pz), pz)
                        var d := step * 0.75
                        var dx := (height_at(px + d, pz) - height_at(px - d, pz)) / (2.0 * d)
                        var dz := (height_at(px, pz + d) - height_at(px, pz - d)) / (2.0 * d)
                        normals[index] = Vector3(-dx, 1.0, -dz).normalized()
        for z in range(quads):
                for x in range(quads):
                        var i00 := z * side + x
                        var i10 := i00 + 1
                        var i01 := i00 + side
                        var i11 := i01 + 1
                        # Convencion de caras frontales de Godot para esta rejilla X/Z
                        # (la misma winding verificada de Fase 2).
                        indices.append_array(PackedInt32Array([i00, i10, i01, i10, i11, i01]))
        var arrays := []
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX] = vertices
        arrays[Mesh.ARRAY_NORMAL] = normals
        arrays[Mesh.ARRAY_INDEX] = indices
        var mesh := ArrayMesh.new()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
        return mesh


func _create_far_mesh(material: ShaderMaterial) -> void:
        # ORDEN 0.7 punto 4: UNA malla tosca para TODO el mapa (36x36 quads =
        # 2592 tris, 1 draw call) que sustituye los chunks mas alla de 460 m.
        # 0.8 m por debajo: los chunks cercanos siempre la ocultan (sin z-fight).
        var side := FAR_MESH_QUADS + 1
        var step := WORLD_SIZE / float(FAR_MESH_QUADS)
        var vertices := PackedVector3Array()
        var normals := PackedVector3Array()
        var indices := PackedInt32Array()
        vertices.resize(side * side)
        normals.resize(side * side)
        for z in range(side):
                for x in range(side):
                        var px := -HALF + float(x) * step
                        var pz := -HALF + float(z) * step
                        var index := z * side + x
                        vertices[index] = Vector3(px, height_at(px, pz) - FAR_MESH_DROPOFF, pz)
                        var d := step * 0.75
                        var dx := (height_at(px + d, pz) - height_at(px - d, pz)) / (2.0 * d)
                        var dz := (height_at(px, pz + d) - height_at(px, pz - d)) / (2.0 * d)
                        normals[index] = Vector3(-dx, 1.0, -dz).normalized()
        for z in range(FAR_MESH_QUADS):
                for x in range(FAR_MESH_QUADS):
                        var i00 := z * side + x
                        var i10 := i00 + 1
                        var i01 := i00 + side
                        var i11 := i01 + 1
                        indices.append_array(PackedInt32Array([i00, i10, i01, i10, i11, i01]))
        var arrays := []
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX] = vertices
        arrays[Mesh.ARRAY_NORMAL] = normals
        arrays[Mesh.ARRAY_INDEX] = indices
        var mesh := ArrayMesh.new()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
        _far_mesh = MeshInstance3D.new()
        _far_mesh.name = "TerrainFarMesh"
        _far_mesh.mesh = mesh
        _far_mesh.material_override = material
        _far_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(_far_mesh)
        print("TERRAIN_FAR_MESH quads=%d tris=%d dropoff=%.1f hide_chunks_at=%.0f" % [
                        FAR_MESH_QUADS, FAR_MESH_QUADS * FAR_MESH_QUADS * 2,
                        FAR_MESH_DROPOFF, FAR_CHUNK_HIDE])


func _create_splat_material() -> ShaderMaterial:
        var material := ShaderMaterial.new()
        material.shader = MATERIAL_SHADER
        for asset_id in ["Grass001", "Ground048", "Ground080", "Rock063"]:
                var prefix: String
                match asset_id:
                        "Grass001":
                                prefix = "grass"
                        "Ground048":
                                prefix = "soil"
                        "Ground080":
                                prefix = "sand"
                        "Rock063":
                                prefix = "rock"
                        _:
                                push_error("Unknown terrain material: " + asset_id)
                                continue
                material.set_shader_parameter(prefix + "_color", _load_map(asset_id, "Color"))
                material.set_shader_parameter(prefix + "_orm", _load_map(asset_id, "ORM"))
        # Ruido real CC0 (sin NoiseTexture2D): Ground037 detalle, Ground014 macro.
        material.set_shader_parameter("detail_tex", _load_map("Ground037", "Color"))
        material.set_shader_parameter("macro_noise", _load_map("Ground014", "Color"))
        material.set_shader_parameter("min_h", _min_height)
        material.set_shader_parameter("max_h", _max_height)
        material.set_shader_parameter("sea_level", SEA_LEVEL)
        return material


func _load_map(asset_id: String, map_name: String) -> Texture2D:
        var path := "res://assets/ambientcg/%s/%s_%s.jpg" % [asset_id, asset_id, map_name]
        var texture := load(path) as Texture2D
        if texture == null:
                push_error("Missing downloaded ambientCG texture: " + path)
        return texture


func _create_ocean() -> void:
        # Superficie de agua con shader propio (orden 0.4 punto 2): oleaje con
        # normales animadas, reflejo fresnel del cielo y espuma de orilla por
        # profundidad (leida del depth buffer). Sin color plano.
        var plane := PlaneMesh.new()
        plane.size = Vector2(OCEAN_SIZE, OCEAN_SIZE)
        plane.subdivide_width = 48
        plane.subdivide_depth = 48
        var ocean := MeshInstance3D.new()
        ocean.name = "Ocean"
        ocean.mesh = plane
        var material := ShaderMaterial.new()
        material.shader = WaterShader
        material.set_shader_parameter("foam_noise", _load_map("Ground037", "Color"))
        # ORDEN 0.7 punto 3: reflejo MODERADO y oscuro (antes 0.64,0.72,0.80 =
        # gris claro del horizonte: era parte del agua blanca).
        material.set_shader_parameter("sky_reflect", Color(0.28, 0.42, 0.55))
        ocean.material_override = material
        ocean.position = Vector3(0.0, SEA_LEVEL, 0.0)
        add_child(ocean)
        print("OCEAN active=true size=%.0f waves=2 foam=depth shader=water.gdshader" % OCEAN_SIZE)


func _create_border() -> void:
        # Orden 0.4 punto 2: muros invisibles MAS ALLA de la orilla, 60 m dentro
        # del agua; y un plano mundial a -18 m para que NADIE caiga al vacio.
        var wall_thickness := 40.0
        var wall_length := 2.0 * BORDER_AT + wall_thickness
        var offsets := [
                        [Vector3(BORDER_AT, 0.0, 0.0), Vector3(wall_thickness, 140.0, wall_length)],
                        [Vector3(-BORDER_AT, 0.0, 0.0), Vector3(wall_thickness, 140.0, wall_length)],
                        [Vector3(0.0, 0.0, BORDER_AT), Vector3(wall_length, 140.0, wall_thickness)],
                        [Vector3(0.0, 0.0, -BORDER_AT), Vector3(wall_length, 140.0, wall_thickness)],
        ]
        var parent := Node3D.new()
        parent.name = "BorderWalls"
        add_child(parent)
        for entry in offsets:
                var body := StaticBody3D.new()
                body.name = "InvisibleWall"
                body.collision_layer = 1
                body.collision_mask = 0
                var shape := CollisionShape3D.new()
                var box := BoxShape3D.new()
                box.size = entry[1]
                shape.shape = box
                body.add_child(shape)
                body.position = entry[0] + Vector3(0.0, 20.0, 0.0)
                parent.add_child(body)
        # Suelo mundial bajo el oceano: el jugador nunca cae por debajo.
        var floor_body := StaticBody3D.new()
        floor_body.name = "WorldFloor"
        floor_body.collision_layer = 1
        floor_body.collision_mask = 0
        var floor_shape := CollisionShape3D.new()
        var plane_shape := WorldBoundaryShape3D.new()
        plane_shape.plane = Plane(Vector3.UP, FLOOR_Y)
        floor_shape.shape = plane_shape
        floor_body.add_child(floor_shape)
        add_child(floor_body)
        print("BORDER_WALL walls=4 at=%.0f floor_y=%.0f nobody_falls=true" % [BORDER_AT, FLOOR_Y])


func _create_vegetation() -> void:
        var field := VegetationFieldScript.new()
        field.name = "VegetationField"
        add_child(field)


func _create_collision_manager() -> void:
        var manager := CollisionManagerScript.new()
        manager.name = "CollisionManager"
        add_child(manager)


func _place_player() -> void:
        var player := get_node_or_null("Player")
        if player == null:
                push_error("Player node missing in Main scene")
                return
        # ORDEN 0.7 punto 7: spawn en un PRADO con hierba, árboles y agua cerca
        # (ya no en el descampado marrón plano).
        var spot := find_spawn()
        var spawn := Vector3(spot.x, spot.y + 1.0, spot.z)
        spawn_position = spawn
        if player is Node3D:
                (player as Node3D).global_position = spawn
        var audit := "capsule=1.75 eye=1.65"
        print("PLAYER_SPAWN position=%.1f,%.1f,%.1f %s" % [spawn.x, spawn.y, spawn.z, audit])


func _create_grass() -> void:
        var player := get_node_or_null("Player")
        var grass := GrassFieldScript.new()
        grass.name = "GrassField"
        grass.player = player
        add_child(grass)


func _create_cabins() -> void:
        # ORDEN 0.7 punto 11: DOS cabañas enterables cerca del spawn (agua y
        # árboles alrededor), sobre terreno llano.
        var spawn := spawn_position
        var offsets: Array[Vector3] = [
                Vector3(26.0, 0, 18.0),
                Vector3(-34.0, 0, 30.0),
                Vector3(-28.0, 0, -26.0),
                Vector3(30.0, 0, -24.0),
        ]
        var built := 0
        for offset in offsets:
                if built >= 2:
                        break
                var position: Vector3 = spawn + offset
                var ground := height_at(position.x, position.z)
                if ground < 1.5 or slope_angle_deg(position.x, position.z) > 6.0:
                        continue
                var cabin := CabinScript.new()
                cabin.name = "Cabin%d" % (built + 1)
                var max_corner := ground
                for cx in [0.0, 6.0]:
                        for cz in [0.0, 6.0]:
                                max_corner = maxf(max_corner, height_at(position.x + cx, position.z + cz))
                cabin.position = Vector3(position.x, max_corner + 0.08, position.z)
                cabin.rotation.y = float(built) * 1.1
                add_child(cabin)
                built += 1
        print("CABINS built=%d" % built)


func _create_bloque_b_managers() -> void:
        # ORDEN 0.7 puntos 8, 9 y 10: ambiente, ciervos y aves (pooling).
        var ambient := AmbientAudioScript.new()
        ambient.name = "AmbientAudio"
        add_child(ambient)
        var animals := AnimalManagerScript.new()
        animals.name = "AnimalManager"
        add_child(animals)
        var birds := BirdManagerScript.new()
        birds.name = "BirdManager"
        add_child(birds)


func _physics_process(delta: float) -> void:
        # LOD de chunks por distancia al jugador (streaming: la malla lejana baja
        # de detalle; los chunks MUY lejanos se ocultan y los sustituye la malla
        # tosca global de 1 draw call). El colisionador heightmap es global.
        _lod_timer += delta
        if _lod_timer < 0.5:
                return
        _lod_timer = 0.0
        var player := get_node_or_null("Player") as Node3D
        if player == null:
                return
        var p := player.global_position
        var near_count := 0
        var mid_count := 0
        var far_count := 0
        var hidden_count := 0
        for key in _chunk_nodes.keys():
                var center := Vector3(float(key.x) * CHUNK_SIZE - HALF + CHUNK_SIZE * 0.5, 0.0,
                                float(key.y) * CHUNK_SIZE - HALF + CHUNK_SIZE * 0.5)
                var distance := Vector2(center.x - p.x, center.z - p.z).length()
                var chunk: MeshInstance3D = _chunk_nodes[key]
                if distance > FAR_CHUNK_HIDE:
                        # ORDEN 0.7 punto 4: la malla global cubre el mapa lejano.
                        chunk.visible = false
                        hidden_count += 1
                        far_count += 1
                        continue
                chunk.visible = true
                var lod_index := 2
                if distance < LOD_DISTANCE_NEAR:
                        lod_index = 0
                        near_count += 1
                elif distance < LOD_DISTANCE_MID:
                        lod_index = 1
                        mid_count += 1
                else:
                        far_count += 1
                var lods: Array[ArrayMesh] = _chunk_lods[key]
                if chunk.mesh != lods[lod_index]:
                        chunk.mesh = lods[lod_index]
        var line := "TERRAIN_LOD near=%d mid=%d far=%d hidden_far=%d" % [near_count, mid_count, far_count, hidden_count]
        if line != _lod_log:
                _lod_log = line
                print(line)


func _create_sky() -> void:
        # Misma configuracion de Fase 2 (orden tecnica punto 4), niebla ampliada
        # para el mapa de 1 km y el horizonte sobre el oceano.
        var sky := Sky.new()
        var sm := ProceduralSkyMaterial.new()
        sm.sky_top_color = Color(0.18, 0.38, 0.72)
        sm.sky_horizon_color = Color(0.64, 0.72, 0.80)
        sm.ground_horizon_color = Color(0.64, 0.72, 0.80)
        sm.ground_bottom_color = Color(0.58, 0.65, 0.72)
        sm.ground_curve = 0.15
        sky.sky_material = sm
        var environment := Environment.new()
        environment.background_mode = Environment.BG_SKY
        environment.sky = sky
        environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
        environment.ambient_light_sky_contribution = 0.40
        environment.ambient_light_energy = 0.55
        environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
        environment.tonemap_exposure = 1.0
        environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
        environment.fog_enabled = true
        environment.fog_mode = Environment.FOG_MODE_DEPTH
        environment.fog_light_color = Color(0.64, 0.72, 0.80)
        environment.fog_light_energy = 1.0
        environment.fog_depth_begin = 140.0
        environment.fog_depth_end = 640.0
        environment.fog_depth_curve = 1.2
        environment.fog_sky_affect = 0.12
        environment.fog_aerial_perspective = 1.0
        var world_environment := WorldEnvironment.new()
        world_environment.environment = environment
        add_child(world_environment)
