# PLAN — Godot 3D Android

## 1. Objetivo del proyecto

Crear un videojuego 3D para Android con calidad visual de juego comercial móvil, controles táctiles y rendimiento estable en teléfonos de gama media (referencia: dispositivos con 2–3 GB de RAM). Godot es el motor real de ejecución, renderizado y validación. No sustituir el juego por mockups, imágenes estáticas ni escenas de demostración desconectadas.

**Estado de entrega:** Fase 2 sigue abierta. No declarar la fase terminada ni considerar un APK aprobado hasta revisar visualmente una captura válida y confirmar los criterios de esta fase. El FPS real debe medirse en el teléfono; xvfb/llvmpipe es renderizado por CPU y no sirve como medición del rendimiento Android.

## 2. Reglas de trabajo para el siguiente agente

1. Trabajar sobre `main` y revisar primero el estado real del repositorio, los últimos commits, ejecuciones de Actions, logs y artifacts. No confiar en reportes conversacionales sin verificarlos.
2. No afirmar que una prueba pasó si no hay log/evidencia que lo demuestre. Distinguir validación automática, inspección visual y prueba en dispositivo.
3. Después de cada cambio: commit, esperar Actions, leer logs completos del job fallido y repetir con una corrección concreta. Evitar commits especulativos en cadena.
4. No avanzar de fase ni entregar APK al usuario hasta cumplir los criterios de aceptación de la Fase 2.
5. Reportar siempre con estos encabezados y sin celdas de estado vacías:
   - **Hecho**
   - **Defectos que reconozco**
   - **Pruebas (verde o rojo)**
   - **APK (build y tamaño)**
   - **Qué debo mirar en el teléfono**
   - **Siguiente paso**
6. Marcar cada prueba explícitamente como VERDE, ROJO o PENDIENTE. Nunca presentar un build exitoso como prueba visual o de rendimiento real sin evidencia correspondiente.
7. El usuario trabaja principalmente desde Android; evitar instrucciones que dependan de usar una terminal local.

## 3. Requisitos visuales permanentes

- Juego y exportación Android en horizontal, relación 16:9.
- Terreno 3D continuo y cercano, ocupando la mayor parte del encuadre; horizonte visible.
- Tres materiales fotográficos reales reconocibles y mezclados naturalmente: hierba, tierra y roca.
- Sin franjas finas de textura, superficies desaparecidas, fondo verde plano, costuras evidentes ni niebla que oculte el suelo.
- Cielo claro, luz solar direccional, sombras y ambiente legible.
- Vegetación y rocas deben usar mallas reales cuando se llegue a esa fase; no sustituirlas por sprites planos.
- Calidad móvil realista, sin exigir coste de PC de alta gama.

## 4. Fase 1 — Base Android (cerrada)

El usuario confirmó que el build 9 funcionó en su teléfono. No volver a pedir confirmación de esta fase.

## 5. Fase 2 — Terreno fotográfico (ABIERTA; prioridad actual)

### Materiales y texturas
- Usar assets reales de ambientCG con licencia CC0, descargados durante Actions.
- Sets originales: Grass001, Ground048 y Rock063.
- Para móvil, usar variantes 1K.
- Mapas de color y ORM empaquetado. Convención ORM: R = roughness, G = ambient occlusion (documentar cualquier convención diferente).
- Guardar assets en `assets/ambientcg/`.
- `ASSETS_MANIFEST.md` debe indicar ID, URLs exactas, licencia, dimensiones y SHA256 de cada archivo.
- La prueba automática debe comprobar existencia, dimensiones esperadas, hashes y mapas requeridos.
- No usar NoiseTexture2D, ImageTexture generadas, ruido procedural ni colores planos como sustitutos de los materiales fotográficos.

### Malla
- Diagnosticar y mantener winding coherente con el convenio de caras frontales de Godot.
- Mantener culling normal/restaurado; no dejarlo desactivado como solución permanente.
- Construir malla indexada coherente: vértices compartidos, índices correctos y normales calculadas explícitamente.
- No usar `generate_tangents()` ni inventar UVs como parche. El shader triplanar no depende de UV convencionales.
- Registrar en logs número de vértices, índices, triángulos y dimensiones de la cuadrícula.
- Verificar orientación de triángulos con una prueba geométrica que calcule el producto cruzado y compruebe normales hacia arriba donde corresponda.

### Shader y presupuesto móvil
- Máximo absoluto: 12 lecturas de textura por píxel en el peor camino de ejecución.
- Roughness y AO deben compartir una textura ORM.
- Proyección plana por defecto; usar triplanar solo en pendientes pronunciadas.
- Eliminar la segunda escala de color en distancia.
- La prueba automática debe analizar el shader y fallar si excede el presupuesto, contando también el coste de las funciones de muestreo y las ramas que puedan ejecutarse.
- Revisar el coste real: número de muestreos, texturas cargadas, resolución y memoria aproximada. No confundir número de llamadas escritas con lecturas efectivas por píxel.

