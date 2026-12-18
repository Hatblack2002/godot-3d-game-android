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

### Vegetación con GLB reales y viento en copas (orden técnica del propietario, build #58+)

Orden técnica tras el build #57: prohibidas las primitivas como árboles, arbustos
y rocas; los prototipos deben ser GLB reales descargados en CI, con viento solo
en la copa, y el personaje humanoide con controles táctiles se adelanta desde la
Fase 3 por orden del propietario.

- **Plugin: ProtonScatter 4.2.0 (MIT, HungryProton)**, se mantiene; los prototipos
  ahora son GLB reales.
- **Descarga en CI: `tools/download_vegetation.py`** (Poly Haven API, CC0):
  filtra por tags tree/shrub/rock/boulder, resuelve archivos con
  `https://api.polyhaven.com/files/{slug}` (entrada gltf 1k) y empaqueta GLB con
  texturas embebidas. Selección verificada empíricamente: 2 árboles
  (`island_tree_01/02`, tronco y copa en superficies separadas), 2 arbustos
  (`shrub_03`, `weed_plant_02`), 3 rocas (`rock_07`, `rock_09`,
  `namaqualand_boulder_02`; `boulder_01` se descartó porque su malla no simplifica).
- **Simplificación CI:** `gltf-transform weld` + `simplify` (npx) a árbol <= 6000
  tris, arbusto <= 2000, roca <= 1500 (los GLB fotogramétricos vienen sin soldar;
  sin weld el simplificador no alcanza el objetivo — verificado en sandbox).
- **Superficies renombradas a `trunk*` / `foliage*`** (obligatorio para el viento
  por copa). **ARM de Poly Haven reempaquetado a la convención del PLAN**
  (R=roughness, G=AO) con Pillow para que `foliage_wind.gdshader` lea los canales
  correctos.
- **Viento en follaje: `scripts/foliage_wind.gdshader`** (orden técnica, punto 2):
  desplazamiento por vértices con máscara de altura (solo copa), fase por posición
  mundial y TIME; `vegetation_field.gd` duplica las superficies foliage* como
  ShaderMaterial copiando albedo/normal/ORM y deja el tronco con su material. Con
  alfa añadido (alpha_scissor) porque los follajes reales son MASK/BLEND. El log
  de captura emite `TREE_MODELS=real`, `WIND_SHADER_ACTIVE=true surface=N
  instances=M` y triángulos por asset.
- **Manifiesto:** ASSETS_MANIFEST.md registra ID, URL exacta, licencia, SHA256,
  triángulos y materiales de cada GLB; `validate_assets.py` falla si falta SHA, si
  un árbol no tiene >= 2 superficies trunk/foliage o si se excede el presupuesto.
- **Colocación:** ProtonScatter MultiMesh con semillas fijas, `max_slope` por tipo
  (rocas hasta 85° alineadas a la normal del terreno), escala base por asset para
  tamaños reales y variación ±. Cache de Actions para no redescargar ~230 MB por
  build (la herramienta es idempotente).

### Personaje humanoide y controles táctiles (orden técnica punto 3, adelantado desde Fase 3)

- **GLB animado:** CesiumMan (Khronos glTF-Sample-Assets, CC-BY 4.0, atribución en
  el manifiesto) descargado en CI con SHA256. Un solo clip (caminar): se reproduce
  al moverse y se pausa en reposo (fallback autorizado por el propietario).
- **`scenes/Player.tscn`:** CharacterBody3D + CapsuleShape3D (r=0.35, h=1.7) +
  Visual (GLB normalizado a 1.7 m) + CameraRig → SpringArm3D (5.0 m, colisión con
  el terreno) → Camera3D (far 500).
- **Colisión del terreno: `HeightMapShape3D`** con las mismas alturas que la malla
  (`map_width/depth = GRID+1`, fila-major `i = z*width + x`, centrado en el origen;
  fuente verificada en scene/resources/3d/height_map_shape_3d.cpp). GodotPhysics no
  soporta escala no uniforme: escala uniforme `cell` con alturas pre-escaladas
  1/cell (documentación de HeightMapShape3D).
- **`scripts/player.gd`:** velocidad 5.0, gravedad, salto; yaw/pitch de cámara con
  pitch limitado [-25°, 55°]; animación con fallback al nombre existente.
- **`scripts/touch_controls.gd`:** joystick virtual abajo-izquierda (_gui_input,
  ScreenTouch/ScreenDrag, salida limitada a longitud 1.0), arrastre en la mitad
  derecha para la cámara, botón SALTAR. HUD con FPS real (`Engine.get_frames_per_second`)
  y media móvil de 5 s (DebugScreen).
- **Sonda headless `tests/scene_probe.gd` + `validate_scene.py`:** instancia
  Main.tscn y exige Player, 2 cámaras, joystick, botón de salto, AnimationPlayer
  con >= 1 animación y HeightMapShape3D.

### Parámetros de iluminación y niebla (orden técnica punto 4, configuración exacta)

Aplicada la configuración literal del propietario en `terrain_world.gd`:
BG_SKY procedural (top 0.18/0.38/0.72, horizonte 0.64/0.72/0.80,
ground_horizon = horizonte, ground_bottom 0.58/0.65/0.72, ground_curve 0.15),
tonemap FILMIC con exposición 1.0, niebla `FOG_MODE_DEPTH` (begin 70, end 380,
curve 1.2, sky_affect 0.12, aerial_perspective 1.0, color = horizonte) y cámara
far = 500 para el terreno de 400 m. Si el borde vuelve a verse: ampliar a
600x600 m (grid 180) o añadir anillo lejano del color de niebla.

### Mezcla hierba/tierra/roca (orden técnica punto 5)

- grade_mat con límite 0.85: hierba sat 0.65 tinte (0.72,0.95,0.55); tierra sat
  0.50 tinte (1.00,0.93,0.82) — sin salmón —; roca sat 0.20 tinte (0.93,0.95,0.98)
  → gris desaturada real.
- Pesos con ruido real de baja frecuencia (macro_noise = Ground014) + detalle a
  dos escalas (detail_tex = Ground037), ambos descargados de ambientCG con SHA;
  núcleos deterministas exclusivos: cumbres altas → roca, valles/anillos de media
  ladera → tierra, praderas → hierba.
