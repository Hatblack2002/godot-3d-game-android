extends Node3D

const GRID := 96
const TERRAIN_SIZE := 120.0
const MATERIAL_SHADER := preload("res://scripts/terrain_splat.gdshader")
var height_noise := FastNoiseLite.new()

func _ready() -> void:
    height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
    height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
    height_noise.fractal_octaves = 5
    height_noise.frequency = 0.018
    _create_sky()
    _create_terrain()

func _height(x: float, z: float) -> float:
    return height_noise.get_noise_2d(x, z) * 7.0 + height_noise.get_noise_2d(x * 2.1 + 40.0, z * 2.1 - 25.0) * 1.1

func _create_terrain() -> void:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for z in range(GRID):
        for x in range(GRID):
            var x0 := (float(x) / GRID - 0.5) * TERRAIN_SIZE
            var x1 := (float(x + 1) / GRID - 0.5) * TERRAIN_SIZE
            var z0 := (float(z) / GRID - 0.5) * TERRAIN_SIZE
            var z1 := (float(z + 1) / GRID - 0.5) * TERRAIN_SIZE
            var p00 := Vector3(x0, _height(x0, z0), z0)
            var p10 := Vector3(x1, _height(x1, z0), z0)
            var p01 := Vector3(x0, _height(x0, z1), z1)
            var p11 := Vector3(x1, _height(x1, z1), z1)
            _add_vertex(surface, p00)
            _add_vertex(surface, p01)
            _add_vertex(surface, p10)
            _add_vertex(surface, p10)
            _add_vertex(surface, p01)
            _add_vertex(surface, p11)
    # Triplanar shader samples in world space; tangent generation requires UVs and is unnecessary.
    var terrain := MeshInstance3D.new()
    terrain.name = "PhotographicTriplanarTerrain"
    terrain.mesh = surface.commit()
    terrain.material_override = _create_splat_material()
    add_child(terrain)

func _add_vertex(surface: SurfaceTool, point: Vector3) -> void:
    var step := 0.5
    var dx := (_height(point.x + step, point.z) - _height(point.x - step, point.z)) / (step * 2.0)
    var dz := (_height(point.x, point.z + step) - _height(point.x, point.z - step)) / (step * 2.0)
    surface.set_normal(Vector3(-dx, 1.0, -dz).normalized())
    surface.add_vertex(point)

func _load_map(asset_id: String, map_name: String) -> Texture2D:
    var path := "res://assets/ambientcg/%s/%s_%s.jpg" % [asset_id, asset_id, map_name]
    var texture := load(path) as Texture2D
    if texture == null:
        push_error("Missing downloaded ambientCG texture: " + path)
    return texture

func _create_splat_material() -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = MATERIAL_SHADER
    var ids := ["Grass001", "Ground048", "Rock063"]
    var prefixes := ["grass", "soil", "rock"]
    for i in range(ids.size()):
        material.set_shader_parameter(prefixes[i] + "_color", _load_map(ids[i], "Color"))
        material.set_shader_parameter(prefixes[i] + "_normal", _load_map(ids[i], "NormalGL"))
        material.set_shader_parameter(prefixes[i] + "_roughness", _load_map(ids[i], "Roughness"))
        material.set_shader_parameter(prefixes[i] + "_ao", _load_map(ids[i], "AmbientOcclusion"))
    return material

func _create_sky() -> void:
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.20, 0.43, 0.68)
    sky_material.sky_horizon_color = Color(0.78, 0.86, 0.92)
    sky_material.ground_bottom_color = Color(0.22, 0.25, 0.20)
    sky_material.ground_horizon_color = Color(0.55, 0.61, 0.55)
    sky_material.sun_angle_max = 18.0
    var sky := Sky.new()
    sky.sky_material = sky_material
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    environment.sky = sky
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    environment.ambient_light_sky_contribution = 0.8
    environment.ambient_light_energy = 1.0
    environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    environment.tonemap_exposure = 1.0
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    var world_environment := WorldEnvironment.new()
    world_environment.environment = environment
    add_child(world_environment)
