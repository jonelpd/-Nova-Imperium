# Experiencia visual inmersiva · Alpha 0.9 "Horizonte Vivo"

Capa exclusivamente de presentación (`assets/fx/nova-fx.js` + `assets/fx/nova-fx.css`). No toca reglas, recursos, guardado local ni el backend; si se elimina, el juego vuelve a la versión pintada original.

## Qué añade
| Elemento | Descripción |
|---|---|
| Fondo espacial vivo | Shader WebGL a pantalla completa sobre la ilustración `bg-horizon`: nebulosa que "respira", tres capas de estrellas con centelleo y temperatura de color, picos de difracción, paralaje con el ratón y meteoros ocasionales. |
| Planeta en tiempo real | Esfera trazada por rayos en GPU con rotación, inclinación axial, relieve (bump), océanos con reflejo especular y Fresnel, nubes animadas que proyectan sombra, luces de ciudades en el lado nocturno, banda de atardecer en el terminador, dispersión atmosférica en el limbo y destello solar anamórfico. Se superpone exactamente al planeta pintado de la cabina y sustituye visualmente la imagen en colonias y móvil (arrastrar para girarlo). |
| Seis biomas | Terrestre, volcánico (grietas de lava emisivas y ceniza), helado (grietas azules), desértico (dunas y cañones), gaseoso (bandas, tormenta y anillos con sombras mutuas) y exótico (bioluminiscencia y cristales). La semilla sale de las coordenadas, así que cada planeta es único y estable. |
| Sistema solar | Sustituye el lienzo 2D plano: corona y rayos animados, estelas orbitales, ordenación por profundidad, terminador orientado hacia la estrella, cinturón de asteroides y gigantes gaseosos con anillos. |
| Órbitas y mapas | Planetas renderizados en las tarjetas de órbita; polvo estelar centelleante y pulsos en los mapas. |
| Cabina | Anillos holográficos giratorios, partículas en suspensión, reflejo de cristal y barras de recursos con pulso de energía. |
| Cine | Intro de salida del hiperespacio (una vez por sesión), transiciones entre vistas, tarjetas con inclinación 3D y brillo especular, grano fílmico y viñeta. |
| Sonido | Ambiente generativo (WebAudio: dron, zumbido de nave, reverberación) y clics de interfaz. Desactivado por defecto; se guarda la preferencia. |

## Rendimiento y accesibilidad
- Resolución adaptativa del planeta (baja si un fotograma supera ~26 ms) y fondo a ~40 fps y resolución reducida.
- Se pausa con la pestaña oculta.
- `prefers-reduced-motion`: un único fotograma estático, sin intro, sin inclinación ni animaciones.
- Sin WebGL: se conserva el arte pintado original.
- `online.html` mantiene su CSP estricta: el script es un archivo propio, sin `eval` ni URLs `data:`.

## Notas técnicas
- Evitar `mix-blend-mode` en capas animadas: en Chrome hace desaparecer el lienzo WebGL fijo del fondo.
- El lienzo de fondo cuelga de `<html>` (no de `<body>`) para quedar siempre bajo el contenido.
- Pruebas: `tests/fx-smoke.mjs` (añadida al flujo `visual.yml`).