- Triplanar de roca normalizado (bw=pow(|n|,4), misma rock_scale en los 3 ejes,
  proyección superior suprimida de forma continua bajo abs(n.y) < 0.35).
- Presupuesto de muestras: hierba 2 + tierra 2 + roca color triplanar 3 + roca ORM
  planar 1 + detalle 2 + macro 1 = 11 <= 12. Sin normal map de terreno.

### Criterio para cerrar Fase 2 (orden técnica punto 7 — todos en verde)
1. Captura 16:9 con terreno continuo, horizonte fundido y sin banda gris.
2. Tres materiales con saturación controlada: verde, tierra marrón y roca gris
   desaturada; neón <= 2%; cada clase >= 5%.
3. Árboles, arbustos y rocas son GLB reales descargados (no primitivas), con SHA
   y licencia en el manifiesto.
4. Viento activo en copas, confirmado en log; dos capturas con TIME distinto.
5. Personaje humanoide animado visible, CharacterBody3D, cámara tercera persona y
   controles táctiles funcionales.
6. Shader del terreno <= 12 lecturas/píxel; assets 1K/ORM; culling y niebla activos.
7. Capturas y APK publicados como artifact de Actions con enlace directo.
8. El usuario instala el APK en el teléfono, recorre el mundo y confirma aspecto +
   FPS reales >= 30 (HUD en pantalla). Los FPS de xvfb no cuentan.
Hasta entonces, no avanzar a Fase 3.

### Orden 0.3.2 del propietario (2026-12-16, build #69) — correcciones tras el run #68
El propietario revisó los artifacts del build #68 en el teléfono y dio esta lista
de defectos. Se aplicaron estos cambios:

1. **Personaje, cámara y movimiento (prioridad 1):**
   - CesiumMan.glb DESCARTADO: su GLB binario upstream (glTF-Sample-Assets)
     trae un atlas de logotipo verde/azul en lugar de la textura del personaje
     (verificado: SHA b7001ea... sirve esa imagen) y solo trae "walk".
     Reemplazado por **KayKit "Knight"** (CC0, Kay Lousberg): textura
     1024x1024 embebida (reescalada a 512), animaciones Idle/Walking_A/
     Running_A/Jump_Start/Jump_Land (el GLB original trae 76; se podan y
     `gltf-transform prune` limpia los accessors huerfanos: 3.6 MB -> 544 KB).
   - Escala del personaje normalizada a 1.8 m en runtime (PLAYER_MODEL log).
   - Cámara: SpringArm3D length=4.5, rig a 1.8 m, collision_mask=1 (solo
     terreno), Camera3D near=0.05 far=500.
   - Joystick -> player.input_dir; corrección del mapeo: joystick arriba =
     adelante (-Z local). Log PLAYER_POS cada 1 s. Nueva prueba headless
     `tests/movement_probe.gd` + `tests/validate_movement.py`: simula input
     y exige > 2 m de desplazamiento sobre la HeightMapShape3D.
   - La "geometría blanca gigante" era namaqualand_boulder_02 a base_scale
     alto (hasta 9x) — sustituido por Rock_Medium_1/2/3 de Quaternius y
     **normalización de altura en runtime**: PROTO_HEIGHT field=... native=...
     target=...; árboles 7-8.5 m, arbustos 1.3-1.4 m, rocas 1.4-1.6 m.
2. **Árboles con copa real:** Poly Haven island_tree_01/02 DESCARTADOS (copa
   en tarjetas alpha esparcidas = ramas secas; su malla fotogramétrica de
   467 MB tampoco simplifica en memoria). Nuevos: **Quaternius Stylized
   Nature** (CC0 con SPDX en el espejo series-ai/jam-ready-assets):
   CommonTree_5 (3182 -> 2848 tris tras simplify) y Pine_5 (1646 tris),
   copa SÓLIDA con materiales Bark*/Leaves* separados (viento solo en copa),
   texturas reescaladas a 512 px.
3. **APK <= 50 MB (gate duro en CI):**
   - `project.godot`: importer_defaults texture `compress/mode=2` (VRAM
     ETC2/ASTC) + `import_s3tc_bptc=false` (el build #68 empacaba texturas
     raw: ~45 MB solo de .godot/imported).
   - Texturas de todos los GLB reescaladas a 512 px (vegetación + personaje
     bajan de 17.9 MB a 1.8 MB).
   - Export **release** firmado con keystore efímero generado en CI
     (antes export-debug con libgodot .so de 70 MB -> release ~la mitad).
   - exclude_filter del preset: iconos/masks de ProtonScatter.
   - Umbral del workflow: 50 * 1024 * 1024 bytes; build_report marca VERDE/ROJO.
4. **Terreno:** frecuencia de mezcla más fina (macro 0.0025 -> 0.010 + segunda
   frecuencia 0.031 del mismo sampler; núcleos de tierra de ~30 m a ~10 m);
   presupuesto 11 -> 12 lecturas/píxel (sigue <= 12).
5. **Capturas:** nueva secuencia de movimiento (move-seq-1/2.png con
   posiciones distintas + MOVE_SEQ log y verificación de distancia >= 1.5 m)
   y closeup tercera persona del personaje (player-view.png).
6. Fase 2 sigue ABIERTA hasta la confirmación en el teléfono: personaje
   visible, movimiento táctil funcional, APK <= 50 MB, FPS reales >= 30.

### Orden técnica COMPLETA (2026-12-16, build #70+) — primera persona e identidad propia

El propietario emitió una orden técnica COMPLETA que cambia el enfoque de la
fase y endurece la trazabilidad de activos. Cambios aplicados:

