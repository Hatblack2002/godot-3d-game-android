# ambientCG mobile texture manifest

All source materials are ambientCG CC0 1.0 Universal: https://creativecommons.org/publicdomain/zero/1.0/

CI downloads 1K-JPG archives for Grass001, Ground048 and Rock063. It retains Color and packed ORM maps. ORM channels: R=Roughness, G=Ambient Occlusion, B=255. CI writes exact dimensions and SHA256 for every final map.

| Material | ID | Page | Direct 1K ZIP |
|---|---|---|---|
| Grass | Grass001 | https://ambientcg.com/view?id=Grass001 | https://ambientcg.com/get?file=Grass001_1K-JPG.zip |
| Soil | Ground048 | https://ambientcg.com/view?id=Ground048 | https://ambientcg.com/get?file=Ground048_1K-JPG.zip |
| Rock | Rock063 | https://ambientcg.com/view?id=Rock063 | https://ambientcg.com/get?file=Rock063_1K-JPG.zip |

Shader budget: 12 static texture() call sites maximum. Planar Color/ORM sampling is used by default; only steep rock surfaces use triplanar projection. No distance second-scale sampling. Runtime worst case is 10 reads per pixel.
