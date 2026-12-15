# Prototipos de vegetación del proyecto (mallas procedurales propias, licencia
# del repositorio). Se construyen con PrimitiveMeshes de baja poligonización y
# materiales StandardMaterial3D opacos: baratos para móvil y para el render por
# software de CI. El plugin ProtonScatter (MIT) los replica con MultiMesh.
extends Node

const TRUNK_BROWN := Color(0.30, 0.21, 0.13)
const CANOPY_DARK := Color(0.13, 0.24, 0.10)
const CANOPY_MID := Color(0.17, 0.29, 0.11)
const CANOPY_LIGHT := Color(0.21, 0.34, 0.12)
const ROCK_GRAY := Color(0.44, 0.44, 0.46)
const STEM_GREEN := Color(0.24, 0.38, 0.14)
const TUFT_GREEN := Color(0.28, 0.40, 0.15)


func _mat(color: Color) -> StandardMaterial3D:
        var m := StandardMaterial3D.new()
        m.albedo_color = color
        m.roughness = 0.95
        m.metallic = 0.0
        m.metallic_specular = 0.15
        return m


func _cone(top: float, bottom: float, height: float, segments: int) -> CylinderMesh:
        var m := CylinderMesh.new()
        m.top_radius = top
        m.bottom_radius = bottom
        m.height = height
        m.radial_segments = segments
        m.rings = 1
        return m


func _blob(radius: float, segments: int, rings: int) -> SphereMesh:
        var m := SphereMesh.new()
        m.radius = radius
        m.height = radius * 2.0
        m.radial_segments = segments
        m.rings = rings
        return m


func _part(parent: Node3D, mesh: Mesh, material: Material, pos: Vector3) -> MeshInstance3D:
        var mi := MeshInstance3D.new()
        mi.mesh = mesh
        mi.material_override = material
        mi.position = pos
        parent.add_child(mi)
        return mi


func build_pine_tree() -> Node3D:
        var root := Node3D.new()
        var trunk := _mat(TRUNK_BROWN)
        _part(root, _cone(0.07, 0.14, 1.1, 6), trunk, Vector3(0, 0.55, 0))
        var dark := _mat(CANOPY_DARK)
        var mid := _mat(CANOPY_MID)
        _part(root, _cone(0.0, 0.62, 1.0, 7), mid, Vector3(0, 1.55, 0))
        _part(root, _cone(0.0, 0.48, 0.9, 7), dark, Vector3(0, 2.25, 0))
        _part(root, _cone(0.0, 0.33, 0.75, 7), mid, Vector3(0, 2.95, 0))
        return root


func build_broadleaf_tree() -> Node3D:
        var root := Node3D.new()
        var trunk := _mat(TRUNK_BROWN)
        _part(root, _cone(0.10, 0.17, 1.0, 6), trunk, Vector3(0, 0.5, 0))
        _part(root, _blob(0.55, 8, 4), _mat(CANOPY_MID), Vector3(0, 1.5, 0))
        _part(root, _blob(0.42, 8, 4), _mat(CANOPY_LIGHT), Vector3(0.36, 1.2, 0.2))
        _part(root, _blob(0.38, 8, 4), _mat(CANOPY_DARK), Vector3(-0.34, 1.25, -0.16))
        return root


func build_bush() -> Node3D:
        var root := Node3D.new()
        _part(root, _blob(0.34, 8, 4), _mat(CANOPY_DARK), Vector3(0, 0.3, 0))
        _part(root, _blob(0.26, 8, 4), _mat(CANOPY_MID), Vector3(0.24, 0.24, 0.1))
        return root


func build_flower_white() -> Node3D:
        return _flower(Color(0.92, 0.92, 0.88))


func build_flower_yellow() -> Node3D:
        return _flower(Color(0.88, 0.72, 0.16))


func build_flower_red() -> Node3D:
        return _flower(Color(0.80, 0.22, 0.16))


func _flower(blossom_color: Color) -> Node3D:
        var root := Node3D.new()
        _part(root, _cone(0.012, 0.016, 0.3, 4), _mat(STEM_GREEN), Vector3(0, 0.15, 0))
        _part(root, _blob(0.07, 6, 3), _mat(blossom_color), Vector3(0, 0.34, 0))
        return root


func build_grass_tuft() -> Node3D:
        var root := Node3D.new()
        var mat := _mat(TUFT_GREEN)
        _part(root, _cone(0.0, 0.045, 0.28, 4), mat, Vector3(0, 0.14, 0))
        var lean := _cone(0.0, 0.038, 0.24, 4)
        var lean_mi := _part(root, lean, mat, Vector3(0.05, 0.12, 0.02))
        lean_mi.rotation = Vector3(0.22, 0.0, 0.18)
        var lean2 := _cone(0.0, 0.04, 0.26, 4)
        var lean2_mi := _part(root, lean2, mat, Vector3(-0.04, 0.13, -0.03))
        lean2_mi.rotation = Vector3(-0.2, 0.0, -0.16)
        return root


func build_rock() -> Node3D:
        var root := Node3D.new()
        var rock := _blob(0.5, 7, 4)
        var mi := _part(root, rock, _mat(ROCK_GRAY), Vector3(0, 0.28, 0))
        # Esfera achatada y enterrada ~8 cm: asentada en el terreno sin flotar.
        mi.scale = Vector3(1.0, 0.72, 0.9)
        return root


func build_prototype(proto_name: String) -> Node3D:
        match proto_name:
                "PineTree":
                        return build_pine_tree()
                "BroadleafTree":
                        return build_broadleaf_tree()
                "Bush":
                        return build_bush()
                "FlowerWhite":
                        return build_flower_white()
                "FlowerYellow":
                        return build_flower_yellow()
                "FlowerRed":
                        return build_flower_red()
                "GrassTuft":
                        return build_grass_tuft()
                "Rock":
                        return build_rock()
        push_error("Prototipo de vegetación desconocido: " + proto_name)
        return Node3D.new()