0. **Activos reales versionados en el repositorio (sin cache):**
   - `assets/vegetation/` (7 GLB), `assets/character/character.glb`,
     `assets/audio/walk_step.ogg` + `run_step.ogg`, `assets/ui/icon.png` +
     `splash.png` + launcher icons están COMMITEADOS.
   - El workflow ejecuta en cada build `rm -rf assets/vegetation assets/character
     assets/audio`, re-descarga las URLs oficiales y regenera los archivos;
     FALLA si el SHA256 no coincide con `ASSETS_MANIFEST.md` (verificación en
     `tools/download_vegetation.py`). Sin cache de GitHub para GLB/audio/texturas.
   - Determinismo byte a byte: gltf-transform FIJADO a 4.5.1 y Pillow FIJADO a
     11.3.0 en CI (`pip3 install --user Pillow==11.3.0`). Verificado en sandbox:
     dos regeneraciones consecutivas producen el mismo SHA256 (VERIFY_ASSETS OK).
   - `ASSETS_MANIFEST.md`: ID, URL exacta (completa, sin recortar), licencia,
     SHA256, triángulos, texturas, animaciones y tamaño. El mapa Color de
     ambientCG ahora se extrae VERBATIM del ZIP oficial; el ORM se empaqueta con
     Pillow fijado. La puerta dura de SHA256 aplica a los activos versionados;
     las texturas de terreno (no versionadas) se verifican por integridad
     (existencia, 1K, JPEG válido + SHA informativo en el log) en cada build.
   - Audio: OpenGameArt "Footsteps" de GboxMikeFozzy (CC0), archivos OGG
     individuales descargados verbatim.
   - `validate_assets.py` falla si falta un activo versionado, si el SHA no
     coincide, si el personaje no trae textura real embebida (>= 256 px), si
     faltan animaciones idle/walk/run, si falta un audio de pasos, o si un
     árbol/roca no tiene superficies separadas o excede el presupuesto
     (árbol <= 3000, arbusto <= 2000, roca <= 1500; personaje <= 20000).
1. **Identidad propia (sin logo de Godot):** `project.godot` con
   `boot_splash/show_image=false`, `boot_splash/bg_color=Color(0.05,0.08,0.12,1)`,
   `config/icon="res://assets/ui/icon.png"`; icono 512×512 y splash 1920×1080
   generados para el proyecto ("Valle Abierto"); launcher icons en el export
   preset; `icon.svg` eliminado. `validate_assets.py` comprueba todo.
2. **Cámara obligatoria en PRIMERA PERSONA:** la única Camera3D con
   `current=true` al iniciar es la del jugador (CameraRig y=1.65 → Pitch →
   Camera3D fov=75, near=0.05, far=500). La cámara cenital pasó a
   `DiagnosticAerial` con `current=false` y solo produce
   `diagnostic-aerial.png` (nunca `principal.png`). `principal.png` es primera
   persona corriendo con los dos brazos visibles.
3. **Personaje real como viewmodel de brazos:** KayKit "Knight" (CC0, GLB con
   textura 512 embebida y animaciones incluidas Idle/Walking_A/Running_A/
   Jump_Start/Jump_Land; 6952 tris). El nodo `ArmsViewmodel` contiene el GLB
   completo normalizado a 1.8 m con Knight_Head/Knight_Helmet/Knight_Cape y
   armas/escudos ocultos: se ven los dos brazos, el torso y las piernas con
   animaciones pregrabadas (nada procedural). El CharacterBody3D conserva la
   cápsula (r=0.35, h=1.7) para colisión y movimiento.
4. **Pasos de caminar y correr:** `WalkStepPlayer`/`RunStepPlayer`
   (AudioStreamPlayer con streams asignados en Player.tscn) sincronizados al
   estado de movimiento (caminar → walk_step, correr → run_step, reposo →
   silencio); cada paso registra `AUDIO_STEP=walk|run` en el log.
5. **Controles táctiles y HUD:** joystick izquierdo escribe `player.input_dir`
   (arriba = adelante), arrastre derecho gira la vista (estándar FPS: derecha =
   mirar derecha, arriba = mirar arriba), botón SALTAR. HUD: FPS real, media
   móvil de 5 s y memoria REAL con `OS.get_static_memory_usage()` (corrige el
   `MEM: 0.0 MB`); título del HUD "VALLE ABIERTO / FASE 2".
6. **Pruebas automáticas obligatorias (rompen el build):**
   - `validate_assets.py`: repo, SHA, licencias, texturas, animaciones incluidas,
     audios, splash/icono propios, workflow sin cache.
   - `validate_scene.py` + `scene_probe.gd`: cámara primera persona activa, sin
     cámara aérea current, ArmsViewmodel con mallas, AnimationPlayer con
     idle/walk/run, AudioStreamPlayer de pasos con stream, HUD con memoria real.
   - `validate_movement.py` + `movement_probe.gd`: input simulado headless,
     desplazamiento > 2 m y on_floor=true; registra PLAYER_POS (cada 1 s).
   - `validate_capture_quality.py`: principal.png primera persona con brazos
     (ARMS_PIXELS >= 2% de armadura/piel en la franja inferior-centra +
     `ARMS_FRUSTUM` por huesos del esqueleto), rechazo de vista aérea (cielo
     superior y banda del horizonte), move-seq-1/2 con posiciones distintas y
     brazos en movimiento, `AUDIO_STEP=walk/run` en capture.log, neón <= 2%,
     tres clases >= 5%, sin banda gris, horizonte fundido.
   - El reporte del agente no declara VERDE si principal.png no es primera
     persona con brazos visibles y audio activo.
7. **Capturas:** 8 en total — `principal.png` (primera persona corriendo),
   `move-seq-1/2.png` (primera persona, distancias distintas), y diagnósticos
   con la cámara aérea (`diagnostic-aerial.png`, `closeup-main-scene.png`,
   `vegetation-main-scene.png`, `wind_t0/wind_t1.png`). Artifacts de Actions
   `screenshots-build-N` y `apk-build-N` (`if-no-files-found: error`, 14 días).
8. **APK <= 50 MB:** gate duro mantenido (50 * 1024 * 1024 bytes); los GLB
   versionados suman ~2 MB y el audio 24 KB, sin impacto frente al build #68.
