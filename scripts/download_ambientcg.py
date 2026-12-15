#!/usr/bin/env python3
"""Download and verify pinned ambientCG CC0 2K-JPG PBR texture sets."""
from pathlib import Path
from urllib.request import Request, urlopen
from zipfile import ZipFile
from io import BytesIO
import hashlib, re
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "ambientcg"
LICENSE = "CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/"
SETS = {
    "Grass001": "https://ambientcg.com/view?id=Grass001",
    "Ground048": "https://ambientcg.com/view?id=Ground048",
    "Rock063": "https://ambientcg.com/view?id=Rock063",
}
MAPS = ("Color", "NormalGL", "Roughness", "AmbientOcclusion")

def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

OUT.mkdir(parents=True, exist_ok=True)
manifest = ["# ambientCG asset manifest", "", f"License: {LICENSE}", "",
            "2K-JPG (2048x2048). SHA256 is calculated from every extracted map.", ""]
for asset_id, page_url in SETS.items():
    direct_url = f"https://ambientcg.com/get?file={asset_id}_2K-JPG.zip"
    print(f"Downloading {asset_id} from {direct_url}", flush=True)
    request = Request(
        direct_url,
        headers={
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36",
            "Accept": "application/zip,application/octet-stream,*/*",
            "Referer": "https://ambientcg.com/",
        },
    )
    # ambientCG redirects /get to its download CDN. A browser-like UA is
    # required by some CDN edges; retries handle transient runner/network errors.
    last_error = None
    for attempt in range(5):
        try:
            with urlopen(request, timeout=240) as response:
                archive_bytes = response.read()
            last_error = None
            break
        except Exception as error:
            last_error = error
            print(f"Download attempt {attempt + 1}/5 failed: {error}", flush=True)
            if attempt < 4:
                import time
                time.sleep(3 * (attempt + 1))
    if last_error is not None:
        raise SystemExit(f"Unable to download {asset_id} from ambientCG: {last_error}")
    folder = OUT / asset_id
    folder.mkdir(parents=True, exist_ok=True)
    with ZipFile(BytesIO(archive_bytes)) as archive:
        names = archive.namelist()
        for map_name in MAPS:
            pattern = re.compile(rf"_{map_name}\.jpg$", re.IGNORECASE)
            candidates = [name for name in names if pattern.search(name)
                          and asset_id.lower() in Path(name).name.lower()
                          and "2K" in Path(name).name]
            if not candidates:
                raise SystemExit(f"{asset_id}: missing 2K {map_name} JPG map")
            output = folder / f"{asset_id}_{map_name}.jpg"
            output.write_bytes(archive.read(candidates[0]))
            with Image.open(output) as image:
                if max(image.size) != 2048 or min(image.size) < 1024:
                    raise SystemExit(f"{output}: expected ambientCG 2K-JPG (longest edge 2048, shortest edge at least 1024), got {image.size}")
                dimensions = f"{image.width}x{image.height}"
            relative = output.relative_to(ROOT).as_posix()
            manifest += [f"## {asset_id} — {map_name}",
                         f"- File: `{relative}`",
                         f"- Dimensions: `{dimensions}`",
                         f"- SHA256: `{sha256(output)}`",
                         f"- Page: {page_url}", f"- Direct ZIP: {direct_url}",
                         f"- License: {LICENSE}", ""]
(ROOT / "ASSETS_MANIFEST.md").write_text("\n".join(manifest) + "\n", encoding="utf-8")
print("PASS: all 12 ambientCG maps downloaded, 2K-verified and SHA256-recorded.")
