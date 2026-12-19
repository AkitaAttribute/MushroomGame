"""Download and convert the same freely distributed VRM avatar as StorageGame."""
import json
import pathlib
import struct
import urllib.request

root = pathlib.Path(__file__).resolve().parents[1]
target = root / "assets" / "shino.glb"
target.parent.mkdir(parents=True,exist_ok=True)
url = "https://raw.githubusercontent.com/madjin/vrm-samples/e16eb187100149a315ad92c3c9968f1d5baa6c7d/vroid/beta/Sendagaya_Shino.vrm"
data = urllib.request.urlopen(urllib.request.Request(url,headers={"User-Agent":"MushroomGame"}),timeout=90).read()
assert data[:4] == b"glTF"
length, kind = struct.unpack_from("<II",data,12)
assert kind == 0x4E4F534A
doc = json.loads(data[20:20+length])
for bone in doc.get("extensions",{}).get("VRM",{}).get("humanoid",{}).get("humanBones",[]):
    doc["nodes"][bone["node"]]["name"] = "VRM_" + bone["bone"]
payload = json.dumps(doc,separators=(",",":")).encode()
payload += b" " * (-len(payload)%4)
rest = data[20+length:]
target.write_bytes(struct.pack("<4sIIII",b"glTF",2,20+len(payload)+len(rest),len(payload),0x4E4F534A)+payload+rest)
print("Avatar ready",target.stat().st_size)
