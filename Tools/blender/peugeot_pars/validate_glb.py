#!/usr/bin/env python3
"""Dependency-free structural validator for the generated Peugeot Pars GLB."""
from __future__ import annotations

import argparse
import json
import struct
from pathlib import Path


JSON_CHUNK = 0x4E4F534A
BIN_CHUNK = 0x004E4942


def fail(message: str) -> None:
    raise SystemExit("GLB VALIDATION FAILED: " + message)


def load_glb(path: Path):
    data = path.read_bytes()
    if len(data) < 20:
        fail("file is too small to be a valid GLB")
    magic, version, declared_length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        fail("incorrect GLB magic")
    if version != 2:
        fail(f"unsupported GLB version {version}")
    if declared_length != len(data):
        fail(f"header length {declared_length} does not match file size {len(data)}")

    offset = 12
    document = None
    binary_chunk = None
    chunk_count = 0
    while offset < len(data):
        if offset + 8 > len(data):
            fail("truncated chunk header")
        chunk_length, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        end = offset + chunk_length
        if chunk_length == 0 or end > len(data):
            fail("invalid or truncated chunk payload")
        payload = data[offset:end]
        if chunk_type == JSON_CHUNK:
            if document is not None:
                fail("multiple JSON chunks")
            try:
                document = json.loads(payload.decode("utf-8").rstrip(" \\t\\r\\n\\0"))
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                fail(f"cannot decode GLB JSON chunk: {exc}")
        elif chunk_type == BIN_CHUNK:
            binary_chunk = payload
        offset = end
        chunk_count += 1

    if document is None:
        fail("missing JSON chunk")
    if chunk_count < 2:
        fail("binary payload chunk is missing")
    if document.get("asset", {}).get("version") != "2.0":
        fail("asset.version must be 2.0")
    return document, binary_chunk, len(data)


def validate(document, binary_chunk: bytes, file_size: int):
    nodes = document.get("nodes", [])
    meshes = document.get("meshes", [])
    materials = document.get("materials", [])
    accessors = document.get("accessors", [])
    views = document.get("bufferViews", [])

    if not nodes or not meshes or not materials or not accessors or not views:
        fail("nodes, meshes, materials, accessors and bufferViews must be present")

    names = {node.get("name", "") for node in nodes}
    required = {
        "PARS_SPORT_ROOT",
        "BODY_MainShell",
        "BODY_RoofPanel",
        "GLASS_Windshield",
        "GLASS_RearScreen",
        "GLASS_SideFront_-1",
        "GLASS_SideFront_1",
        "MIRROR_Optic_-1",
        "MIRROR_Optic_1",
        "WHEEL_FRONT_LEFT_PIVOT",
        "WHEEL_FRONT_RIGHT_PIVOT",
        "WHEEL_REAR_LEFT_PIVOT",
        "WHEEL_REAR_RIGHT_PIVOT",
        "WHEEL_FRONT_LEFT_TIRE",
        "WHEEL_FRONT_RIGHT_TIRE",
        "WHEEL_REAR_LEFT_TIRE",
        "WHEEL_REAR_RIGHT_TIRE",
        "CABIN_PILLAR_A_1",
        "CABIN_PILLAR_C_-1",
        "WHEEL_FRONT_LEFT_TREAD_DETAIL",
        "TRIM_WheelArch_1_F",
    }
    missing = sorted(required - names)
    if missing:
        fail("missing required scene nodes: " + ", ".join(missing))

    node_index = {node.get("name"): index for index, node in enumerate(nodes)}
    for pivot_name in (
        "WHEEL_FRONT_LEFT_PIVOT", "WHEEL_FRONT_RIGHT_PIVOT",
        "WHEEL_REAR_LEFT_PIVOT", "WHEEL_REAR_RIGHT_PIVOT",
    ):
        pivot = nodes[node_index[pivot_name]]
        child_names = {nodes[i].get("name", "") for i in pivot.get("children", [])}
        if not any(name.endswith("_TIRE") for name in child_names):
            fail(f"{pivot_name} has no direct tire child")
        if not any("RIM" in name for name in child_names):
            fail(f"{pivot_name} has no direct rim child")

    for node in nodes:
        mesh_index = node.get("mesh")
        if mesh_index is not None and not (0 <= mesh_index < len(meshes)):
            fail(f"node {node.get('name')} references invalid mesh index")
        for child in node.get("children", []):
            if not (0 <= child < len(nodes)):
                fail(f"node {node.get('name')} references invalid child")

    primitive_count = 0
    for mesh in meshes:
        primitives = mesh.get("primitives", [])
        if not primitives:
            fail(f"mesh {mesh.get('name')} has no primitives")
        primitive_count += len(primitives)
        for primitive in primitives:
            attributes = primitive.get("attributes", {})
            if "POSITION" not in attributes:
                fail(f"mesh {mesh.get('name')} has no POSITION attribute")
            for accessor_index in list(attributes.values()) + (
                [primitive["indices"]] if "indices" in primitive else []
            ):
                if not (0 <= accessor_index < len(accessors)):
                    fail(f"mesh {mesh.get('name')} references invalid accessor")
                if accessors[accessor_index].get("count", 0) <= 0:
                    fail(f"mesh {mesh.get('name')} has an empty accessor")

    for view in views:
        if view.get("buffer", 0) != 0:
            fail("unexpected external buffer index")
        start = view.get("byteOffset", 0)
        end = start + view.get("byteLength", 0)
        if start < 0 or end > len(binary_chunk):
            fail("bufferView extends beyond the GLB binary chunk")

    material_names = {material.get("name", "") for material in materials}
    expected_material_fragments = (
        "metallic blue basecoat",
        "laminated windshield",
        "reflective silver optical surface",
        "vulcanized rubber",
        "machined bright aluminum",
    )
    for fragment in expected_material_fragments:
        if not any(fragment in name for name in material_names):
            fail("missing expected PBR material: " + fragment)

    for material in materials:
        pbr = material.get("pbrMetallicRoughness", {})
        for key in ("metallicFactor", "roughnessFactor"):
            value = pbr.get(key, 0.0)
            if not isinstance(value, (int, float)) or not 0.0 <= value <= 1.0:
                fail(f"material {material.get('name')} has invalid {key}")
        alpha = pbr.get("baseColorFactor", [1, 1, 1, 1])[3]
        if not 0.0 <= alpha <= 1.0:
            fail(f"material {material.get('name')} has invalid alpha")

    scene_index = document.get("scene", 0)
    scenes = document.get("scenes", [])
    if not scenes or not (0 <= scene_index < len(scenes)):
        fail("active scene reference is invalid")
    scene_roots = scenes[scene_index].get("nodes", [])
    if not scene_roots:
        fail("active scene has no root nodes")

    return {
        "status": "passed",
        "file_bytes": file_size,
        "glb_version": document["asset"]["version"],
        "nodes": len(nodes),
        "meshes": len(meshes),
        "mesh_primitives": primitive_count,
        "materials": len(materials),
        "accessors": len(accessors),
        "buffer_views": len(views),
        "binary_bytes": len(binary_chunk),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "glb",
        nargs="?",
        default="Tools/blender/peugeot_pars/output/Pishtaz_Peugeot_Pars_Sport.glb",
    )
    args = parser.parse_args()
    path = Path(args.glb)
    if not path.is_file():
        fail(f"file does not exist: {path}")
    document, binary_chunk, file_size = load_glb(path)
    report = validate(document, binary_chunk, file_size)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
