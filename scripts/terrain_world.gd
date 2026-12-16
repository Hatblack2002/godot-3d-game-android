extends Node3D
const GRID := 140
const TERRAIN_SIZE := 400.0
const MATERIAL_SHADER := preload("res://scripts/terrain_splat.gdshader")
const VegetationField := preload("res://scripts/vegetation_field.gd")
var height_noise := FastNoiseLite.new()
var _min_height := INF
var _max_height := -INF
func _ready() -> void:
    height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
    height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
    height_noise.fractal_octaves = 5
    height_noise.frequency = 0.018
    _create_sky()
    _create_terrain()
    _create_vegetation()
    _place_player()
func _height(x: float, z: float) -> float:
    return height_noise.get_noise_2d(x, z) * 13.0 + height_noise.get_noise_2d(x * 2.1 + 40.0, z * 2.1 - 25.0) * 1.6
func height_at(x: float, z: float) -> float:
    return _height(x, z)
func _create_terrain() -> void:
    # 141x141 shared vertices, 140x140 quads, 39,200 triangles over 400 m.
    # The world extends far past the camera so the border dissolves into the
    # horizon haze instead of showing a hard edge (owner defect 4, build #43).
    var side := GRID + 1
    var cell := TERRAIN_SIZE / float(GRID)
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var heights := PackedFloat32Array()
    var indices := PackedInt32Array()
    vertices.resize(side * side)
    normals.resize(side * side)
    heights.resize(side * side)
    for z in range(side):
        for x in range(side):
            var px := (float(x) / GRID - 0.5) * TERRAIN_SIZE
            var pz := (float(z) / GRID - 0.5) * TERRAIN_SIZE
            var index := z * side + x
            var h := _height(px, pz)
            vertices[index] = Vector3(px, h, pz)
            # HeightMapShape3D usa paso de 1 unidad; GodotPhysics no soporta
            # escala no uniforme (docs de HeightMapShape3D), asi que la escala
            # del CollisionShape3D es uniforme (cell) y las alturas van
            # pre-escaladas por 1/cell. Orden fila-major: i = z * width + x.
            heights[index] = h / cell
            var step := cell * 0.5
            var dx := (_height(px + step, pz) - _height(px - step, pz)) / (step * 2.0)
            var dz := (_height(px, pz + step) - _height(px, pz - step)) / (step * 2.0)
            normals[index] = Vector3(-dx, 1.0, -dz).normalized()
            if h < _min_height:
                _min_height = h
            if h > _max_height:
                _max_height = h
    for z in range(GRID):
        for x in range(GRID):
            var i00 := z * side + x
            var i10 := i00 + 1
            var i01 := i00 + side
            var i11 := i01 + 1
            # Godot's front-face convention for this X/Z grid requires this order.
            indices.append_array(PackedInt32Array([i00, i10, i01, i10, i11, i01]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_INDEX] = indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var terrain := MeshInstance3D.new()
    terrain.name = "PhotographicTriplanarTerrain"
    terrain.mesh = mesh
    terrain.material_override = _create_splat_material()
    add_child(terrain)
    # Colision del terreno: StaticBody3D con HeightMapShape3D generado con las
    # MISMAS alturas que la malla (orden tecnica, punto 3). Mas rapido que el
    # trimesh para los raycasts de ProtonScatter y para el jugador.
    var collider := StaticBody3D.new()
    collider.name = "TerrainCollider"
    var collision_shape := CollisionShape3D.new()
    collision_shape.name = "TerrainCollisionShape"
    var shape := HeightMapShape3D.new()
    shape.map_width = side
    shape.map_depth = side
    shape.map_data = heights
    collision_shape.shape = shape
    collision_shape.scale = Vector3(cell, cell, cell)
    collider.add_child(collision_shape)
    add_child(collider)
    print("TERRAIN_MESH vertices=", vertices.size(), " triangles=", indices.size() / 3, " indices=", indices.size(), " grid=", GRID, "x", GRID, " size=", TERRAIN_SIZE, " heights=[%.1f, %.1f]" % [_min_height, _max_height])
func _load_map(asset_id: String, map_name: String) -> Texture2D:
    var path := "res://assets/ambientcg/%s/%s_%s.jpg" % [asset_id, asset_id, map_name]
    var texture := load(path) as Texture2D
    if texture == null:
        push_error("Missing downloaded ambientCG texture: " + path)
    return texture
func _create_splat_material() -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = MATERIAL_SHADER
    for asset_id in ["Grass001", "Ground048", "Rock063"]:
        var prefix: String
        match asset_id:
            "Grass001":
                prefix = "grass"
            "Ground048":
                prefix = "soil"
            "Rock063":
                prefix = "rock"
            _:
                push_error("Unknown terrain material: " + asset_id)
                continue
        material.set_shader_parameter(prefix + "_color", _load_map(asset_id, "Color"))
        material.set_shader_parameter(prefix + "_orm", _load_map(asset_id, "ORM"))
    # Ruido real CC0 (orden tecnica punto 5): sin NoiseTexture2D ni texturas
    # generadas. Ground037 como detalle a dos escalas, Ground014 como macro.
    material.set_shader_parameter("detail_tex", _load_map("Ground037", "Color"))
    material.set_shader_parameter("macro_noise", _load_map("Ground014", "Color"))
    material.set_shader_parameter("min_h", _min_height)
    material.set_shader_parameter("max_h", _max_height)
    return material
func _create_vegetation() -> void:
    var field := VegetationField.new()
    field.name = "VegetationField"
    add_child(field)
func _place_player() -> void:
    # Orden tecnica punto 3: spawn del jugador en el centro del mapa,
    # y = height_at(centro) + 1.0.
    var player := get_node_or_null("Player")
    if player == null:
        push_error("Player node missing in Main scene")
        return
    var spawn := Vector3(0.0, height_at(0.0, 0.0) + 1.0, 0.0)
    if player is Node3D:
        (player as Node3D).global_position = spawn
    print("PLAYER_SPAWN position=%.1f,%.1f,%.1f" % [spawn.x, spawn.y, spawn.z])
func _create_sky() -> void:
    # Orden tecnica punto 4: configuracion exacta del WorldEnvironment
    # (BG_SKY procedural, FILMIC 1.0, niebla por profundidad fundida al
    # color del horizonte, sin banda gris).
    _create_environment()

func _create_environment() -> void:
    var sky := Sky.new()
    var sm := ProceduralSkyMaterial.new()
    sm.sky_top_color = Color(0.18, 0.38, 0.72)
    sm.sky_horizon_color = Color(0.64, 0.72, 0.80)
    # ground_horizon igual al horizonte: el borde del terreno se funde con la
    # niebla y el cielo bajo-horizonte sin banda gris.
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
    environment.fog_depth_begin = 70.0
    environment.fog_depth_end = 380.0
    environment.fog_depth_curve = 1.2
    environment.fog_sky_affect = 0.12
    environment.fog_aerial_perspective = 1.0
    var world_environment := WorldEnvironment.new()
    world_environment.environment = environment
    add_child(world_environment)
