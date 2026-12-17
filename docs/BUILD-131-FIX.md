# Build 131 — correcciones de suelo y viento

## Evidencia de partida
Run: 50156435909 (build 131). El validador registró verde 77.4%, tierra 1.9%, gris 10.9%, neón 0.0%. La prueba del par de viento registró crown=1.17 y trunk=1.92. No se generó APK porque fallaron las puertas de validación.

## Cambios
1. `scripts/terrain_splat.gdshader`: la máscara de tierra ahora usa `organic_patch` como señal primaria de claros, baja sus umbrales y reduce la supresión por pradera. Reutiliza `macro` y `detail_raw`; no agrega lecturas de textura.
2. `scripts/vegetation_field.gd`: sube `WIND_STRENGTH` de 0.10 a 0.16. La deformación sigue asignada exclusivamente a superficies de follaje; los materiales de tronco no reciben el shader de viento.
3. `tests/validate_capture_quality.py`: el rectángulo anterior para medir el tronco abarcaba 30% del ancho e incluía la sombra proyectada de la copa. Se estrecha al tronco central visible para evitar confundir el movimiento de la sombra con deformación del tronco.

## Verificación pendiente
La corrección no se considera aprobada hasta que Actions vuelva a ejecutar Godot 4.8, capture `diagnostic-aerial.png`, `wind_t0.png` y `wind_t1.png`, y pase todas las validaciones. Criterios: tierra >=5%, verde >=8%, gris >=5%, neón <=2%, copa con movimiento medible y tronco dentro de tolerancia. El APK solo se considera generado si el job exporta y publica el artefacto.

## Restricciones preservadas
No se cambió la arquitectura del mundo, los assets, las escenas, los controles ni las colisiones. No se añadió ninguna lectura de textura al shader del terreno. No se afirma que el APK o el rendimiento en teléfono estén verificados.