9. **Cierre de Fase 2 (orden técnica COMPLETA, punto 7):** no se cierra hasta
   que (1) la captura principal sea primera persona con brazos visibles al
   correr, (2) el personaje real tenga textura y animaciones incluidas,
   (3) se escuchen pasos al caminar y correr, (4) los assets estén commiteados
   y el build no dependa de cache, (5) no aparezca el logo de Godot y haya
   icono/splash propios, (6) el APK pese <= 50 MB. La confirmación de FPS >= 30
   en el teléfono sigue siendo requisito del propietario (xvfb no cuenta).

## 5bis. Orden 0.4 del propietario (2026-12-16) — físicas, mundo y realismo

El propietario aprobó el terreno con texturas, árboles, flores y piedras y
reportó los defectos del APK en el teléfono: atraviesa piedras, cayó al vacío
en el borde, mapa pequeño y todo montañas, pasto pintado, viewmodel con el
torso del caballero visto desde arriba (rechazado), velocidades y encuadre.
Cambios aplicados (build 0.6.0):

1. **Colisiones reales en TODO (prioridad máxima):** árboles con CILINDRO de
   tronco (radio/altura medidos de las superficies trunk* del GLB); rocas con
   HULL CONVEXO simplificado de su malla (`Geometry3D.convex_hull`, NO una
   caja); arbustos, flores y pasto SIN colisión; terreno con HeightMapShape3D
   global (401x401, celda 2.5 m). Los MultiMesh no traen colisión:
   `scripts/collision_manager.gd` crea cuerpos estáticos SOLO en radio 40 m
   del jugador, los libera a 52 m (histéresis) con tope de 90 cuerpos. Prueba
   automática `tests/collision_probe.gd` + `validate_collision.py`: el jugador
   corre contra un árbol y una roca de CADA tipo (5 prototipos) y no los
   atraviesa (COLLISION_TEST x5; falla el build si atraviesa).
2. **Borde del mapa y océano:** el mapa es una ISLA rodeada de océano por los
   cuatro lados (costa entre 310 y 420 m del centro, fondo hasta -15 m).
   Muros invisibles de colisión a 560 m del centro (60 m dentro del agua,
   40 m de espesor, 140 m de alto) + plano mundial (WorldBoundaryShape3D) a
   -18 m: nadie puede caer ni salir. Océano con superficie de shader propio
   `scripts/water.gdshader`: oleaje de 2 ondas con normales animadas, reflejo
   fresnel del cielo, brillo solar por iluminación, color por PROFUNDIDAD leída
   del depth buffer y espuma de orilla con textura real CC0 (Ground037) — sin
   color plano. Estado NADAR en player.gd: flotación (muelle a la superficie),
   arrastre, velocidad 2.2 m/s, sin salto, loop de agua CC0
   (`swim_loop.ogg`, OpenGameArt verbatim) y animación ralentizada; HUD muestra
   ESTADO y AGUA (profundidad). Prueba: WATER_TEST (swim + velocidad) y
   BORDER_TEST (muro bloquea, y > -17).
3. **Mapa más grande y con llanuras — CIFRA INFORMADA AL PROPIETARIO:** el
   tamaño máximo viable a 30 FPS en un teléfono de gama media con este
   contenido es **1 km x 1 km (1.000.000 m²) con streaming por chunks**; se
   PROPONE y aplica 1.0 km (100 chunks de 100 m, LOD 48/24/12 quads por
   distancia 170/430 m, vegetación por sectores de 250 m visibles a <= 260 m,
   colisiones de proximidad 40 m, pasto 34 m). Presupuesto estimado: ~100-150k
   triángulos de terreno visible + ~300-400k de vegetación visible, equivalente
   al fill-rate ya probado en el teléfono; 2 km duplicaría vegetación y coste
   de LOD sin beneficio jugable. Generación rehecha con MÁSCARA: llanuras
   amplias (centro, ~3 m), colinas suaves (9 m), montañas SOLO en la zona
   oeste (hasta ~40 m, lejanas del spawn), costa y PLAYA (banda aplanada a
   ~1.5 m junto al nivel del mar, arena con tinte en el splat shader sin nuevas
   lecturas de textura). TODA la altura sale de una rejilla única precalculada
   (bilineal): malla visual = colisión = vegetación = nado = pruebas.
4. **Pasto real:** reemplaza las matas pintadas. `scripts/grass_field.gd`:
   2.800 manojos MultiMesh de 2 GLB reales CC0 de Quaternius
   (Grass_Common_Tall/Grass_Wispy_Tall, textura con canal alfa + alpha scissor),
   densidad en disco de 34 m alrededor del jugador, re-siembra al moverse 9 m
   (semilla cuantizada: volver reproduce el mismo pasto), desvanecimiento a
   distancia por alfa en el shader de viento, viento de vértices, el suelo
   fotográfico queda debajo. GLB commiteados con SHA en el manifiesto.
5. **Brazos en primera persona REHECHOS (técnica elegida y por qué):** el
   torso/casco visto desde arriba del run 85 venía de dibujar el GLB completo.
   Técnica PRIMARIA de la orden, disponible en Godot 4.5+ (verificada en la
   documentación de BaseMaterial3D): SOLO las mallas Knight_ArmLeft y
   Knight_ArmRight se dibujan como viewmodel (cuerpo/cabeza/casco/piernas/capa
   ocultos), con `use_fov_override=true; fov_override=58` (FOV de viewmodel
   50-65, distinto del FOV del mundo 75) y `use_z_clip_scale=true;
   z_clip_scale=0.40` en sus materiales — NUNCA `no_depth_test`. Se elige esta
   técnica en vez del SubViewport porque es la nativa del motor, cuesta ~0
   (un solo pase, sin segundo viewport de 720p en móvil) y los brazos siguen
   recibiendo la luz real del mundo. Balanceo suave al moverse (bob por
   velocidad) además de las animaciones pregrabadas. El CharacterBody3D conserva
   la cápsula para colisión; el cuerpo completo ya no se instancia. Prueba
   visual: ARMS_CORNERS exige armadura en la esquina inferior IZQUIERDA y
   DERECHA (>= 1.5% cada una) y CENTRO LIBRE (<= 6%: prohibida la cúpula).
   Si el propietario rechaza esta firma, el plan B autorizado es la segunda
   cámara en SubViewport con capa de visibilidad propia.
