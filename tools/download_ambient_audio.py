#!/usr/bin/env python3
# ORDEN 0.7 punto 8 — verificación del audio ambiental CC0.
#
# El audio PROCESADO (ogg) está COMMITEADO en assets/audio_ambient; este script
# verifica en CADA build:
#   1) que cada OGG commiteado existe y su SHA256 coincide con ASSETS_MANIFEST.md
#      (puerta dura);
#   2) que los ORIGINALES oficiales (OGA/kenney) siguen publicando EXACTAMENTE
#      los bytes de los que se derivaron los OGG (puerta dura sobre la
#      cadena de suministro; las conversiones ffmpeg se hicieron una vez y
#      quedaron documentadas).
import hashlib
import sys
import urllib.request
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]

# (archivo commiteado, sha256 del commiteado, URL del original, sha256 del original)
AUDIO = [
    ("assets/audio_ambient/wind_loop.ogg",
     "0cfdbd3f21ed449689a9024264edf267d0037a6495813a7010827672ec191dac",
     "https://opengameart.org/sites/default/files/wind%20woosh%20loop.ogg",
     "0cfdbd3f21ed449689a9024264edf267d0037a6495813a7010827672ec191dac"),  # verbatim
    ("assets/audio_ambient/birds_day.ogg",
     "3ab05de6a8d654f7f4bda0e235ba96c14c6a208a2759de7fcddb5443ae559b08",
     "https://opengameart.org/sites/default/files/birdchirping071414.wav",
     "bc6e28bd823b653b2abf3384d4147718603af6bcd98e26166345df71a61eeb08"),  # wav->ogg
    ("assets/audio_ambient/crickets_night.ogg",
     "b8287a523ca0934946dda0063332676c0047cb85e7783d641e801c1b5a9035f5",
     "https://opengameart.org/sites/default/files/crickets.mp3",
     "90cc63e7f9aef02d2c3bee846639bd3884018a1ad1279b1faff6cb79246eb176"),  # mp3->ogg
    ("assets/audio_ambient/water_shore.ogg",
     "8c640bd7dcb5b18ae3cb890a830c3ae30752bde11d04e2f0db3a9570b9772cb9",
     "https://opengameart.org/sites/default/files/wave_01_cc0-18363__jasinski__alkaibeach.flac",
     "fcfca178eca2eac536e8c2a4ed5cf8096e44c921acd587047b3d9f1d7845435c"),  # flac->ogg
    ("assets/audio_ambient/steps_grass.ogg",
     "b373ff981e44d6f7ba2291225a4803078771029615ed81606136fdb9599906d5",
     "https://opengameart.org/sites/default/files/04-footstep.ogg",
     "b373ff981e44d6f7ba2291225a4803078771029615ed81606136fdb9599906d5"),  # verbatim
    ("assets/audio_ambient/steps_sand.ogg",
     "68ba66063efa32b3a83979194582b1420f808cd217ccb5839c382d0e08522e18",
     "https://opengameart.org/sites/default/files/Fantozzi-footsteps.7z",
     "415d360e0911c1c1c5355ee94023b772e6f4044f59b9b580610e7dbffd1840fd"),  # 7z->ogg
    ("assets/audio_ambient/steps_rock.ogg",
     "075c27afbf29b7771cb01a7bf51530b835e82c56698ca5551318fa0c6b7adb9f",
     "https://opengameart.org/sites/default/files/Fantozzi-footsteps.7z",
     "415d360e0911c1c1c5355ee94023b772e6f4044f59b9b580610e7dbffd1840fd"),
    ("assets/audio_ambient/steps_water.ogg",
     "7aeaf4ac236629cf71042f56592ffc50e36f552df12c8442600839ce10156ca3",
     "https://opengameart.org/sites/default/files/water-splash-slime-sfx.zip",
     "7cd39abb49d4362a37ba18dc0e454c7dc1d08029d4e5b683149046bc237b2eba"),  # zip->ogg
    ("assets/audio_ambient/jump.ogg",
     "b850161c99a7ceee79e20315d162039571b072b6a4ac6db2010b22b95d3b5440",
     "https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/kenney-foley-sounds/audio/Audio/Woosh/woosh4.ogg",
     "b850161c99a7ceee79e20315d162039571b072b6a4ac6db2010b22b95d3b5440"),  # verbatim
    ("assets/audio_ambient/land.ogg",
     "1cdd36f02590d2b968b1dd311334e71db8514d7c276e62ad474d01c26b37d4de",
     "https://opengameart.org/sites/default/files/Fantozzi-footsteps.7z",
     "415d360e0911c1c1c5355ee94023b772e6f4044f59b9b580610e7dbffd1840fd"),
]


def sha256_of(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    errors = []
    seen_originals = set()
    for rel, ogg_sha, original_url, original_sha in AUDIO:
        path = REPO_ROOT / rel
        if not path.is_file():
            errors.append(f"Falta {rel}")
            continue
        got = sha256_of(path.read_bytes())
        if got != ogg_sha:
            errors.append(f"SHA256 del OGG commiteado no coincide: {rel} ({got[:16]} != {ogg_sha[:16]})")
        if original_url not in seen_originals:
            seen_originals.add(original_url)
            try:
                request = urllib.request.Request(original_url,
                                                 headers={"User-Agent": "godot-android-ci/0.7"})
                with urllib.request.urlopen(request, timeout=180) as response:
                    data = response.read()
                digest = sha256_of(data)
                if digest != original_sha:
                    errors.append(f"El ORIGINAL oficial cambió: {original_url} "
                                  f"({digest[:16]} != {original_sha[:16]})")
                else:
                    print(f"AUDIO_ORIGINAL_OK {original_url.rsplit('/', 1)[-1]} "
                          f"sha256={digest[:16]}...")
            except Exception as error:
                errors.append(f"No se pudo verificar el original {original_url}: {error}")
        print(f"AUDIO_ASSET {rel} sha256={got[:16]}...")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: audio ambiental commiteado con SHA verificado y originales "
          "oficiales intactos (CC0).")


if __name__ == "__main__":
    sys.exit(main())
