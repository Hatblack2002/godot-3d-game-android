#!/usr/bin/env python3
"""Descarga mapas ambientCG 1K CC0 y empaqueta roughness/AO en ORM.

ORDEN TECNICA COMPLETA: sin actions/cache para texturas. Cada build vuelve a
descargar los ZIP oficiales de ambientCG.

Modos:
  (sin flag)  --verify (CI): descarga, extrae el Color 1K VERBATIM, empaqueta
              el ORM y VERIFICA integridad de cada mapa (existe, 1K, JPEG
              valido). Imprime TEXTURE_SHA de cada mapa en el log del build.
              NO usa cache.
  --update-manifest: reescribe la seccion de terreno del manifiesto (bloque
              estatico: no requiere red).

Nota sobre el manifiesto: los mapas de terreno NO estan commiteados en el
repositorio (se regeneran en CI en cada build desde el ZIP oficial, Color
verbatim upstream y ORM con Pillow fijado ==11.3.0), por eso su bloque en
ASSETS_MANIFEST.md no declara SHA256 de repositorio: la puerta dura de SHA256
aplica a los activos versionados (vegetacion, personaje, audio, UI). La
integridad del terreno se verifica en cada build: existencia, dimension 1K y
JPEG valido + SHA informativo en el log.
"""
from pathlib import Path
from urllib.request import Request, urlopen
from zipfile import ZipFile
from io import BytesIO
import argparse
import hashlib
import re
import time

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "ambientcg"
MANIFEST_PATH = ROOT / "ASSETS_MANIFEST.md"
LICENSE = "CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/"
SETS = {
    "Grass001": "https://ambientcg.com/view?id=Grass001",
    "Ground048": "https://ambientcg.com/view?id=Ground048",
    "Ground080": "https://ambientcg.com/view?id=Ground080",
    "Rock063": "https://ambientcg.com/view?id=Rock063",
}
# Ruido real CC0 para el shader de terreno (orden tecnica, punto 5): NO se
# permiten NoiseTexture2D ni texturas generadas. Ground037 = detail_tex (grano
# fino, dos escalas) y Ground014 = macro_noise (variacion de baja frecuencia);
# solo se usa su mapa Color como luminancia.
NOISE_SETS = {
    "Ground037": "https://ambientcg.com/view?id=Ground037",
    "Ground014": "https://ambientcg.com/view?id=Ground014",
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def fetch_zip(asset_id: str, direct_url: str) -> ZipFile:
    req = Request(direct_url, headers={
        "User-Agent": "Mozilla/5.0 Chrome/131.0 Safari/537.36",
        "Accept": "application/zip,application/octet-stream,*/*",
        "Referer": "https://ambientcg.com/",
    })
    last = None
    for attempt in range(5):
        try:
            with urlopen(req, timeout=240) as response:
                data = response.read()
            return ZipFile(BytesIO(data))
        except Exception as error:  # noqa: BLE001
            last = error
            print(f"{asset_id} attempt {attempt+1}/5: {error}", flush=True)
            if attempt < 4:
                time.sleep(3 * (attempt + 1))
    raise SystemExit(f"Unable to download {asset_id}: {last}")


def extract_verbatim_1k(archive: ZipFile, asset_id: str, map_name: str) -> bytes:
    """Extrae el JPG 1K verbatim (bytes oficiales de ambientCG)."""
    pattern = re.compile(rf"_{map_name}\.jpg$", re.IGNORECASE)
    matches = [n for n in archive.namelist()
               if pattern.search(n) and asset_id.lower() in Path(n).name.lower()
               and "1K" in Path(n).name]
    if not matches:
        raise SystemExit(f"{asset_id}: missing 1K {map_name}")
    data = archive.read(matches[0])
    with Image.open(BytesIO(data)) as im:
        if max(im.size) != 1024 or min(im.size) < 512:
            raise SystemExit(f"{asset_id} {map_name}: expected 1K, got {im.size}")
    return data


def build_and_check() -> list[dict]:
    """Descarga todo, escribe los mapas y verifica integridad. Devuelve entradas."""
    entries = []
    for asset_id, page_url in SETS.items():
        direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
        folder = OUT / asset_id
        folder.mkdir(parents=True, exist_ok=True)
        archive = fetch_zip(asset_id, direct_url)
        with archive:
            color_data = extract_verbatim_1k(archive, asset_id, "Color")
            rough_data = extract_verbatim_1k(archive, asset_id, "Roughness")
            ao_data = extract_verbatim_1k(archive, asset_id, "AmbientOcclusion")
        color_path = folder / f"{asset_id}_Color.jpg"
        color_path.write_bytes(color_data)
        with Image.open(BytesIO(rough_data)) as rough_im, Image.open(BytesIO(ao_data)) as ao_im:
            rough = rough_im.convert("L")
            ao = ao_im.convert("L")
            # Convencion ORM del PLAN: R = roughness, G = ambient occlusion, B = 255.
            orm = Image.merge("RGB", (rough, ao, Image.new("L", rough.size, 255)))
        orm_path = folder / f"{asset_id}_ORM.jpg"
        orm.save(orm_path, "JPEG", quality=92, optimize=True)
        entries.append({"file": color_path, "id": f"{asset_id} Color",
                        "data": color_data})
        entries.append({"file": orm_path, "id": f"{asset_id} ORM"})
    for asset_id, page_url in NOISE_SETS.items():
        direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
        folder = OUT / asset_id
        folder.mkdir(parents=True, exist_ok=True)
        archive = fetch_zip(asset_id, direct_url)
        with archive:
            color_data = extract_verbatim_1k(archive, asset_id, "Color")
        color_path = folder / f"{asset_id}_Color.jpg"
        color_path.write_bytes(color_data)
        entries.append({"file": color_path, "id": f"{asset_id} Color (ruido)",
                        "data": color_data})
    return entries


def verify_integrity(entries: list[dict]) -> None:
    """Puerta dura de terreno: existe, dimension 1K y JPEG valido."""
    problems = []
    for entry in entries:
        path: Path = entry["file"]
        if not path.is_file() or path.stat().st_size < 1024:
            problems.append(f"{path}: falta o vacio")
            continue
        try:
            with Image.open(path) as im:
                if max(im.size) != 1024 or min(im.size) < 512:
                    problems.append(f"{path}: se esperaba 1K, se obtuvo {im.size}")
                im.verify()
        except Exception as error:  # noqa: BLE001
            problems.append(f"{path}: JPEG invalido ({error})")
            continue
        digest = sha256_bytes(path.read_bytes())
        print(f"TEXTURE_SHA file={path.relative_to(ROOT).as_posix()} id={entry['id']} "
              f"sha256={digest}", flush=True)
    if problems:
        print("VERIFY_TEXTURES FAIL:", flush=True)
        for problem in problems:
            print("  " + problem, flush=True)
        raise SystemExit(1)
    print(f"VERIFY_TEXTURES OK ({len(entries)} mapas 1K: existen, dimension 1K y "
          f"JPEG valido; SHA informativo en el log)", flush=True)


def terrain_manifest_lines() -> str:
    """Bloque ESTATICO de terreno (sin red): URLs exactas + proceso + gate."""
    lines = [
        "## Terreno — ambientCG (CC0 1.0)",
        "",
        "Mapas 1K NO commiteados: se descargan del ZIP oficial de ambientCG en CADA",
        "build (sin actions/cache) y se verifica integridad (existencia, dimension",
        "1K, JPEG valido; SHA informativo en el log del build). El mapa Color se",
        "extrae verbatim del ZIP; el mapa ORM se empaqueta con Pillow fijado",
        "(Pillow==11.3.0): R=roughness, G=AO, B=255. La puerta dura de SHA256 del",
        "manifiesto aplica a los activos versionados mas abajo.",
        "",
    ]
    for asset_id, page_url in list(SETS.items()):
        direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
        lines += [
            f"- File: assets/ambientcg/{asset_id}/{asset_id}_Color.jpg",
            f"- ID: {asset_id} Color",
            f"- URL: {direct_url}",
            f"- Page: {page_url}",
            f"- License: {LICENSE}",
            "- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)",
            "",
            f"- File: assets/ambientcg/{asset_id}/{asset_id}_ORM.jpg",
            f"- ID: {asset_id} ORM",
            f"- URL: {direct_url}",
            f"- Page: {page_url}",
            f"- License: {LICENSE}",
            "- Note: ORM empaquetado en CI con Pillow fijado (sin SHA de repo)",
            "",
        ]
    for asset_id, page_url in NOISE_SETS.items():
        direct_url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
        lines += [
            f"- File: assets/ambientcg/{asset_id}/{asset_id}_Color.jpg",
            f"- ID: {asset_id} Color (ruido de detalle/macro del terreno)",
            f"- URL: {direct_url}",
            f"- Page: {page_url}",
            f"- License: {LICENSE}",
            "- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)",
            "",
        ]
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update-manifest", action="store_true",
                        help="reescribe la seccion de terreno del manifiesto "
                             "(bloque estatico, no requiere descargas)")
    args = parser.parse_args()
    if args.update_manifest:
        new_text = "# ASSETS_MANIFEST — activos reales del juego (orden tecnica COMPLETA)\n\n" \
            "Regla: cada activo versionado en el repositorio lista su URL exacta de\n" \
            "origen, licencia y el SHA256 del archivo que usa el juego. El workflow NO\n" \
            "usa actions/cache para GLB, audio ni texturas: en cada build vuelve a\n" \
            "descargar las URLs oficiales y FALLA si el SHA256 de un activo versionado\n" \
            "no coincide con este manifiesto.\n\n" \
            + terrain_manifest_lines()
        if MANIFEST_PATH.is_file():
            old = MANIFEST_PATH.read_text(encoding="utf-8")
            marker = "## Vegetacion, personaje y audio"
            if marker in old:
                new_text = new_text.rstrip() + "\n" + old[old.index(marker):]
        MANIFEST_PATH.write_text(new_text, encoding="utf-8")
        print("ASSETS_MANIFEST.md seccion de terreno actualizada", flush=True)
        print("PASS: terrain manifest section written (static block).", flush=True)
        return
    entries = build_and_check()
    verify_integrity(entries)
    print("PASS: ten 1K Color/ORM/noise maps downloaded fresh, integrity verified.",
          flush=True)


if __name__ == "__main__":
    main()
