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
    # 97x97 shared vertices, 96x96 quads, 18,432 triangles.
    # Verified upward winding; back-face culling is restored.
    var side := GRID + 1
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var indices := PackedInt32Array()
    vertices.resize(side * side)
    normals.resize(side * side)
    for z in range(side):
        for x in range(side):
            var px := (float(x) / GRID - 0.5) * TERRAIN_SIZE
            var pz := (float(z) / GRID - 0.5) * TERRAIN_SIZE
            var index := z * side + x
            vertices[index] = Vector3(px, _height(px, pz), pz)
            var step := TERRAIN_SIZE / float(GRID) * 0.5
            var dx := (_height(px + step, pz) - _height(px - step, pz)) / (step * 2.0)
            var dz := (_height(px, pz + step) - _height(px, pz - step)) / (step * 2.0)
            normals[index] = Vector3(-dx, 1.0, -dz).normalized()
    for z in range(GRID):
        for x in range(GRID):
            var i00 := z * side + x
            var i10 := i00 + 1
            var i01 := i00 + side
            var i11 := i01 + 1
            # Godot's front-face convention for this X/Z grid requires this order.
            # Reverse of the earlier index order; normals remain explicitly upward.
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
    print("TERRAIN_MESH vertices=", vertices.size(), " triangles=", indices.size() / 3, " indices=", indices.size(), " grid=", GRID, "x", GRID)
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
    return material
func _create_sky() -> void:
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.12, 0.34, 0.65)
    sky_material.sky_horizon_color = Color(0.74, 0.83, 0.90)
    sky_material.ground_bottom_color = Color(0.20, 0.22, 0.17)
    sky_material.ground_horizon_color = Color(0.52, 0.56, 0.50)
    sky_material.sun_angle_max = 18.0
    var sky := Sky.new()
    sky.sky_material = sky_material
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    environment.sky = sky
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    # Strong directional contrast per owner review: the ambient was still
    # washing materials into a pale veil; sun and exposure now carry the light.
    environment.ambient_light_sky_contribution = 0.40
    environment.ambient_light_energy = 0.55
    environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    environment.tonemap_exposure = 1.15
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.fog_enabled = true
    environment.fog_light_color = Color(0.70, 0.78, 0.82)
    environment.fog_density = 0.0012
    environment.fog_sky_affect = 0.08
    var world_environment := WorldEnvironment.new()
    world_environment.environment = environment
    add_child(world_environment)
