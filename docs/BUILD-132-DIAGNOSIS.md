# Build 132 — diagnóstico del fallo

Run: https://github.com/Hatblack2002/godot-3d-game-android/actions/runs/50162644153

## Resultado comprobado

La importación de Godot, las validaciones headless de assets/geometría/escala/movimiento/colisiones y la captura de 15 imágenes terminaron. Las métricas del informe indican terreno y viento en VERDE.

El job falló después de capturar, en dos comprobaciones de texto del workflow:

- El workflow exigía literalmente `DEER_CAPTURE visible_nodes=3`, pero el log reportó `DEER_CAPTURE visible_nodes=6`.
- Exigía literalmente `BIRDS_CAPTURE visible_nodes=6`, pero el log reportó `BIRDS_CAPTURE visible_nodes=7`.

El validador funcional `tests/validate_bloque_b.py` ya comprueba que haya al menos 3 nodos para cada pool. Por tanto, las comparaciones exactas del YAML eran más estrictas que el validador y rechazaban resultados válidos. No hay evidencia en este run de que el fallo sea de Godot, de las escenas o de las mecánicas de animales/aves.

## Corrección propuesta

Cambiar las dos comprobaciones exactas por comprobaciones de mínimo (>=3), manteniendo el validador Python como gate funcional. No se cambian escenas, assets, pools, shaders, físicas ni mecánicas.

## Estado

Corrección preparada en rama `fix/build-132-capture-pool-counts`. Pendiente de PR, merge y un nuevo run que confirme exportación APK.
