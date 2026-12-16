# ambientCG mobile texture manifest

All source materials are ambientCG CC0 1.0 Universal: https://creativecommons.org/publicdomain/zero/1.0/

CI downloads 1K-JPG archives for Grass001, Ground048 and Rock063. It retains Color and packed ORM maps. ORM channels: R=Roughness, G=Ambient Occlusion, B=255. CI writes exact dimensions and SHA256 for every final map.

| Material | ID | Page | Direct 1K ZIP |
|---|---|---|---|
| Grass | Grass001 | https://ambientcg.com/view?id=Grass001 | https://ambientcg.com/get?file=Grass001_1K-JPG.zip |
| Soil | Ground048 | https://ambientcg.com/view?id=Ground048 | https://ambientcg.com/get?file=Ground048_1K-JPG.zip |
| Rock | Rock063 | https://ambientcg.com/view?id=Rock063 | https://ambientcg.com/get?file=Rock063_1K-JPG.zip |

Shader budget: 12 static texture() call sites maximum. Planar Color/ORM sampling is used by default; only steep rock surfaces use triplanar projection. No distance second-scale sampling. Runtime worst case is 10 reads per pixel.

## Vegetación y personaje GLB (descarga CI — orden técnica del propietario)

GLB reales descargados en cada build de Actions (sin primitivas). Superficies renombradas a trunk*/foliage* para el viento por copa; mapa ARM reempaquetado a la convención del PLAN (R=roughness, G=AO).

| ID | Tipo | URL exacta | Licencia | Triángulos | Materiales | SHA256 | Archivo |
| --- | --- | --- | --- | --- | --- | --- | --- |
| island_tree_01 | tree | https://api.polyhaven.com/files/island_tree_01 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 5696 | trunk, foliage, trunk_2 | fc628995e05995cf5d3b5008bcf40225da1fc4e96a682af0fee95db599fa9939 | assets/vegetation/tree_a.glb |
| island_tree_02 | tree | https://api.polyhaven.com/files/island_tree_02 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 5611 | trunk, foliage, trunk_2 | c8db3aba8cd5d01cce5737b3790e865544f6186ba0c7f3344173371015864a05 | assets/vegetation/tree_b.glb |
| shrub_03 | shrub | https://api.polyhaven.com/files/shrub_03 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 1892 | foliage | 59d3801216fd95c5e67c3eab2c4798de3bde6c084ca9ff5b0e131eef1834b72d | assets/vegetation/shrub_a.glb |
| weed_plant_02 | shrub | https://api.polyhaven.com/files/weed_plant_02 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 1893 | foliage | c61f9623ac6a0b3d0dc36498c4d87a0e23232c567d2788b9b4733590282673a3 | assets/vegetation/shrub_b.glb |
| rock_07 | rock | https://api.polyhaven.com/files/rock_07 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 1420 | rock | 7987678824ae1be7c7ea9a9ef0acdf38c51a08c527b2eccdff8e116ce8ca26b2 | assets/vegetation/rock_a.glb |
| rock_09 | rock | https://api.polyhaven.com/files/rock_09 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 1422 | rock | a85fd9e76ea484519e2afda22491937fe53f85c140a89de0c79c9a0894d07200 | assets/vegetation/rock_b.glb |
| namaqualand_boulder_02 | rock | https://api.polyhaven.com/files/namaqualand_boulder_02 | CC0 1.0 Universal — https://creativecommons.org/publicdomain | 1425 | rock | 50cf2c8d0225823f7a1300fc0fe11abe898c5546f18593ef82348de842a8e82d | assets/vegetation/rock_c.glb |
| CesiumMan | character | https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/CesiumMan/glTF-Binary/CesiumMan.glb | CC-BY 4.0 — https://creativecommons.org/licenses/by/4.0/ Att | 4672 | Cesium_Man-effect | b7001eaeea8254bd44773bcd247e78696d94169388fbb2a1800fc69434e777d9 | assets/character/character.glb |

Presupuestos: árbol <= 6000 tris, arbusto <= 2000 tris, roca <= 1500 tris (simplificados con gltf-transform simplify cuando la fuente los excede).