### Captura y validación visual
- Captura xvfb en horizontal 16:9.
- La captura debe rechazar más del 60 % de píxeles que correspondan al color de fondo/cielo/niebla. Mejorar la prueba para segmentar el terreno y no confundir cielo legítimo con fondo vacío.
- Comprobar que el terreno ocupa la mayor parte del encuadre, que hay continuidad y que se distinguen hierba, tierra y roca.
- Comprobar brillo, horizonte y ausencia de errores de Godot.
- xvfb/llvmpipe se usa solo para validar que la escena renderiza y para capturas; sus FPS no representan el teléfono.

### Cámara y niebla
- Cámara cercana, encuadre del terreno completo y horizonte visible.
- Niebla activada de forma controlada; no debe lavar ni esconder el suelo.
- Culling activo en la configuración final.

### Rendimiento
- Actions no debe imponer una barrera de 30 FPS basada en xvfb.
- El usuario medirá FPS reales en Android. Solicitar/recibir esa medición cuando exista un APK candidato que haya pasado las pruebas visuales.
- No declarar rendimiento móvil aprobado sin medición real.

### Vegetación (integrada por orden del propietario, antes en Fase 4)

Orden del propietario tras el build #43: la siguiente captura debe mostrar árboles,
vegetación y flores colocados con un plugin de Godot.

- **Plugin elegido: ProtonScatter 4.2.0 (HungryProton, licencia MIT).** Revisión de
  candidatos: Godot-Biomes (wojtekpil) es Godot 3 (`tool`, `export (X)`) y no
  compatible con 4.8; ProtonScatter es Godot 4, soporta generación en runtime
  (`enable_updates_in_game`, `force_rebuild_on_load`), instancia con MultiMesh y
  proyecta al terreno por física (`Project On Colliders`) con filtro de pendiente
  (`max_slope`), que es lo que exige un mapa infinito por parámetros.
- Vendido en `addons/proton_scatter` (sin demos ni tests, 1.7 MB) y habilitado en
  `project.godot`.
- Integración runtime: `scripts/vegetation_field.gd` construye 8 nodos ProtonScatter
  (pino, frondoso, arbusto, flores blanca/amarilla/roja, mata de hierba, roca) con
  pila `Create Inside (Random) -> Project On Colliders (ray_length 45, max_slope
  por tipo) -> Randomize Transforms (giro Y 360°, escala ±)`. Semillas fijas:
  colocación determinista y reproducible en CI.
- El terreno expone `StaticBody3D` con trimesh (`create_trimesh_shape`) para que la
  proyección por raycasts funcione (el plugin ignora MeshInstance3D sin colisión).
- Prototipos: `scripts/vegetation_prototypes.gd`, mallas procedurales propias de
  baja poligonización (pino ~78 tris, frondoso ~228, arbusto ~128, flor ~30, mata
  ~24, roca ~70). Sin descargas externas: cero riesgo de licencia o red.
- Presupuesto: ~2.100 instancias, ~150 mil triángulos, 1 MultiMesh por campo
  (`use_chunks = false`); flores y matas sin sombras para móvil.
- Puertas nuevas: `tests/validate_vegetation.py` (plugin vendido/habilitado,
  integración física, VEGETATION_STATS con mínimos por campo, captura publicada)
  y captura dedicada `vegetation-main-scene.png` como artefacto de Actions.

### Parámetros de iluminación y niebla (investigación documentada)

Aplicados tras el diagnóstico del amarillo limón del build #43 (píxeles de cumbre
con RGB medio 197,201,105 = hierba oliva sobreexpuesta):

- **Sol:** `light_energy` 1.45 -> **1.05**. La luz direccional de exteriores en
  Godot 4 funciona alrededor de 1.0 con tonemap Filmic (documentación
  "Environment and post-processing": docs.godotengine.org; tutoriales
  "Realistic lighting in Godot 4", forum.godotengine.org).
- **Exposición:** `tonemap_exposure` 1.15 -> **1.0** con `TONE_MAPPER_FILMIC`.
  El doble sobredimensionado (1.45 x 1.15 = 1.67x) empujaba el albedo olivo a
  amarillo saturado antes de recortar.
- **Albedo sin corrección:** el shader aplica ahora `grade()` por material:
  desaturación (hierba 0.80, tierra 0.78, roca 0.45) más tintes de corrección
  de matiz; la roca queda gris neutra como pide el propietario.
