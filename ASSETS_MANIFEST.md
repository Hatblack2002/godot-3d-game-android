# ASSETS_MANIFEST — activos reales del juego (orden tecnica COMPLETA)

Regla: cada activo versionado en el repositorio lista su URL exacta de
origen, licencia y el SHA256 del archivo que usa el juego. El workflow NO
usa actions/cache para GLB, audio ni texturas: en cada build vuelve a
descargar las URLs oficiales y FALLA si el SHA256 de un activo versionado
no coincide con este manifiesto.

## Terreno — ambientCG (CC0 1.0)

Mapas 1K NO commiteados: se descargan del ZIP oficial de ambientCG en CADA
build (sin actions/cache) y se verifica integridad (existencia, dimension
1K, JPEG valido; SHA informativo en el log del build). El mapa Color se
extrae verbatim del ZIP; el mapa ORM se empaqueta con Pillow fijado
(Pillow==11.3.0): R=roughness, G=AO, B=255. La puerta dura de SHA256 del
manifiesto aplica a los activos versionados mas abajo.

- File: assets/ambientcg/Grass001/Grass001_Color.jpg
- ID: Grass001 Color
- URL: https://ambientcg.com/get?file=Grass001_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Grass001
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)

- File: assets/ambientcg/Grass001/Grass001_ORM.jpg
- ID: Grass001 ORM
- URL: https://ambientcg.com/get?file=Grass001_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Grass001
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: ORM empaquetado en CI con Pillow fijado (sin SHA de repo)

- File: assets/ambientcg/Ground048/Ground048_Color.jpg
- ID: Ground048 Color
- URL: https://ambientcg.com/get?file=Ground048_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Ground048
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)

- File: assets/ambientcg/Ground048/Ground048_ORM.jpg
- ID: Ground048 ORM
- URL: https://ambientcg.com/get?file=Ground048_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Ground048
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: ORM empaquetado en CI con Pillow fijado (sin SHA de repo)

- File: assets/ambientcg/Rock063/Rock063_Color.jpg
- ID: Rock063 Color
- URL: https://ambientcg.com/get?file=Rock063_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Rock063
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)

- File: assets/ambientcg/Rock063/Rock063_ORM.jpg
- ID: Rock063 ORM
- URL: https://ambientcg.com/get?file=Rock063_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Rock063
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: ORM empaquetado en CI con Pillow fijado (sin SHA de repo)

- File: assets/ambientcg/Ground037/Ground037_Color.jpg
- ID: Ground037 Color (ruido de detalle/macro del terreno)
- URL: https://ambientcg.com/get?file=Ground037_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Ground037
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)

- File: assets/ambientcg/Ground014/Ground014_Color.jpg
- ID: Ground014 Color (ruido de detalle/macro del terreno)
- URL: https://ambientcg.com/get?file=Ground014_1K-JPG.zip
- Page: https://ambientcg.com/view?id=Ground014
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/
- Note: mapa _Color.jpg 1K extraido verbatim del ZIP oficial (sin SHA de repo)

## Vegetacion, personaje y audio (versionados en el repositorio — orden tecnica COMPLETA)

Los archivos de esta seccion estan COMMITEADOS en el repositorio. En cada
build el workflow ejecuta `rm -rf assets/vegetation assets/arms assets/audio`,
vuelve a descargar las URLs oficiales y regenera los archivos (gltf-transform
4.5.1 y Pillow fijados); falla si el SHA256 no coincide con este manifiesto.
Sin actions/cache para GLB, audio ni texturas.

- File: assets/vegetation/tree_a.glb
- ID: CommonTree_5
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/CommonTree_5.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 2848
- Materials: trunk, foliage
- Height_m: 7.01
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: a4eb5368663ea44d4c607dd7f1ca5502104e288bfdb331a39f923b43caff2281

- File: assets/vegetation/tree_b.glb
- ID: Pine_5
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Pine_5.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 1646
- Materials: trunk, foliage
- Height_m: 8.72
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 2de03a32d618472785d919a9412e27a2353018e4357628f139dad03ab7cec6b7

