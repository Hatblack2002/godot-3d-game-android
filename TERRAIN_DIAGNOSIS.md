# Terrain rendering diagnosis — Phase 2

## Root cause established by the culling A/B capture

The previous indexed grid used a triangle winding that the active Godot renderer treated as back-facing for the camera's view. With the normal back-face culling path, most of the terrain was discarded and only narrow slope edges remained visible. Build 26 used the same indexed geometry with culling disabled and the 120 m × 120 m terrain became a continuous visible surface; this A/B capture confirms face winding/culling, not fog or missing texture downloads, was the visibility failure.

The mesh is now explicitly wound upward and uses shared indexed vertices with finite-difference normals. Back-face culling is restored and must pass a fresh screenshot before phase 2 is accepted.

## Mobile material budget

- Three ambientCG 1K materials: Grass001, Ground048 and Rock063.
- Color and packed ORM maps per material.
- ORM channels: R = roughness, G = ambient occlusion, B = 255.
- Planar projection is the default. Only steep rock surfaces use triplanar projection.
- No second distance color scale; no normal-map texture reads in this mobile shader.
- Static shader texture() call sites are capped at 12. The current branch has 9 textual texture() call sites in the shader source. Runtime worst case is 10 reads per pixel: four planar reads for grass/soil Color and ORM, plus six triplanar reads for steep-slope rock. The rock planar pair is skipped in that branch.

## Performance measurement

xvfb/llvmpipe runs on CPU and its FPS is not representative of Android GPU performance. CI captures and validates the image and enforces the shader texture-read budget only. Real FPS is measured on the target phone by the user.

## Acceptance gate

Do not accept phase 2 or distribute an APK until the fresh capture shows continuous ground with visible grass, soil and rock blending. CI does not claim a mobile FPS result.