- **Niebla que funde el borde:** `fog_light_color` igual al color del horizonte
  del cielo, `fog_density` 0.0012 -> 0.006, `fog_sky_affect` 0.08 -> 0.55 y
  `ground_horizon_color` acercado al color de niebla (propuesta issue godotengine
  #999 "Allow using the sky background as fog color" y docs: mezclar niebla con
  el cielo para evitar la línea del horizonte). El terreno pasa de 120 m a
  400 m para que el borde quede a >= 126 m de la cámara.

### Criterio para cerrar Fase 2
Todas las condiciones siguientes:
1. Captura inspeccionada: suelo continuo y cercano.
2. Hierba, tierra y roca fotográficas claramente mezcladas.
3. Culling y niebla activos, horizonte visible.
4. Captura horizontal válida y prueba de fondo inferior o igual al 60 %.
5. Shader con máximo de 12 lecturas por píxel y mapas 1K/ORM validados.
6. Colores naturales: sin amarillo limón (clase NEON <= 2 % en la prueba) en
   cumbres y laderas; roca desaturada.
7. Sin estiramiento ni zigzag en pendientes; detalle a dos escalas visible.
8. Borde del mundo fundido con la niebla hasta el horizonte.
9. Vegetación visible en la captura dedicada (árboles, arbustos, flores, rocas)
   colocada con ProtonScatter y validada por `validate_vegetation.py`.
10. El usuario instala el APK candidato y confirma que el terreno se ve
    correctamente; FPS real medido por el usuario y no inferior a 30.
Hasta entonces, no avanzar a Fase 3.

## 6. Fases posteriores (no iniciar antes de cerrar Fase 2)

- **Fase 3:** personaje humanoide, movimiento y cámara táctil; controles móviles de rotación, zoom y desplazamiento.
- **Fase 4:** ~~vegetación y rocas con mallas reales~~ ADELANTADA a Fase 2 por orden del propietario (ProtonScatter); queda pendiente aquí solo el refinado de mallas/sombras si el propietario lo pide.
- **Fase 5:** iluminación cinematográfica y ciclo día/noche.
- **Fase 6:** optimización general para 30 FPS en Android medio y tamaño objetivo <=500 MB.
- **Fase 7:** expansión del mapa, biomas y streaming por chunks.

## 7. Estado verificado al crear este plan

- Repositorio: `Hatblack2002/godot-3d-game-android`.
- Rama: `main`.
- HEAD: `74f69233c9fa09fe62b6bab5e1f4c6fea231afcb` — commit “Correct terrain triangle winding for Godot back-face culling”.
- Godot configurado en workflow: 4.8 estable.
- Archivo principal de malla: `scripts/terrain_world.gd`.
- Shader: `scripts/terrain_splat.gdshader`.
- Workflow: `.github/workflows/android-apk.yml`.
- Validador de assets: `tests/validate_assets.py`.
- Captura: `tests/capture_scene.gd` y `tests/validate_capture.py`.
- Malla declarada por el script actual: GRID=96; 97×97 = 9.409 vértices; 96×96×2 = 18.432 triángulos; 55.296 índices.
- El shader actual declara seis samplers (Color y ORM para tres materiales). Tiene muestreo plano para hierba/suelo y muestreo triplanar condicional para roca en pendientes; revisar el peor caso real, no asumir que el comentario de 10 lecturas es prueba suficiente.
- El shader actual declara `render_mode cull_back`; confirmar visualmente que el winding corregido funciona.
- El script actual vuelve a activar niebla con densidad 0.0012; confirmar visualmente que no oculta el terreno.
- Última ejecución consultada: build #37, run ID `49605046884`, commit HEAD, conclusión Actions = success.
- Artifacts reportados por GitHub para build #37:
  - `android-3d-game-build-37`, ZIP artifact 37.349.876 bytes (esto es tamaño del archivo comprimido del artifact, no tamaño verificado del APK interno).
  - `main-scene-screenshot-37`, ZIP artifact 1.959.411 bytes.
- Importante: el éxito de Actions solo acredita que el workflow terminó correctamente. En el momento de escribir este plan, la captura del build #37 y el APK interno todavía requieren descarga e inspección directa. No declarar Fase 2 aprobada ni afirmar que la captura es visualmente buena hasta inspeccionarla.
- Ejecuciones previas fallidas incluyeron problemas de tipado GDScript, validación visual del terreno y el error de medición FPS de llvmpipe. Revisar logs actuales antes de repetir diagnósticos históricos.

## 8. Archivo `token`

Existe un archivo vacío `token` como marcador solicitado por el propietario. **No guardar ni commitear tokens, claves API, PAT, contraseñas ni credenciales en este archivo.** Para Actions, usar GitHub Secrets; para desarrollo local, variables de entorno o un gestor seguro. Si el nuevo agente necesita una credencial, debe pedir al propietario que la configure de forma segura, nunca que la pegue en el repositorio.
