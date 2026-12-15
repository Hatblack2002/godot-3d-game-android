extends Node3D
const GRID := 64
const TERRAIN_SIZE := 120.0
const TEXTURE_SIZE := 256

func _ready() -> void:
	_create_sky()
	_create_terrain()

func _height(x: float, z: float) -> float:
	return sin(x * 0.075) * 1.35 + cos(z * 0.061) * 1.05 + sin((x + z) * 0.11) * 0.48 + cos((x - z) * 0.035) * 0.7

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
	surface.generate_normals()
	var terrain := MeshInstance3D.new()
	terrain.name = "ProceduralPBRTerrain"
	terrain.mesh = surface.commit()
	terrain.material_override = _create_pbr_material()
	add_child(terrain)

func _add_vertex(surface: SurfaceTool, point: Vector3, uv: Vector2) -> void:
	surface.set_uv(uv)
	surface.add_vertex(point)

func _create_pbr_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(_make_albedo())
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(_make_normal())
	material.roughness_texture = ImageTexture.create_from_image(_make_roughness())
	material.roughness = 0.92
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return material

func _make_albedo() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var n := 0.5 + 0.22 * sin(float(x) * 0.17) * cos(float(y) * 0.13) + 0.12 * sin(float(x + y) * 0.39)
			image.set_pixel(x, y, Color(0.19 + n * 0.22, 0.22 + n * 0.25, 0.12 + n * 0.12, 1.0))
	return image

func _make_normal() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var dx := 0.5 * cos(float(x) * 0.21) * sin(float(y) * 0.16)
			var dy := 0.5 * sin(float(x) * 0.16) * cos(float(y) * 0.21)
			var normal := Vector3(-dx, -dy, 1.0).normalized()
			image.set_pixel(x, y, Color(normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5, 1.0))
	return image

func _make_roughness() -> Image:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var value := 0.78 + 0.18 * absf(sin(float(x) * 0.09) * cos(float(y) * 0.11))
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
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
