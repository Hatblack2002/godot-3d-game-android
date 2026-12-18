#!/usr/bin/env python3
"""Inspecciona tracks glTF de fauna para detectar root motion y escalas animadas."""
from pathlib import Path
import json, struct

ROOT = Path(__file__).resolve().parents[1]

def read_glb(path: Path):
    data = path.read_bytes()
    magic, version, total = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or total != len(data):
        raise ValueError(f"GLB inválido: {path}")
    offset = 12
    while offset < len(data):
        length, kind = struct.unpack_from("<I4s", data, offset)
        chunk = data[offset + 8:offset + 8 + length]
        if kind == b"JSON":
            return json.loads(chunk.decode("utf-8"))
        offset += 8 + length
    raise ValueError(f"GLB sin JSON: {path}")

def main():
    for rel, animation_names in (
        ("assets/animals/deer.glb", {"Gallop", "Walk"}),
        ("assets/birds/crow.glb", {"Fly", "Glide"}),
        ("assets/birds/house_sparrow.glb", {"Fly", "Glide"}),
    ):
        path = ROOT / rel
        gltf = read_glb(path)
        nodes = gltf.get("nodes", [])
        accessors = gltf.get("accessors", [])
        print(f"WILDLIFE_GLB file={rel} nodes={len(nodes)} skins={len(gltf.get('skins', []))}")
        if rel.endswith("deer.glb") and gltf.get("skins"):
            skin = gltf["skins"][0]
            joints = [nodes[i].get("name", str(i)) for i in skin.get("joints", [])]
            print("DEER_JOINTS " + ",".join(joints))
        for animation in gltf.get("animations", []):
            if animation.get("name") not in animation_names:
                continue
            for channel in animation.get("channels", []):
                target = channel.get("target", {})
                node_index = target.get("node")
                node_name = nodes[node_index].get("name", str(node_index)) if node_index is not None else "<weights>"
                sampler = animation.get("samplers", [])[channel["sampler"]]
                accessor = accessors[sampler["output"]]
                minimum = accessor.get("min", [])
                maximum = accessor.get("max", [])
                path_name = target.get("path", "weights")
                print(f"WILDLIFE_TRACK file={path.name} clip={animation.get('name')} node={node_name} path={path_name} min={minimum} max={maximum}")
    print("WILDLIFE_TRACK_INSPECTION_OK")

if __name__ == "__main__":
    main()
