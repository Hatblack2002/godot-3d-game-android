# Set Texture — PBR production standard

## Required delivery
- Editable source project (.blend) when generated in Blender.
- Runtime export (.glb) with embedded image textures.
- Separate materials for visually distinct components: body, glass, rubber, metal, fabric, lights and similar parts.
- Valid UVs on every mesh that uses image textures.
- Texture maps appropriate to the surface: Base Color, Tangent-space Normal, Roughness, Metallic and Ambient Occlusion where relevant.
- Mobile target: normally 1K maps; 2K only when justified. Avoid oversized texture sets and excessive material count.

## Material rules
- Use physically meaningful values; do not fake surface detail with a flat white material or imperceptible noise.
- Non-metallic materials should use a zero or near-zero metallic value. A metallic map is not mandatory for a fully dielectric material, but material intent must be documented.
- Glass, emissive lights and transparent materials must be configured intentionally and checked in a viewer.
- Pack images into the final GLB unless an explicitly documented delivery format requires external files.

## Automated audit
GitHub Actions imports each GLB in Blender and checks mesh presence, UV maps, assigned materials, Principled BSDF use, image connections for Base Color and Normal, and texture availability. Roughness and Metallic map omissions are warnings because valid materials may use scalar values.

A green CI result is a structural gate only. It does not prove that the model looks correct. Final acceptance requires visual review of the exported GLB in a real-time viewer and a check of scale, orientation, component separation and visible texture quality.

## Asset provenance
Record source, author, license, original URL, modifications and date in ASSET_CREDITS.md for every third-party resource. Do not include assets with unclear or incompatible rights.
