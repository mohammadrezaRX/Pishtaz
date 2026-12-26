import json
import struct
from pathlib import Path

path = Path(__file__).parent / "output" / "Pishtaz_Peugeot_Pars_HighDetail.glb"
data = path.read_bytes()
assert len(data) >= 20, "GLB is unexpectedly small"
magic, version, total = struct.unpack("<4sII", data[:12])
assert magic == b"glTF" and version == 2 and total == len(data), "Invalid GLB header"

offset = 12
document = None
while offset + 8 <= len(data):
    size, kind = struct.unpack("<II", data[offset:offset + 8])
    offset += 8
    chunk = data[offset:offset + size]
    assert len(chunk) == size, "Truncated GLB chunk"
    offset += size
    if kind == 0x4E4F534A:
        document = json.loads(chunk.decode("utf-8").rstrip())

assert document is not None, "GLB JSON chunk is missing"
assert document.get("asset", {}).get("version") == "2.0"
nodes = document.get("nodes", [])
names = {node.get("name", "") for node in nodes}
required = {
    "PEUGEOT_PARS_BASE",
    "Body_Side_Skin_1",
    "Body_Roof_Crowned",
    "Glass_Windshield",
    "Glass_Rear_Screen",
    "Front_Bumper_Shell",
    "Rear_Bumper_Shell",
    "Headlamp_Clear_Lens_1",
    "Body_Front_End_Panel",
    "Body_Rear_End_Panel",
    "Rear_Lamp_Lower_Red_1",
    "Rear_Lamp_Upper_Clear_1",
    "Rear_Lamp_Amber_1",
    "Rear_Plate_BodyColour_Bezel",
    "Rear_Plate_Recess",
    "Rear_Registration_Plate",
}
missing = sorted(required - names)
assert not missing, "Missing GLB model nodes: " + ", ".join(missing)

spin = [name for name in names if name.startswith("Wheel_") and name.endswith("_SpinPivot")]
steer = [name for name in names if name.startswith("Wheel_") and name.endswith("_SteerPivot")]
assert len(spin) == 4, f"Expected 4 wheel spin pivots, found {len(spin)}"
assert len(steer) == 4, f"Expected 4 wheel steer pivots, found {len(steer)}"
assert document.get("meshes"), "GLB has no meshes"
assert document.get("materials"), "GLB has no materials"

print("PEUGEOT PARS HIGH-DETAIL GLB VALIDATION PASSED",
      len(nodes), "nodes,", len(document["meshes"]), "meshes,",
      len(document["materials"]), "materials")
