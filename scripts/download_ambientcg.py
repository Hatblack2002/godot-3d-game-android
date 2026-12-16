#!/usr/bin/env python3
"""Download ambientCG 1K CC0 maps and pack roughness/AO into ORM."""
from pathlib import Path
from urllib.request import Request, urlopen
from zipfile import ZipFile
from io import BytesIO
import hashlib, re, time
from PIL import Image
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "ambientcg"
LICENSE = "CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/"
SETS = {"Grass001": "https://ambientcg.com/view?id=Grass001", "Ground048": "https://ambientcg.com/view?id=Ground048", "Rock063": "https://ambientcg.com/view?id=Rock063"}
# Ruido real CC0 para el shader de terreno (orden técnica, punto 5): NO se
# permiten NoiseTexture2D ni texturas generadas. Ground037 = detail_tex (grano
# fino, dos escalas) y Ground014 = macro_noise (variación de baja frecuencia);
# solo se usa su mapa Color como luminancia.
NOISE_SETS = {"Ground037": "https://ambientcg.com/view?id=Ground037", "Ground014": "https://ambientcg.com/view?id=Ground014"}
def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()
manifest = ["# ambientCG mobile texture manifest", "", f"License: {LICENSE}", "", "1K-JPG Color and packed ORM maps. ORM channels: R=Roughness, G=Ambient Occlusion, B=255.", ""]
for asset_id, page_url in SETS.items():
    direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
    req = Request(direct_url, headers={"User-Agent":"Mozilla/5.0 Chrome/131.0 Safari/537.36","Accept":"application/zip,application/octet-stream,*/*","Referer":"https://ambientcg.com/"})
    last = None
    for attempt in range(5):
        try:
            with urlopen(req, timeout=240) as response:
                data = response.read()
            last = None
            break
        except Exception as error:
            last = error
            print(f"{asset_id} attempt {attempt+1}/5: {error}", flush=True)
            if attempt < 4:
                time.sleep(3 * (attempt + 1))
    if last is not None:
        raise SystemExit(f"Unable to download {asset_id}: {last}")
    folder = OUT / asset_id
    folder.mkdir(parents=True, exist_ok=True)
    with ZipFile(BytesIO(data)) as archive:
        extracted = {}
        for map_name in ("Color", "Roughness", "AmbientOcclusion"):
            pattern = re.compile(rf"_{map_name}\.jpg$", re.IGNORECASE)
            matches = [n for n in archive.namelist() if pattern.search(n) and asset_id.lower() in Path(n).name.lower() and "1K" in Path(n).name]
            if not matches:
                raise SystemExit(f"{asset_id}: missing 1K {map_name}")
            with Image.open(BytesIO(archive.read(matches[0]))) as im:
                im = im.convert("RGB")
                if max(im.size) != 1024 or min(im.size) < 512:
                    raise SystemExit(f"{asset_id} {map_name}: expected 1K, got {im.size}")
                extracted[map_name] = im.copy()
    color_path = folder / f"{asset_id}_Color.jpg"
    extracted["Color"].save(color_path, "JPEG", quality=92, optimize=True)
    rough = extracted["Roughness"].convert("L")
    ao = extracted["AmbientOcclusion"].convert("L")
    orm = Image.merge("RGB", (rough, ao, Image.new("L", rough.size, 255)))
    orm_path = folder / f"{asset_id}_ORM.jpg"
    orm.save(orm_path, "JPEG", quality=92, optimize=True)
    for path, label in ((color_path, "Color"), (orm_path, "ORM")):
        with Image.open(path) as im:
            dims = f"{im.width}x{im.height}"
        manifest += [f"## {asset_id} {label}", f"- File: {path.relative_to(ROOT).as_posix()}", f"- Dimensions: {dims}", f"- SHA256: {sha256(path)}", f"- Page: {page_url}", f"- Direct ZIP: {direct_url}", f"- License: {LICENSE}", ""]
for asset_id, page_url in NOISE_SETS.items():
    direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
    req = Request(direct_url, headers={"User-Agent":"Mozilla/5.0 Chrome/131.0 Safari/537.36","Accept":"application/zip,application/octet-stream,*/*","Referer":"https://ambientcg.com/"})
    last = None
    for attempt in range(5):
        try:
            with urlopen(req, timeout=240) as response:
                data = response.read()
            last = None
            break
        except Exception as error:
            last = error
            print(f"{asset_id} attempt {attempt+1}/5: {error}", flush=True)
            if attempt < 4:
                time.sleep(3 * (attempt + 1))
    if last is not None:
        raise SystemExit(f"Unable to download {asset_id}: {last}")
    folder = OUT / asset_id
    folder.mkdir(parents=True, exist_ok=True)
    with ZipFile(BytesIO(data)) as archive:
        pattern = re.compile(r"_Color\.jpg$", re.IGNORECASE)
        matches = [n for n in archive.namelist() if pattern.search(n) and asset_id.lower() in Path(n).name.lower() and "1K" in Path(n).name]
        if not matches:
            raise SystemExit(f"{asset_id}: missing 1K Color")
        with Image.open(BytesIO(archive.read(matches[0]))) as im:
            im = im.convert("RGB")
            if max(im.size) != 1024 or min(im.size) < 512:
                raise SystemExit(f"{asset_id} Color: expected 1K, got {im.size}")
            color_image = im.copy()
    color_path = folder / f"{asset_id}_Color.jpg"
    color_image.save(color_path, "JPEG", quality=92, optimize=True)
    with Image.open(color_path) as im:
        dims = f"{im.width}x{im.height}"
    manifest += [f"## {asset_id} Color (ruido de detalle/macro del terreno)", f"- File: {color_path.relative_to(ROOT).as_posix()}", f"- Dimensions: {dims}", f"- SHA256: {sha256(color_path)}", f"- Page: {page_url}", f"- Direct ZIP: {direct_url}", f"- License: {LICENSE}", ""]
(ROOT / "ASSETS_MANIFEST.md").write_text("\n".join(manifest) + "\n", encoding="utf-8")
print("PASS: six 1K Color/ORM maps packed and SHA256-recorded; noise Color maps (Ground037/Ground014) downloaded.")
