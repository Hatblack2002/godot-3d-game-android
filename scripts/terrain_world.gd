extends Node3D
const GRID := 140
const TERRAIN_SIZE := 400.0
const MATERIAL_SHADER := preload("res://scripts/terrain_splat.gdshader")
const VegetationField := preload("res://scripts/vegetation_field.gd")
var height_noise := FastNoiseLite.new()
func _ready() -> void:
    height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
    height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
    height_noise.fractal_octaves = 5
    height_noise.frequency = 0.018
    _create_sky()
    _create_terrain()
    _create_vegetation()
func _height(x: float, z: float) -> float:
    return height_noise.get_noise_2d(x, z) * 13.0 + height_noise.get_noise_2d(x * 2.1 + 40.0, z * 2.1 - 25.0) * 1.6
func _create_terrain() -> void:
    # 141x141 shared vertices, 140x140 quads, 39,200 triangles over 400 m.
    # The world extends far past the camera so the border dissolves into the
    # horizon haze instead of showing a hard edge (owner defect 4, build #43).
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
    # Trimesh collision so ProtonScatter can project vegetation onto the ground
    # with physics raycasts (the plugin ignores plain MeshInstance3D nodes).
    var collider := StaticBody3D.new()
    collider.name = "TerrainCollider"
    var collision_shape := CollisionShape3D.new()
    collision_shape.name = "TerrainCollisionShape"
    collision_shape.shape = mesh.create_trimesh_shape()
    collider.add_child(collision_shape)
    add_child(collider)
    print("TERRAIN_MESH vertices=", vertices.size(), " triangles=", indices.size() / 3, " indices=", indices.size(), " grid=", GRID, "x", GRID, " size=", TERRAIN_SIZE)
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
    # Detail noise for the two-scale micro variation (build #43 defect 3):
    # seamless 256 FBM texture, generated at runtime, one extra sampler.
    var detail_noise := FastNoiseLite.new()
    detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
    detail_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
    detail_noise.fractal_octaves = 4
    detail_noise.frequency = 0.05
    var detail_texture := NoiseTexture2D.new()
    detail_texture.width = 256
    detail_texture.height = 256
    detail_texture.seamless = true
    detail_texture.noise = detail_noise
    material.set_shader_parameter("detail_noise", detail_texture)
    return material
func _create_vegetation() -> void:
    var field := VegetationField.new()
    field.name = "VegetationField"
    add_child(field)
func _create_sky() -> void:
    var sky_material := ProceduralSkyMaterial.new()
    var horizon_color := Color(0.62, 0.66, 0.63)
    sky_material.sky_top_color = Color(0.12, 0.34, 0.65)
    sky_material.sky_horizon_color = horizon_color
    sky_material.ground_bottom_color = Color(0.20, 0.22, 0.17)
    # Below-horizon sky stays close to the fog color so the distant terrain
    # melts into it with no visible band (owner defect 4, build #43).
    sky_material.ground_horizon_color = Color(0.58, 0.60, 0.57)
    sky_material.sun_angle_max = 18.0
    var sky := Sky.new()
    sky.sky_material = sky_material
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    environment.sky = sky
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    # Lighting calibrated per Godot 4 documentation and community tutorials:
    # sun energy 1.45 with exposure 1.15 overbrightened the albedos into
    # saturated lemon yellow (measured RGB 197,201,105 in the build #43
    # capture). Sun 1.05 + filmic exposure 1.0 keeps natural tones. Ambient
    # 0.70/0.45 (build #46) washed the mid-field: reverted to 0.55/0.40.
    environment.ambient_light_sky_contribution = 0.40
    environment.ambient_light_energy = 0.55
    environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    environment.tonemap_exposure = 1.0
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.fog_enabled = true
    # Fog color exactly equals the sky horizon color and fog_sky_affect pulls
    # the sky toward it too, so terrain and sky share one boundary color.
    # Warm-neutral haze instead of bright blue: the bright blue fog of build
    # #46 washed the mid-field (frame brightness 209, green signature 0.7%).
    # Density 0.0042 keeps the far edge >= 40% blended while the near ground
    # stays under ~20% haze, preserving the material color signatures.
    environment.fog_light_color = horizon_color
    environment.fog_density = 0.0042
    # The edge melt comes from fog color == sky horizon color, so a moderate
    # sky affect is enough; 0.60 (build #47) turned even the upper sky gray
    # (sky_total 0.0%, overcast look). 0.25 keeps a natural blue gradient.
    environment.fog_sky_affect = 0.25
    var world_environment := WorldEnvironment.new()
    world_environment.environment = environment
    add_child(world_environment)
