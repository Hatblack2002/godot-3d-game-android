# ambientCG assets

The build downloads these pinned CC0 assets as 2K-JPG archives and writes the SHA256 checksum for every extracted map into this file during CI. The generated manifest is included with the build artifacts.

| Material | ambientCG ID | Page | Direct archive |
|---|---|---|---|
| Grass | Grass001 | https://ambientcg.com/view?id=Grass001 | https://ambientcg.com/get?file=Grass001_2K-JPG.zip |
| Soil / dirt | Ground048 | https://ambientcg.com/view?id=Ground048 | https://ambientcg.com/get?file=Ground048_2K-JPG.zip |
| Rock | Rock063 | https://ambientcg.com/view?id=Rock063 | https://ambientcg.com/get?file=Rock063_2K-JPG.zip |

License for all assets: CC0 1.0 Universal, https://creativecommons.org/publicdomain/zero/1.0/ . No attribution required. CI records the exact SHA256 for Color, NormalGL, Roughness and AmbientOcclusion maps after extraction and verifies each image is ambientCG 2K-JPG: longest edge 2048 px and shortest edge at least 1024 px. Aspect ratios are preserved (for example, Rock063 is 2048×1024), not forcibly stretched into squares.
