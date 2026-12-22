# Unbound Playhouse — Blender vehicle pipeline

## Two automated stages

1. Blender Vehicle Design and QA installs Blender on an Ubuntu GitHub Actions runner, creates five original procedural vehicles, assigns Principled PBR materials, renders a contact sheet, exports a source GLB and saves the editable Blender project.
2. Vehicle Quality Tiers starts only if stage 1 succeeds. It downloads the approved source and exports:
   - unbound_vehicles_HIGH.glb: full source geometry and material detail.
   - unbound_vehicles_MID.glb: conservative 22% mesh reduction on dense meshes; paint and PBR values remain unchanged.

## Original paint palette

| Vehicle | Paint | Hex |
|---|---|---|
| AURORA 4X4 | Expedition olive | #66734B |
| VANTA GT | Racing red | #D62E2E |
| ROVER PICKUP | Utility blue | #2568A8 |
| TITAN CARGO | Warm ivory | #D7D4C8 |
| EMBER BUGGY | Amber yellow | #F2A51A |

## Quality gates

- Compare Principled BSDF Base Color, Metallic and Roughness against the palette manifest.
- Reject missing materials, missing Principled shaders, empty meshes and color mismatches.
- Record mesh/triangle counts and UV warnings in qa_report.json.
- Save vehicles_contact_sheet.png for visual inspection.
- Validate both GLB containers before artifact upload.

The automated color gate checks exact shader input values in linear RGB, not screenshot pixels. Perceived color also depends on lighting, exposure, color management and display calibration; the contact sheet is included for human visual review. The MID tier preserves paint and shader parameters, but reduced geometry can cause minor silhouette differences.


Build compatibility: the runner currently installs Blender 4.0.x from Ubuntu 24.04 and uses its supported Eevee renderer.

Runtime dependency note: Blender's headless render requires the EGL/OpenGL runtime libraries installed by vehicles-build.yml.
