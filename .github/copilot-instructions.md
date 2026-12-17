# Copilot instructions — Godot 3D Android

## Project ownership and authority
- The repository owner is the director. Treat `PLAN.md` as the source of truth for scope, priorities, technical decisions, and acceptance criteria.
- This is an existing project with an established history. Do not rebuild it, replace its architecture, rename systems, or remove features to make a task easier.
- Before editing, inspect the latest commits, the relevant existing implementation, `TERRAIN_DIAGNOSIS.md`, `ASSETS_MANIFEST.md`, and the latest GitHub Actions run/report.
- Preserve work already delivered by previous agents. Make the smallest targeted change that addresses evidence from the current failing run.

## Engine and platform
- Godot 4.8; Android ARM64 is the target. Keep mobile GPU, RAM, storage, and APK size constraints in view.
- The real Godot scene and runtime are authoritative. Do not substitute mockups, static images, disconnected demo scenes, or fake progress.
- Keep the shader budget at no more than 12 texture reads per pixel in the worst executable path. Do not add samplers or texture reads without recalculating the full budget.
- Preserve existing asset licenses, exact source URLs, and SHA256 verification in `ASSETS_MANIFEST.md`. Do not replace real assets with primitives or procedural placeholders unless the owner explicitly orders it.
- Never put API keys, PATs, passwords, signing keys, or other credentials in the repository or the `token` marker file. Use GitHub Secrets.

## Change and validation discipline
1. Identify the failing assertion from the actual workflow log and inspect the corresponding artifact image/log before changing code.
2. Explain the causal chain in the relevant diagnosis document. Distinguish confirmed facts from hypotheses.
3. Change only the files required for the defect. Do not make unrelated refactors or broad formatting changes.
4. Run the relevant automated tests and the complete GitHub Actions workflow. Read the full failing job log and inspect the screenshots, not only the green/red summary.
5. A successful CI build does not prove Android FPS, touch behavior, sound audibility, or visual quality on a physical phone. Mark device-only checks PENDIENTE until the owner confirms them.
6. Report each check as VERDE, ROJO, or PENDIENTE with evidence. Never claim a test passed without its log/artifact.
7. Keep the project owner's reporting headings from `PLAN.md`: Hecho; Defectos que reconozco; Pruebas (verde o rojo); APK (build y tamaño); Qué debo mirar en el teléfono; Siguiente paso.

## Current known issue
- Build 130 (commit `f08ce1e822b960888b7356ac39746de33e732c77`) failed in the visual capture stage, not in Godot import, asset integrity, geometry, movement, or collision tests.
- The failing visual gate was `diagnostic-aerial.png`: material classifier measured green 94.3%, soil 0.0%, gray 1.3%; required green >= 8%, soil >= 5%, gray >= 5%.
- The image showed broad green coverage and shoreline sand but no meaningful brown soil patches. The prior shader used restrictive soil thresholds (organic patch 0.55–0.73 and macro 0.54–0.78).
- A targeted threshold adjustment was committed on branch `fix/build-130-terrain-soil-and-copilot-guidance`. It is a candidate fix, NOT verified until Actions reruns and the artifact is inspected. See `docs/BUILD-130-DIAGNOSIS.md`.