6. **Velocidades y encuadre:** caminar 3.0 m/s (cadencia 0.52 s), correr
   6.5 m/s (cadencia 0.30 s), nadar 2.2 m/s — cadencias DISTINTAS y logs
   AUDIO_STEP con cadencia. principal.png se toma en TERRENO LLANO (el spawn
   se coloca en una llanura con pendiente < 3°, find_flat_spot) con pitch ~0
   para que el horizonte quede VISIBLE y bajo; gate automático horizon_row en
   [0.15, 0.80].
7. **Pruebas automáticas nuevas:** `validate_collision.py` (5 prototipos +
   nado + muro), SCENE_PROBE ampliado (arms_only_visible, vm_fov_override,
   vm_z_clip, no_depth_test_off, swim_audio, ocean, border_walls=4,
   world_floor, grass_built, collision_manager, props>0), capture quality con
   ARMS_CORNERS/centro libre/horizonte/WATER_PIXELS, workflow con 10 capturas
   (nuevas: `ocean-swim.png` nadando y `map-overview.png` de la isla de 1 km),
   BUILD_REPORT con tabla de cierre de la Orden 0.4 (VERDE/ROJO/PENDIENTE).
8. **Notas:** ProtonScatter sigue VENDIDO en addons/ (MIT) pero la colocación
   runtime es el scatter determinista propio (necesario para el streaming por
   sectores y el registro de colisiones; los raycasts físicos no escalan a
   1 km). Texturas de ambientCG NO commiteadas (descarga CI, igual que antes).

## 6. Fases posteriores (no iniciar antes de cerrar Fase 2)

- **Fase 3:** ~~personaje humanoide, movimiento y cámara táctil~~ ADELANTADA a Fase 2 por orden del propietario (CesiumMan + Player.tscn + TouchControls ya integrados); queda pendiente aquí el refinado (run/idle con más clips, zoom).
- **Fase 4:** ~~vegetación y rocas con mallas reales~~ ADELANTADA a Fase 2 por orden del propietario (GLB reales de Poly Haven + ProtonScatter); queda pendiente aquí solo el refinado de mallas/sombras si el propietario lo pide.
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

## 9. ORDEN 0.7 — correcciones y vida del mundo (build 0.7.0)

Estado: Bloque A implementado (puntos 1-7); Bloque B (puntos 8-12) despues de
verificar el Bloque A en CI y en el telefono del propietario. Nada se cierra
sin prueba en el telefono.

Cambios aplicados (0.7.0):

1. **Escala (punto 1):** cápsula 1,75 m (centro 0,875) y ojos 1,65 m. Pasto
   30-60 cm (species 0,52/0,38 m con variación 0,85-1,15 -> max 0,598 m < 0,825 m
   = mitad de los ojos; prueba `validate_scale.py` FALLA si se supera). Flores
   ~0,41 m (20-50 cm). Rocas 0,43-1,97 m (target 1,2, var 1,28). Arbustos
   0,78-1,46 m. Pinos 9,8-18,2 m (target 14,0). Frondosos 6,3-11,7 m (target 9,0).
   La auditoría imprime SCALE_AUDIT con alturas medidas de las mallas nativas.
2. **Brazos (punto 2):** viewmodel = assets/arms/fp_arms.glb (Sketchfab "FP
   arms" de DJMaasen, CC-BY 4.0; 9860 tris, 60 huesos, 3 texturas PBR, sin
   animaciones; texturas re-procesadas a 1K webp con gltf-transform 4.5.1
   fijado, SIN simplify). Animaciones PROCEDURALES por código (idle con
   respiración, walk, run, jump, fall, swim, crouch) sobre Skeleton3D +
   autocalibración de manos (HAND_TARGET en espacio de vista; brazos abajo a
   los lados, manos al frente, centro libre). fov_override=58 y z_clip_scale=
   0.40 (NUNCA no_depth_test). El caballero queda FUERA del juego (GLB
   eliminado). Créditos con licencia/autor/URL en el HUD (botón CRÉDITOS) y en
   ASSETS_MANIFEST.md (SHA del original del espejo + del procesado).
3. **Agua (punto 3):** diagnóstico en 2 líneas dentro del propio shader:
   espuma saturada por column<2,6 m + sesgo shore_foam*0.5 (blanco opaco en
   todo lago/estante) y fresnel al 75% hacia gris claro. Corregido: espuma
   banda <0,9 m sin sesgo, deep/shallow azul-verdosos oscureciendo con la
   profundidad, alfa 0,55 en orillas, fresnel 35% a gris azul oscuro, specular
   0,25. Prueba WATER_WHITE < 5% blancos puros en zona de agua.
4. **Optimización (punto 4):** PERF (draw calls/primitivas/objetos/vértices)
   cada 2 s en el HUD y capture.log. Pasto 850 matas en radio 26 m con fade.
   Árboles: rejilla fina 8x8 de 125 m con IMPOSTORES (billboard de una
   textura horneada del prototipo real por campo: real <110 m, impostor
   110-240 m, oculto >240 m). Terreno: UNA malla tosca global (36x36, 2592
   tris, 1 draw call) sustituye los chunks >460 m. Sombras: 2048, distancia
   85 m, PSSM2, blur 0,5. Texturas ETC2/ASTC ya activas. El mapa NO se redujo.
5. **Memoria (punto 5):** cadena /proc/self/status VmRSS -> OS.get_memory_info()
   -> Performance MEMORY_STATIC, con fuente visible en el HUD (MEM: x MB
   (proc_rss|system|static)). El monitor estático del motor daba 0.0 en el
   exportado Android de release.