## Alpha 0.9.1 · Centro de mando online
- **Planeta vivo** en la telemetría orbital del cliente online (mismo shader, semilla por coordenadas `galaxia:sistema:órbita`; arrastrable).
- **Planetario del sistema**: el banner de «Carta del sistema» es una escena animada con las órbitas reales (1–15), anillo dorado en planetas propios y discontinuo rojo en ocupados. Al pulsar un planeta se desplaza y resalta su carta.
- **Cartas de órbita** con planetas renderizados (gigantes gaseosos con anillos).
- **Identidad por raza**: `body[data-race]` cambia acentos, brillos y forma de los paneles (Aster azul/dorado, Veyrathi cristal, Khar'Zul orgánico ámbar, Nexari geométrico verde).
- Ganchos de datos en `online/app.mjs`: `data-fx-type`, `data-fx-seed`, `data-fx-system`, `data-orbit`, `data-race`. Sin cambios de lógica ni de órdenes.
- `tests/online-visual.mjs`: las imágenes diferidas se desplazan a la vista antes de `decode()` (la prueba se colgaba en navegadores sin interfaz).

## Alpha 0.9.2 · El planeta crece contigo
El planeta refleja el desarrollo real (demo: `worlds[*].b/units/defense`; online: `buildings` e `inventory` vía `data-fx-dev`):
| Instalación / unidad | Efecto visible |
|---|---|
| Mina de metal | Explotaciones a cielo abierto en terrazas; brillo industrial naranja de noche. Más niveles → más yacimientos. |
| Extractor de cristal | Campos cristalinos cian que destellan. |
| Refinería de hidrógeno | Plataformas oceánicas iluminadas (o puntos en tierra en planetas sin mar). |
| Laboratorio | Más luz urbana nocturna y satélites científicos en órbita (hasta 4). |
| Central solar | Espejos orbitales (2 por nivel, hasta 16) con destellos al reflejar la estrella. |
| Astillero | Estación orbital con anillo, gradas por nivel, luces de navegación, naves acopladas y lanzamientos. |
| Torretas | Anillo defensivo orbital con pulsos rojos. |
| Generador de escudo | Cúpula de energía hexagonal que ondula sobre el planeta. |
Los objetos que pasan por detrás del planeta quedan ocultos; la capa orbital (`canvas.fx-orbital`) no intercepta clics.

## Alpha 0.9.3 · Galaxia navegable y flotas en vuelo
- **Mapa galáctico 3D** (WebGL, 26.000 estrellas por galaxia) en «Mapa galáctico» (online) y en la pestaña Galaxia (demo). Cada una de las 5 galaxias tiene su forma (brazos, enrollamiento, color). Arrastrar para girar, rueda para acercar, pulsar un sistema para explorarlo (online rellena galaxia/sistema y consulta el sector).
- Los 1.000 sistemas tienen posición fija: recorren los brazos de dentro afuera, así que los sistemas consecutivos son vecinos.
- **Flotas en vuelo** como trayectorias en arco con estela, punto brillante y cuenta atrás: ataque (rojo), conquista (carmesí), espionaje (violeta), transporte (verde), colonización (dorado). Las que cruzan a otra galaxia se indican con «↔ Galaxia N».
- **Alerta roja**: barra fija con la flota hostil más próxima (naves, origen, destino, cuenta atrás), viñeta roja pulsante y alarma si el sonido está activo.
- La salida estimada se calcula como `llegada − (regreso − llegada)`; el servidor sigue siendo la única fuente de verdad.

## Alpha 0.9.4 · Escombros visibles
- Los campos de escombros aparecen como nubes de fragmentos con destellos alrededor del planeta en el planetario del sistema y en su carta (etiqueta «ESCOMBROS» y cantidades).
- Las misiones de reciclaje se muestran en el mapa galáctico (gris metálico) y en Operaciones.
- `assets/hd/reciclador.webp` es una ilustración **provisional** generada con el propio motor; pendiente de arte pintado definitivo al nivel del resto del catálogo.

## Alpha 0.9.5 · Identidad visual por raza
- Catálogo del astillero filtrado por la raza del imperio, con nombres propios; formularios de misión por rol.
- Ilustraciones provisionales de naves y defensas generadas por el motor según la estética de cada raza (cristal facetado, caparazón orgánico, geometría hexagonal).
- Estación orbital del planeta con forma propia por raza (cristales flotantes, vainas orgánicas, anillo hexagonal).
- Instalaciones con nombres propios; su arte es el Aster con gradación de color hasta disponer de ilustraciones definitivas. Ver `docs/razas-unidades.md`.
