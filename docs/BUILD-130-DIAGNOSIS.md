# Diagnóstico y corrección — Build 130

Fecha: 2026-12-17  
Proyecto: `Hatblack2002/godot-3d-game-android`  
Build: 130  
Commit examinado: `f08ce1e822b960888b7356ac39746de33e732c77`  
Workflow: `Godot Cloud Workshop and Android APK`  
Run: https://github.com/Hatblack2002/godot-3d-game-android/actions/runs/50145262830

## 1. Síntoma comprobado

El build 130 terminó en fallo durante el paso **Capture main scene with xvfb and software rendering**. Los pasos anteriores de descarga/verificación de assets, importación Godot 4.8 y validación headless de assets, geometría, escala, movimiento y colisiones finalizaron correctamente.

La exportación Android se omitió porque la validación de capturas devolvió código 1. No hubo APK de build 130.

## 2. Prueba que identifica el defecto

El artefacto `screenshots-build-130` fue descargado e inspeccionado. En `artifacts/diagnostic-aerial.png` se observa una cobertura casi completa de hierba verde; hay arena alrededor del agua, pero prácticamente no aparecen claros de tierra marrón ni roca gris.

Salida de `tests/validate_capture_quality.py`:

- Verde: **94.3%**
- Tierra: **0.0%**
- Gris: **1.3%**
- Neón: **0.0%**
- Requisito: verde >= 8%, tierra >= 5%, gris >= 5%, neón <= 2%.

La condición fallida fue: solo 1 de 3 clases de material alcanza su mínimo. El resto de las comprobaciones visuales mostradas en ese resumen (neón, banda gris, horizonte y par de viento) estaban en VERDE.

## 3. Causa técnica localizada

En `scripts/terrain_splat.gdshader`, la mezcla de tierra dependía de umbrales altos:

- `soil_core = smoothstep(0.55, 0.73, organic_patch)`
- `soil_w = smoothstep(0.54, 0.78, macro) * 0.65`
- La contribución se reducía además por `meadow * 0.78`.

En la captura real, esas condiciones no generaron una superficie de tierra suficiente en el terreno suave. La imagen y la métrica confirman el resultado; el vínculo con los umbrales del shader se identifica al comparar la lógica de mezcla con esa evidencia.

No se cambió el material fotográfico, el sistema de malla, el ruido, los assets, el terreno, el agua ni el presupuesto de muestreo.

## 4. Corrección candidata aplicada

En la rama `fix/build-130-terrain-soil-and-copilot-guidance` se ajustó únicamente la máscara de tierra del shader:

- Umbral de `soil_core`: 0.55–0.73 → 0.45–0.65.
- Umbral macro: 0.54–0.78 → 0.43–0.68.
- Peso máximo macro: 0.65 → 0.72.
- Se incorporó una contribución de `soil_core * 0.48` para que los claros orgánicos no desaparezcan.
- Reducción de pradera: 0.78 → 0.55.
- Peso del anillo de ladera: 0.80 → 0.90.

No se añadió ningún sampler ni llamada `texture()`; el límite declarado de 12 lecturas por píxel no aumenta.

Commit de la corrección candidata: `bed086b67b8ae63e06d029080fdf9db5f1beb191`.

## 5. Cómo verificar la corrección

1. Ejecutar el workflow completo con esta rama/cambio integrado.
2. Confirmar que Godot importa el proyecto sin errores.
3. Confirmar que `tests/validate_capture_quality.py` detecta verde >= 8%, tierra >= 5%, gris >= 5% y neón <= 2% en `diagnostic-aerial.png`.
4. Abrir `diagnostic-aerial.png` y `closeup-main-scene.png`: la tierra debe verse como claros marrones orgánicos, no como una franja uniforme ni como arena de playa.
5. Confirmar que las demás puertas visuales continúan en VERDE y que el shader sigue dentro de 12 lecturas por píxel.
6. Solo entonces considerar validado este arreglo. La prueba de FPS y controles en Android físico continúa siendo responsabilidad de la prueba en el teléfono.

## 6. Estado honesto

- Diagnóstico del fallo de build 130: **VERDE** (log y captura examinados).
- Cambio del shader: **IMPLEMENTADO, PENDIENTE DE CI**.
- Mejora visual de tierra: **PENDIENTE DE INSPECCIÓN DEL NUEVO ARTIFACT**.
- APK Android: **PENDIENTE**.
- Rendimiento y controles en teléfono: **PENDIENTE**.

No declarar Build 130 corregido ni Fase 2 cerrada hasta completar las verificaciones anteriores.