6. **Control (punto 6):** TouchControls rehecho con _input() global por ÍNDICE
   de dedo (anti toques fantasma: release Y cancel limpian siempre): joystick
   FLOTANTE en la mitad izquierda con zona muerta 14% y rampa suave, mirar por
   arrastre en la derecha con sensibilidad AJUSTABLE (slider 0,003-0,020,
   persistente user://settings.cfg), multitoque simultáneo mover+mirar, botones
   SALTAR/CORRER (mantener)/AGACHARSE (alternar)/USAR + AJUSTES/CRÉDITOS.
7. **Spawn (punto 7):** find_spawn() busca PRADO: llano <2,5 grados, peso de
   hierba replicado del splat >=0,55, agua a <190 m, banda de pinos 2,8-14 m;
   imprime SPAWN_AUDIT y captura spawn.png. Caballero eliminado del APK.
8. **Seguridad (punto 12):** el archivo `token` HABÍA sido commiteado
   históricamente con un blob de 41 bytes con forma de PAT (hash distinto del
   token activo de push). Se purgó de TODA la historia (filter-branch +
   gc) y se hizo force-push de main y tags; el marcador local queda sin
   trackear y .gitignore lo bloquea. Ningún patrón de secreto queda en los
   archivos trackeados; el contenido nunca se imprimió en logs.

Pruebas nuevas: validate_scale.py (tabla de escalas + anti-pasto-alto),
SCENE_PROBE ampliada (cápsula/ojos, vm_calibrated, no_knight_body, 6 botones,
slider, créditos DJMaasen, far_mesh, dead_zone), WATER_WHITE, PERF, IMPOSTOR,
VM_CAPTURE, SPAWN_AUDIT, 12 capturas (nuevas: spawn.png, water-shore.png).

## 10. ORDEN 0.7 — Bloque B: vida del mundo (build 0.7.1)

Cambios aplicados:

8. **Audio (punto 8):** buses de audio por código (Ambient/SFX); capas de
   ambiente — viento siempre, aves de día y grillos de noche con fundido por
   ciclo de 480 s, agua de orilla como emisora 3D con atenuación por distancia.
   Pasos por SUPERFICIE (pasto/tierra/roca/agua) con cadencia distinta al
   correr (0,30 s) y timbre más agudo (pitch 1,22), salto y aterrizaje con
   sonido propio. Todo OGG CC0 con URL+SHA256 del original y del procesado en
   ASSETS_MANIFEST.md y verificación doble en cada build
   (tools/download_ambient_audio.py). Créditos completos en el HUD.
9. **Aves (punto 9):** CodePawl CC0 (bluebird/cardinal). Pool de 6 cerca del
   jugador: vuelo en círculos con cabeceo (aleteo visual; el modelo no trae
   esqueleto — limitación reconocida), posarse y picotear, HUIDA con sonido de
   aleteo y graznido al acercarse a 9 m. Reciclaje >110 m.
10. **Ciervos (punto 10):** Quaternius CC0 animado (Idle/Eating/Walk/Gallop).
    Pool de 3 con máximo 2 por zona de 120 m: pastar, deambular y HUIR al
    galope si el jugador entra en 8 m; recolocación >140 m.
11. **Cabañas (punto 11):** RETIRADAS temporalmente del mundo. Se pospone su reintroducción hasta implementar navegación y colisión física de fauna; los ciervos no deben atravesar paredes, rocas ni edificios. La lógica de evitación de obstáculos queda planificada para una fase posterior. El código/assets antiguos pueden conservarse como referencia, pero no deben instanciarse en el mundo ni exigirse en las capturas.
12. **Seguridad (punto 12):** el archivo `token` histórico (41 bytes con forma
    de PAT) fue PURGADO de toda la historia del repositorio (filter-branch +
    gc + force-push de main y tags); el marcador local queda sin trackear y
    .gitignore lo bloquea; escaneo de secretos en archivos trackeados: 0
    hallazgos; el contenido nunca se imprimió.


## 11. ORDEN DEL PROPIETARIO — controles, construcción, combate, recursos y vehículos (pendiente)

Esta sección es una especificación de producto para el siguiente agente. Todo lo descrito aquí está PENDIENTE de implementación y validación, salvo que otro apartado y pruebas actuales demuestren explícitamente lo contrario. No marcarlo como terminado por existir botones, modelos, marcadores o prototipos.

### 11.1 Auditoría y rediseño de controles táctiles
- Auditar todos los controles visibles de HUD y probar cada uno en ejecución real.
- El botón AGACHARSE actualmente funciona según el propietario; conservar su comportamiento y no romperlo.
- Los cuadros/botones genéricos restantes que no ejecutan ninguna acción deben dejar de mostrarse como si fueran funcionales: implementar su acción real o retirarlos/ocultarlos hasta que exista.
- No dejar controles decorativos, áreas táctiles muertas ni botones que acepten pulsación sin producir un resultado observable.
- Documentar para cada control: nombre, acción, modo (toque/mantener/alternar), estado visual, prioridad táctil y prueba automática/manual asociada.
- Verificar simultaneidad de joystick, cámara y botones, sin que un dedo cancele la acción de otro; probar también release/cancel y orientación horizontal.
- Añadir pruebas de interacción que comprueben que cada botón cambia el estado esperado del jugador o abre el panel correcto. La inspección de escena por sí sola no basta.

### 11.2 Menú de construcción visual
- Crear un menú de construcción accesible desde un control funcional del HUD.
- Mostrar piezas con imágenes/miniaturas reales de cada pieza (por ejemplo: cimientos, suelos, paredes, esquinas, puertas, ventanas, escaleras y techos); no usar una lista de cuadrados genéricos ni iconos repetidos como sustituto de las piezas.
- Cada tarjeta debe mostrar la imagen de la pieza, nombre, coste de materiales y requisitos; permitir seleccionar una pieza y ver una previsualización colocable en el mundo.
- El sistema debe contemplar rotación, ajuste a rejilla/superficies, validación de ubicación, colisión y confirmación/cancelación de colocación.
- La interfaz debe ser legible en Android y no tapar innecesariamente la vista del mundo.

### 11.3 Diseño de combinación de piezas y fabricación — DISCUTIR ANTES DE IMPLEMENTAR
- Diseñar junto al propietario cómo se combinan las piezas para producir objetos/estructuras; no inventar ni cerrar recetas definitivas sin esa discusión.
- Separar claramente: piezas estructurales de construcción, herramientas, armas, componentes mecánicos y materiales consumibles.
- Antes de programar, presentar una propuesta visual y una tabla de recetas con entradas, cantidades, estación/herramienta requerida, resultado y progresión; revisar que las combinaciones tengan lógica y no sean arbitrarias.
- La construcción debe permitir componer estructuras mediante piezas compatibles y conexiones válidas, no limitarse a colocar edificios completos prefabricados.

### 11.4 Armas y combate
- Implementar armas utilizables por el jugador, con modelos/representación visual, animaciones, manejo y respuesta de impacto.
- Incorporar NPCs peligrosos/hostiles que aporten riesgo y desafío al mundo abierto, con detección, persecución/ataque, daño, reacción y posibilidad de perder al jugador.
- El combate debe ser divertido y legible en pantalla móvil; equilibrar dificultad, distancias, daño y frecuencia de encuentros.
- No presentar NPCs pasivos, marcadores vacíos o modelos estáticos como sistema de combate terminado.

### 11.5 Vehículo todoterreno, vuelco y daños
- Añadir un vehículo todoterreno conducible con física real, suspensión y respuesta al terreno; no un modelo que simplemente se desplace por código sin comportamiento físico.
- El vehículo debe poder perder estabilidad y volcarse al tomar curvas, caer o chocar, con respuesta física coherente y recuperación limitada/definida.
- Los choques reducen un valor persistente de integridad/vida del vehículo según severidad; mostrar el estado de daños de forma comprensible.
- Al llegar la integridad a cero, el vehículo queda inmovilizado, no se puede conducir ni mover por motor propio y empieza a emitir humo negro visible. No debe volver a funcionar hasta repararlo.
- Reparar consume chatarra de metal; definir cantidad, interfaz y feedback antes de cerrar la mecánica.
- Probar colisiones, vuelcos, inmovilización, humo, persistencia del daño y reparación; evitar que el vehículo atraviese el terreno u objetos sólidos.

### 11.6 Recursos metálicos y herramientas — progresión por definir
- Añadir al mundo un tipo de roca/mineral que contenga metal, reconocible visualmente como recurso minable.
- La extracción de ese mineral requiere un pico de metal, según la regla indicada por el propietario.
- El mundo debe entregar al jugador al iniciar una partida un pico de piedra, un hacha de piedra y acceso al módulo de construcción.
- Resolver en el diseño de progresión el origen del primer metal/pico metálico para evitar un bloqueo circular (si el mineral metálico solo puede extraerse con pico de metal, definir una fuente inicial de metal: chatarra recuperable, botín u otro método aprobado por el propietario).
- La chatarra metálica necesaria para reparar el todoterreno debe tener una fuente obtenible y una economía equilibrada.
- No asumir recetas, cantidades ni estaciones finales: proponerlas al propietario para discusión antes de implementarlas.



### 11.8 Alcance de la DEMO frente al juego completo
- El producto final está pensado como un **juego en línea**, pero el propietario todavía no dispone de servidor. La demo debe poder jugarse sin depender de un servidor todavía inexistente; no fingir multijugador ni crear servicios/backend de red como si estuvieran disponibles.
- El multijugador, sincronización, cuentas, persistencia online, servidores y sistemas que dependan de ellos quedan **FUERA DEL ALCANCE DE LA DEMO** y se planifican para una fase posterior, cuando se decida la infraestructura.
- La demo no debe intentar incluir todas las mecánicas imaginadas para el juego final. Su objetivo es ser una experiencia pequeña, estable y divertida que permita explorar el mundo y probar un ciclo jugable claro.
- Prioridad de la demo: corregir controles táctiles y HUD; hacer que el personaje y el mundo respondan bien; mantener fauna y ambiente que hagan que el mundo se sienta vivo; elegir junto al propietario solo unas pocas actividades/mecánicas que formen un ciclo divertido.
- Armas completas, NPCs hostiles, todoterreno con daños/reparación, minería metálica avanzada y fabricación extensa se consideran **POST-DEMO por defecto**, salvo que el propietario elija explícitamente una versión pequeña de alguna de ellas para hacer más divertida la demo.
- El propietario confirma que existe la idea de un **pico metálico** y que la roca/mineral metálico requerirá ese pico. Esta regla queda registrada como intención de diseño, pero la minería y su progresión no se implementan automáticamente en la demo.
- Las herramientas iniciales (pico de piedra y hacha de piedra) siguen sujetas a decisión de alcance. **La construcción SÍ está aprobada para la demo**: debe incluir un catálogo inicial pequeño, suficiente para levantar una casa completa; sus módulos/piezas podrán ampliarse después.
- El menú de construcción visual puede diseñarse ahora, pero el alcance inicial debe ser pequeño: pocas piezas útiles y combinables. La lista de piezas, recetas, cantidades y progresión se discuten y aprueban con el propietario antes de implementarse.
- No ampliar el alcance de la demo por iniciativa propia. Antes de iniciar cada sistema nuevo, explicar brevemente qué experiencia aporta, cuál es su coste/impacto y qué alternativa más sencilla existe; esperar la decisión del propietario cuando afecte a diseño o progresión.
- Criterio de demo: **divertida y coherente antes que grande en número de funciones**. Preferir pocas mecánicas completas, conectadas y probadas a muchas funciones a medio hacer.

### 11.7 Reglas de continuidad para cualquier agente
- Leer PLAN.md completo antes de modificar sistemas relacionados y revisar el estado real del código, assets, commits, Actions y pruebas.
- Mantener esta sección como fuente de requisitos del propietario. Si una decisión cambia, actualizar el plan con la nueva decisión y su fecha; no borrar requisitos sin autorización.
- Distinguir en reportes implementado, probado en CI, inspeccionado visualmente y confirmado en teléfono.
- No marcar una mecánica como completa solo porque exista su botón, escena, modelo o script: debe funcionar en el juego y tener pruebas reproducibles.
- Las decisiones de recetas, combinaciones y progresión de materiales requieren discusión/aprobación del propietario antes de codificar el sistema definitivo.


### 11.9 Decisiones aprobadas para la DEMO — construcción, supervivencia e identidad del proyecto (2026-12-18)

Estas decisiones fueron confirmadas expresamente por el propietario y tienen prioridad sobre notas anteriores que las dejaran pendientes:

1. **Construcción incluida en la demo:** el jugador podrá construir desde la demo. El primer catálogo será pequeño, pero deberá permitir construir una casa completa con piezas modulares. El sistema se diseñará para ampliar el catálogo en futuras versiones sin rehacer su base.
2. **Interacción sencilla, coste equilibrado:** seleccionar una pieza visual, previsualizarla, colocarla, rotarla cuando corresponda y confirmar/cancelar. La facilidad está en la interfaz y el procedimiento, no en regalar recursos: reunir materiales debe exigir esfuerzo razonable, sin ser trivial ni excesivamente tedioso. Las recetas y cantidades concretas todavía requieren discusión y aprobación del propietario.
3. **Hambre simplificada:** la demo tendrá un solo tipo de comida cocinable en una fogata. No añadir un catálogo amplio de alimentos, recetas o estaciones de cocina en esta primera versión.
4. **Agua — dos métodos APROBADOS:** (a) recoger agua en fuentes naturales, como ríos u otros puntos de agua; (b) colocar un recipiente que acumule agua de lluvia. Ambos métodos deben implementarse de la forma más sencilla posible, sin tuberías ni simulaciones complejas. Los detalles técnicos mínimos (interacción, capacidad del recipiente y disponibilidad de agua) se resolverán manteniendo ese alcance simple.
5. **Créditos y atribución:** no mostrar créditos como botón ni panel permanente en el HUD/pantalla de juego. Colocar un botón «Créditos» dentro de Opciones/Configuración; desde allí se podrá consultar la atribución de assets y sus autores/licencias/URLs. Mantener también el manifiesto técnico del repositorio.
6. **Nombre de trabajo:** el propietario llama al proyecto «Proyecto Frankenstein» durante el desarrollo, porque el juego se ensambla con assets gratuitos de distintos creadores. Es un nombre interno/provisional; no implica cambiar el título visible del juego ni borrar la atribución de los autores originales.
7. **Regla de alcance:** priorizar un ciclo pequeño, completo y divertido. No ampliar automáticamente la comida, el agua, la construcción ni la fabricación con sistemas complejos. Explicar alternativas y esperar aprobación para las decisiones de diseño que aún estén abiertas.

### 11.10 Edificios grandes y puntos de exploración/saqueo para la DEMO (2026-12-18)

Decisión aprobada por el propietario:

- La demo debe contar con **cuatro edificios grandes** distribuidos como puntos de interés del mundo. Su función principal es dar al jugador destinos claros para explorar, buscar botín y conseguir materiales.
- Los edificios deben tener **diseños arquitectónicos variados**. No repetir cuatro copias del mismo edificio ni limitarse a casitas pequeñas. Se permite combinar modelos y piezas de distintos packs compatibles para lograr variedad.
- Priorizar modelos 3D con interiores transitables y espacios utilizables, como almacenes, edificios abandonados, construcciones de varias habitaciones o niveles y edificios de exploración de mayor tamaño. La selección concreta dependerá de los assets disponibles, su licencia y su coste de rendimiento/almacenamiento en Android.
- Los edificios pueden estar vacíos estructuralmente: se rellenarán de forma selectiva con elementos de ambientación y contenedores de botín, por ejemplo barriles, cajas, estanterías y cofres. Deben conservar espacios para explorar y descubrir objetos; no saturar todas las habitaciones.
- Los cuatro edificios son puntos de interés para loot/farmeo, no simples decorados inaccesibles.
- **Responsabilidad de preparación:** buscar, comparar y preparar los modelos/assets adecuados, comprobando interiores, licencia, atribución, tamaño y coste móvil. El propietario se encargará de colocarlos en el mapa. No mover ni colocar edificios en el mapa sin una instrucción expresa del propietario.
- Un pack candidato es *Unfinished Buildings Set* de loafbrr (CC0), que ofrece interiores, piezas modulares y varios edificios prefabricados. Es una fuente candidata, no una selección definitiva ni prueba de integración. Antes de incorporarlo, verificar los archivos descargables, su estructura, compatibilidad real con Godot y rendimiento; combinarlo con otros diseños si hace falta variedad.
- No declarar los cuatro edificios terminados por descargar modelos: deben estar integrados, ser accesibles por dentro y funcionar como ubicaciones de exploración. La colocación final en el mapa queda a cargo del propietario.

### 11.11 Mercader sencillo para la DEMO — alcance aprobado, economía por definir (2026-12-18)

El propietario quiere incluir en la demo una primera versión funcional de comercio para demostrar la mecánica y permitir ampliarla más adelante.

**Flujo de interacción aprobado:**
1. Un NPC mercader estará situado en el mundo, dentro de un edificio o en una pequeña caseta/puesto.
2. Cuando el jugador apunte al NPC dentro de la distancia válida de interacción, aparecerá un botón contextual.
3. Al pulsarlo, se abrirá una interfaz sencilla con dos opciones: **Comprar** y **Vender**.
4. En **Vender**, el jugador podrá ofrecer materiales que lleve en su inventario (la madera es el ejemplo inicial). La interfaz mostrará cuánto ofrece el mercader por cada material.
5. En **Comprar**, el mercader ofrecerá un catálogo pequeño de artículos útiles; clavos y piezas/paredes de construcción son ejemplos propuestos por el propietario.
6. Las operaciones deben afectar realmente al inventario del jugador y al saldo/valor de intercambio que se defina; no basta con una interfaz decorativa.

**Límites de la versión demo:**
- Mantener un catálogo pequeño y precios sencillos, suficiente para probar el ciclo de comprar y vender.
- Diseñar la estructura para poder ampliar artículos y precios en el futuro sin rehacer el sistema.
- No añadir por ahora regateo, economía dinámica, comerciantes ambulantes, misiones comerciales ni sistemas extensos de comercio.
- La moneda o forma exacta de pago, los precios, cantidades, artículos iniciales y reglas de equilibrio quedan **PENDIENTES de definir con el propietario**. No inventar esos valores ni cerrar una economía definitiva antes de discutirlos.
- La demo es offline: el comercio debe funcionar localmente y no depender de servidor, cuentas ni sincronización online.
- Mantener el mercader como una función pequeña y completa, integrada con el inventario; no ampliar su alcance por iniciativa propia.

