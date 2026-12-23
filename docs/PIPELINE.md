# Asset production pipeline

1. Preserve the source model and record its origin.
2. Inspect meshes, transforms, normals, topology and existing materials.
3. Separate semantic components (body, glass, tires, lights, chassis, trim, etc.).
4. Create or repair UVs and check for stretching and overlaps.
5. Build physically based materials with meaningful Base Color, Normal, Roughness, Metallic and AO maps as applicable.
6. Pack image textures into the exported GLB unless there is a documented reason not to.
7. Export GLB and run the automated validator.
8. Inspect the result in a real-time viewer. Automation passing does not prove visual quality.
9. Record provenance and license information for any external resource.

## Naming

Use descriptive lowercase snake_case names for files and semantic names for objects and materials. Keep source files separate from final exports.

## Deliverable layout

For each asset, prefer:
- `source/` — editable source files.
- `textures/` — source texture maps.
- `export/` — validated delivery files.
- `README.md` — scale, units, origin, dependencies, license and known limitations.
