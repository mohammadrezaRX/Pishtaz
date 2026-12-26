import json
import struct
from pathlib import Path

path = Path(__file__).parent / "output" / "Pishtaz_Peugeot_Pars_White_Base.glb"
data = path.read_bytes()
magic, version, total = struct.unpack("<4sII", data[:12])
assert magic == b"glTF" and version == 2 and total == len(data)

offset = 12
document = None
while offset + 8 <= len(data):
    size, kind = struct.unpack("<II", data[offset:offset + 8])
    offset += 8
    chunk = data[offset:offset + size]
    assert len(chunk) == size
    offset += size
    if kind == 0x4E4F534A:
        document = json.loads(chunk.decode("utf-8").rstrip())

assert document is not None
assert document.get("asset", {}).get("version") == "2.0"
names = {node.get("name", "") for node in document.get("nodes", [])}
assert "PEUGEOT_PARS_BASE" in names
assert "Glass_Windshield" in names and "Glass_RearScreen" in names
assert sum(name.startswith("Wheel_") and name.endswith("_Pivot") for name in names) == 4
assert document.get("meshes") and document.get("materials")
print("WHITE PARS GLB VALIDATION PASSED", len(names), "nodes")
