# godot-3d-game-android
Juego 3D desarrollado en Godot Engine 4.8 para Android.

## Cómo se trabaja en este proyecto

Todo el desarrollo se valida con GitHub Actions (`.github/workflows/android-apk.yml`).
En cada push a `main` el workflow:

1. Descarga los materiales fotográficos ambientCG (CC0, 1K, Color + ORM empacado) y registra SHA256 en `ASSETS_MANIFEST.md`.
2. Importa el proyecto en Godot 4.8 estable.
3. Valida assets, presupuesto de lecturas de textura del shader, geometría de la malla (winding y normales) y la captura 16:9 con segmentación terreno/cielo.
4. Captura dos pantallazos con xvfb: vista principal y primer plano de materiales.
5. Exporta el APK Android ARM64 debug y genera `BUILD_REPORT.md`.

Resultados de cada run, todos accesibles desde el móvil:

- Artifact `android-3d-game-build-N`: el APK.
- Artifact `main-scene-screenshot-N`: capturas + manifiesto de assets.
- Artifact `project-build-report-N`: `BUILD_REPORT.md` (también publicado en el "Summary" del run).

El plan de fases y las reglas de trabajo están en `PLAN.md`. Fase 1 (base Android) cerrada y confirmada en dispositivo; Fase 2 (terreno fotográfico) abierta.

## Seguridad

El archivo `token` es un marcador vacío solicitado por el propietario: nunca guardar ni commitear tokens, PATs ni credenciales en él. Las credenciales para Actions van por GitHub Secrets; para otras necesidades, por canales seguros fuera del repositorio.
