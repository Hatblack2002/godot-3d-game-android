# Set Texture

Repositorio central de assets 3D originales y reutilizables. Es independiente de cualquier videojuego: los modelos terminados se exportan en formatos portables (principalmente GLB) y después se integran en los juegos que los necesiten.

## Organización

- `assets/vehicles` — vehículos y piezas.
- `assets/characters` — personajes, ropa, rigs y animaciones.
- `assets/environment` — edificios, terreno, vegetación y escenarios.
- `assets/props` — objetos y accesorios.
- `materials` — materiales PBR reutilizables.
- `textures` — texturas fuente y mapas PBR.
- `tools/blender` — scripts de automatización y validación.
- `docs` — especificaciones, convenciones y registros de licencias.

## Estándar de entrega

Cada asset final debe incluir, cuando corresponda, Base Color, Normal, Roughness, Metallic y AO; UV utilizables; materiales separados por componentes; escala y orientación documentadas; y texturas empaquetadas en el GLB cuando sea posible. No se considera terminado un modelo que solo tenga un material blanco, colores planos usados como sustituto de texturas o ruido procedural casi imperceptible.

## Validación

El workflow de GitHub Actions comprueba los GLB añadidos o modificados con Blender en modo headless. La validación automatizada es una primera barrera técnica, no sustituye la inspección visual del modelo ni la comprobación de que las texturas realmente se ven bien.

## Licencias y procedencia

Los modelos creados aquí son propios salvo que un registro indique otra cosa. Todo recurso externo debe tener su origen, autor, licencia y URL registrados en `docs/ASSET_CREDITS.md`. No incorporar recursos cuya licencia no permita el uso previsto.

## Estado inicial

El repositorio contiene la estructura y las herramientas base. Los modelos de producción se incorporarán como entregas verificadas; no se incluyen assets ficticios de demostración.