- File: assets/vegetation/shrub_a.glb
- ID: Bush_Common
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Bush_Common.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 900
- Materials: foliage
- Height_m: 1.58
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: ecd5d22e881f749e14c48e289b7519acc915488c81fdef1e323b2cb8b9924eee

- File: assets/vegetation/shrub_b.glb
- ID: Bush_Common_Flowers
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Bush_Common_Flowers.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 1368
- Materials: foliage, foliage_2
- Height_m: 1.58
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 411c32ef31ef506b7450ee98fa1ce0769f02cbbcfa731c4cde9efffa82f2943a

- File: assets/vegetation/rock_a.glb
- ID: Rock_Medium_1
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Rock_Medium_1.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 342
- Materials: rock
- Height_m: 2.26
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 25fc423ac3e06cb6e3e4fc253e6415a954c6f766549d72c1ac7428cdb50806d3

- File: assets/vegetation/rock_b.glb
- ID: Rock_Medium_2
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Rock_Medium_2.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 244
- Materials: rock
- Height_m: 1.9
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 492f303932f79639c264cde5dbb7e4cace2966768eb0c1d287b1df75a1e55090

- File: assets/vegetation/rock_c.glb
- ID: Rock_Medium_3
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Rock_Medium_3.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 522
- Materials: rock
- Height_m: 2.32
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 2f33f323125369b0ad76f32c7a9bfee9e4b1deb8df70c3d79e1bbf109a6f637e

- File: assets/vegetation/grass_a.glb
- ID: Grass_Common_Tall
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Grass_Common_Tall.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 326
- Materials: foliage
- Height_m: 1.87
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 1ed6965fe75a972f1de7703f73c22b1872b6cb725cb664c0cdf5c3ec86b2b4b0

- File: assets/vegetation/grass_b.glb
- ID: Grass_Wispy_Tall
- URL: https://media.githubusercontent.com/media/series-ai/jam-ready-assets/main/quaternius-stylized-nature/3D/nature/Grass_Wispy_Tall.gltf
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ Quaternius 'Stylized Nature Mega Kit' (License.txt con SPDX CC0-1.0 en el espejo github.com/series-ai/jam-ready-assets)
- Triangles: 475
- Materials: foliage
- Height_m: 1.67
- Procesado: GLB empaquetado + texturas embebidas 512 px + gltf-transform weld/simplify 4.5.1
- SHA256: 7c9ee252ff96347623c6e5fceb6fcebd08c5b017da3470ad07f2e7be90394bd4

- File: assets/arms/fp_arms.glb
- ID: FP arms (DJMaasen) — brazos en primera persona (ORDEN 0.7 punto 2)
- Page (canonico): https://sketchfab.com/3d-models/fp-arms-06ee1407117d4e5ab343becb4ee44bb6
- Autor: DJMaasen (usuario Sketchfab bumstrum; displayName confirmado por la API)
- License: CC-BY 4.0 — http://creativecommons.org/licenses/by/4.0/
  (ATRIBUCION OBLIGATORIA: acreditado en la pantalla de CRÉDITOS del juego
  con nombre del autor, licencia y URL)
- URL de descarga CI (espejo publico; la API de Sketchfab exige sesion de
  usuario): https://raw.githubusercontent.com/SimusDev/Multiplayer-Test-Fixed/main/Games/source_game/player/hands/fp_arms.glb
- SHA256 del ORIGINAL del espejo (verificado en cada build ANTES de procesar):
  c6d49dff33cc3be9bcd073e7e6dfb02345fb301c3df2f220b646a50d4ee3a97c
- Triangles: 9860 (idénticos al original; SIN simplify)
- Bones: 60 (rig completo conservado; animaciones: 0, procedurales en el juego)
- Materials: 1 material PBR con 3 texturas (basecolor/normal/ORM 4K -> webp 1024)
- Procesado: gltf-transform 4.5.1 FIJADO: weld -> prune -> resize 1024 -> webp
- SHA256 (del archivo procesado que usa el juego): 86bb3d7329d4c0db1455d20f2d35cb4fd719dd7a68cd7f2ce79a249d3913e6fa

