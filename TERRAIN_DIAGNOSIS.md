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

## Owner review, build #43: lemon-yellow peaks — corrected diagnosis

The build #43 report wrongly described the peaks as gray rock. The owner rejected the capture: saturated lemon-yellow peaks and slopes. Measured from the actual build #43 capture (artifacts downloaded from Actions):

- Yellow pixels (hue 40-75 deg, saturation > 0.45, value > 0.55): 3.6% of the frame, mean RGB (197, 201, 105) — near-white brightness with red ~ green and half-blue: lemon yellow, not rock gray.
- Hue histogram: 64% of all frame pixels sit in the 30-60 degree (olive/yellow) buckets; only 20.5% are genuinely green.

Root cause chain (all four factors the owner asked to audit):

1. **Grass001 albedo is olive, not lush green** (mean hue ~55-65 deg). It is the dominant texture over gentle slopes and around highland, and dominates the blend even at 25-50% weight because the normalized weights keep grass visible until rock/soil hold >= 75%.
2. **Sun 1.45 (Main.tscn) x exposure 1.15 (environment) = 1.67x overbright** pushed that olive albedo to near-clipping brightness, which reads as saturated lemon yellow after Filmic tonemap.
3. **No albedo correction in the shader**: the sRGB albedo was used raw; nothing desaturated it or steered its hue.
4. Rock063 itself is gray (the rock class signature 4.7-5% matches its expected coverage); the yellow the owner saw at the "peaks" was the grass side of the blend plus the olive mean, not the rock texture.

Fixes applied in the same commit as this diagnosis: sun 1.05, exposure 1.0, per-material `grade()` desaturation+tint in `terrain_splat.gdshader` (grass 0.80 sat with green tint, soil 0.78 warm tint, rock 0.45 neutral gray), plus a NEON pixel-class gate (max 2.0%) in `tests/validate_capture_quality.py` whose tierra signature now requires r-g >= 15 (lemon has r ~ g). Verified: run against the build #43 capture, the new test reports neon = 11.1% in the terrain band and FAILS; tierra without the fix = 0.6%.

## Vegetation and world extent (owner order, build #43 review)

- Vegetation via the ProtonScatter plugin (MIT) in MultiMesh runtime mode; see PLAN.md Fase 2 "Vegetación".
- Terrain extended 120 m -> 400 m and fog re-tuned (density 0.006, fog color == sky horizon, fog_sky_affect 0.55) so the world border melts into the haze instead of showing a hard edge.
