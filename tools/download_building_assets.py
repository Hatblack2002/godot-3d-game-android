#!/usr/bin/env python3
"""Download and structurally audit the CC0 abandoned warehouse GLB.

The model is deliberately staged in CI before Godot import so the exact asset
that is exported is reproducible from a versioned source URL. This audit does
not claim that the interior is walkable; scene/collision validation follows.
"""
from __future__ import annotations
import hashlib
import json
import os
import struct
import urllib.request
from pathlib import Path

URL = "https://tevy.dev/models/abandoned-warehouse/v2/lod0.glb"
OUT = Path("assets/buildings/abandoned_warehouse_interior.glb")
MAX_BYTES = 12 * 1024 * 1024
MAX_TRIANGLES = 100_000


def download() -> bytes:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(URL, headers={"User-Agent": "ValleAbierto-AssetPipeline/1.0"})
    with urllib.request.urlopen(request, timeout=60) as response:
        if response.status != 200:
            raise RuntimeError(f"Warehouse source HTTP {response.status}")
        data = response.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise RuntimeError(f"Warehouse exceeds {MAX_BYTES} byte mobile source budget")
    if len(data) < 20 or data[:4] != b"glTF":
        raise RuntimeError("Warehouse download is not a binary glTF (GLB)")
    OUT.write_bytes(data)
    return data


def inspect_glb(data: bytes) -> dict:
    magic, version, total_length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or total_length != len(data):
        raise RuntimeError("Invalid GLB 2.0 header or length")
    json_length, json_type = struct.unpack_from("<I4s", data, 12)
    if json_type != b"JSON" or 20 + json_length > len(data):
        raise RuntimeError("Missing GLB JSON chunk")
    doc = json.loads(data[20:20 + json_length].decode("utf-8").rstrip(" \0"))
    meshes = doc.get("meshes", [])
    nodes = doc.get("nodes", [])
    accessors = doc.get("accessors", [])
    triangles = 0
    positions = 0
    for mesh in meshes:
        for primitive in mesh.get("primitives", []):
            attrs = primitive.get("attributes", {})
            if "POSITION" not in attrs:
                continue
            positions += 1
            accessor = accessors[attrs["POSITION"]]
            if "min" not in accessor or "max" not in accessor:
                raise RuntimeError("Warehouse POSITION accessor has no bounds")
            indices = primitive.get("indices")
            if indices is not None:
                count = accessors[indices].get("count", 0)
                triangles += count // 3
            else:
                triangles += accessor.get("count", 0) // 3
    if not meshes or not nodes or positions == 0:
        raise RuntimeError("Warehouse GLB contains no usable mesh nodes")
    if triangles <= 0 or triangles > MAX_TRIANGLES:
        raise RuntimeError(f"Warehouse triangle count outside budget: {triangles}")
    return {
        "nodes": len(nodes),
        "meshes": len(meshes),
        "position_primitives": positions,
        "triangles": triangles,
        "materials": len(doc.get("materials", [])),
        "textures": len(doc.get("textures", [])),
        "scenes": len(doc.get("scenes", [])),
    }


def main() -> None:
    data = download()
    report = inspect_glb(data)
    digest = hashlib.sha256(data).hexdigest()
    print("BUILDING_ASSET source=tevy_abandoned_warehouse_interior license=CC0-1.0")
    print(f"BUILDING_ASSET path={OUT} bytes={len(data)} sha256={digest}")
    print("BUILDING_ASSET_AUDIT " + " ".join(f"{k}={v}" for k, v in report.items()))
    print("BUILDING_ASSET_AUDIT structural=PASS interior_walkability=NOT_YET_VERIFIED")


if __name__ == "__main__":
    main()