- File: assets/audio/walk_step.ogg
- ID: walk_step
- Source: https://opengameart.org/content/footsteps-0
- URL: https://opengameart.org/sites/default/files/01-footstep.ogg
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ OpenGameArt 'Footsteps' de GboxMikeFozzy (https://opengameart.org/content/footsteps-0)
- Format: Ogg Vorbis mono 48 kHz, 0.154 s
- Procesado: descarga verbatim sin conversion
- SHA256: 33c9bef5e8aeb1069455699a34a0c5e1ef1787fd3f61594b0859d7e6bb9f9dec

- File: assets/audio/run_step.ogg
- ID: run_step
- Source: https://opengameart.org/content/footsteps-0
- URL: https://opengameart.org/sites/default/files/03-footstep.ogg
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ OpenGameArt 'Footsteps' de GboxMikeFozzy (https://opengameart.org/content/footsteps-0)
- Format: Ogg Vorbis mono 48 kHz, 0.317 s
- Procesado: descarga verbatim sin conversion
- SHA256: 9817cc93897ed1de5da87675b26be4196bfda3daa6f1de9dc4398a68d250cdb9

- File: assets/audio/swim_loop.ogg
- ID: swim_loop
- Source: https://opengameart.org/content/40-cc0-water-splash-slime-sfx
- URL: https://opengameart.org/sites/default/files/water-splash-slime-sfx.zip
- License: CC0 1.0 Universal — https://creativecommons.org/publicdomain/zero/1.0/ OpenGameArt '40 CC0 water / splash / slime SFX' (https://opengameart.org/content/40-cc0-water-splash-slime-sfx)
- Format: Ogg Vorbis loop de agua, extraido verbatim del ZIP oficial
- Procesado: descarga verbatim sin conversion
- SHA256: 11ebdc63e0178f4de48167570e51a60a9ce968451ce60ff49a3c1faceabf1e0b
## Interfaz propia — identidad del juego (versionada, punto 1)

Icono y splash propios del repositorio (sin logo de Godot). Generados con PIL
para este proyecto; el workflow los verifica (existencia + SHA256) en cada build.

- File: assets/ui/icon.png
- ID: ui-icon-512
- License: arte propio del repositorio (Valle Abierto), sin terceros
- Dimensions: 512x512
- SHA256: e09a0b6f30537642fda860073db31d46663d546aadb8677b1c67e7adbfe51e51

- File: assets/ui/splash.png
- ID: ui-splash-1920
- License: arte propio del repositorio (Valle Abierto), sin terceros
- Dimensions: 1920x1080
- SHA256: 0cb444e54f3b60e076ea670819dda12878f6ada2ebfe8bc78227822375358882

- File: assets/ui/icon_192.png
- ID: ui-icon-192 (launcher_icons/main_192x192)
- License: arte propio del repositorio (Valle Abierto), sin terceros
- Dimensions: 192x192
- SHA256: 7f51ed1e2a867817cc16e3a5fa0917705a9e54faaec55a809285cac0c3a74862

- File: assets/ui/icon_432.png
- ID: ui-icon-432 (launcher_icons/adaptive_fore_432x432)
- License: arte propio del repositorio (Valle Abierto), sin terceros
- Dimensions: 432x432
- SHA256: b9247c1a8629351290307d358ce741e992fa4e122fd714343e3e8ced5a159794

- File: assets/ui/icon_back_432.png
- ID: ui-icon-back-432 (launcher_icons/adaptive_back_432x432)
- License: arte propio del repositorio (Valle Abierto), sin terceros
- Dimensions: 432x432
- SHA256: dc984fdc120496c82684714eefe19d2aca851cbafea6399baefdcb7f685a26ee

