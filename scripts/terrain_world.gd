extends Node3D
const GRID := 64
const TERRAIN_SIZE := 120.0
const TEXTURE_SIZE := 256
var height_noise := FastNoiseLite.new()
var texture_noise := FastNoiseLite.new()

func _ready() -> void:
	height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	height_noise.fractal_octaves = 5
	height_noise.frequency = 0.018
	texture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	texture_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	texture_noise.fractal_octaves = 4
	texture_noise.frequency = 0.045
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
			_add_vertex(surface, p00, Vector2(float(x) / 8.0, float(z) / 8.0))
			_add_vertex(surface, p01, Vector2(float(x) / 8.0, float(z + 1) / 8.0))
			_add_vertex(surface, p10, Vector2(float(x + 1) / 8.0, float(z) / 8.0))
			_add_vertex(surface, p10, Vector2(float(x + 1) / 8.0, float(z) / 8.0))
			_add_vertex(surface, p01, Vector2(float(x) / 8.0, float(z + 1) / 8.0))
			_add_vertex(surface, p11, Vector2(float(x + 1) / 8.0, float(z + 1) / 8.0))
	var terrain := MeshInstance3D.new()
	terrain.name = "ProceduralPBRTerrain"
	terrain.mesh = surface.commit()
	terrain.material_override = _create_pbr_material()
	add_child(terrain)

func _add_vertex(surface: SurfaceTool, point: Vector3, uv: Vector2) -> void:
	var step := 0.5
	var dx := (_height(point.x + step, point.z) - _height(point.x - step, point.z)) / (step * 2.0)
	var dz := (_height(point.x, point.z + step) - _height(point.x, point.z - step)) / (step * 2.0)
	surface.set_normal(Vector3(-dx, 1.0, -dz).normalized())
	surface.set_uv(uv)
	surface.add_vertex(point)

func _create_pbr_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(_make_albedo())
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(_make_normal())
	material.roughness_texture = ImageTexture.create_from_image(_make_roughness())
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color.WHITE
	material.roughness = 0.92
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return material

func _make_albedo() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var broad := texture_noise.get_noise_2d(float(x), float(y))
			var detail := texture_noise.get_noise_2d(float(x) * 3.7 + 91.0, float(y) * 3.7 - 37.0)
			var patch := clampf(0.5 + broad * 0.42 + detail * 0.12, 0.0, 1.0)
			var soil := Color(0.34, 0.26, 0.15, 1.0)
			var grass := Color(0.34, 0.46, 0.23, 1.0)
			image.set_pixel(x, y, soil.lerp(grass, patch))
	return image

func _make_normal() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var dx := texture_noise.get_noise_2d(float(x) + 1.0, float(y)) - texture_noise.get_noise_2d(float(x) - 1.0, float(y))
			var dy := texture_noise.get_noise_2d(float(x), float(y) + 1.0) - texture_noise.get_noise_2d(float(x), float(y) - 1.0)
			var normal := Vector3(-dx * 2.2, -dy * 2.2, 1.0).normalized()
			image.set_pixel(x, y, Color(normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5, 1.0))
	return image

func _make_roughness() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var n := texture_noise.get_noise_2d(float(x) * 1.6, float(y) * 1.6)
			var value := clampf(0.82 + n * 0.13, 0.65, 0.98)
			image.set_pixel(x, y, Color(value, value, value, 1.0))
	return image

func _create_sky() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.12, 0.27, 0.43)
	sky_material.sky_horizon_color = Color(0.66, 0.73, 0.72)
	sky_material.ground_bottom_color = Color(0.08, 0.10, 0.08)
	sky_material.ground_horizon_color = Color(0.38, 0.43, 0.36)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.78, 0.68)
	environment.ambient_light_energy = 1.15
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.25
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
