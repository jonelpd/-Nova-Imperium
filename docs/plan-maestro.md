# Nova Imperium — Plan maestro

NovaRise Games · Alpha 0.1

Objetivo: estrategia espacial persistente inspirada en OGame, con identidad propia, exploración procedural, colonización y conquista.

## Fases
1. Diseño integral: base conceptual definida.
2. Universo: prototipo de cinco galaxias y 1000 sistemas por galaxia.
3. Desarrollo planetario: producción y edificios básicos; pendiente economía independiente.
4. Investigación: propulsión inicial.
5. Flotas: nave colonizadora inicial.
6. Exploración y colonización: prototipo local.
7. Combate y conquista: pendiente.
8. Imperios autónomos: pendiente.
9. Multijugador y diplomacia: pendiente.
10. Megaconstrucciones: pendiente.
11. Auditoría y optimización: pendiente.
12. Publicación e integración: index.html subido; activación de Pages y pruebas pendientes.

## Próxima versión
Mapa galáctico interactivo, economía por planeta, mejoras visuales y pruebas de guardado y colonización.

## Limitaciones
Prototipo local sin servidor; tiempos acelerados y economía compartida. No es todavía un universo multijugador.

## Alpha 0.2
- Publicado código de mapas universal y sectorial interactivos, 20 sistemas por sector.
- Economía, edificios, astillero y cola independientes por colonia.
- Migración del guardado v1: recursos y edificios anteriores se asignan al planeta natal; colonias existentes reciben dotación básica.
- Colonización con viaje temporizado y registro de flotas.
- Representaciones planetarias CSS y ajustes móviles.
- Pendiente: pruebas en navegador, migración real, órbitas gráficas, arte realista, despliegue confirmado y auditoría.

## Alpha 0.3 — primera iteración visual
- Texturas planetarias procedurales Canvas, iluminación y atmósfera.
- Fondos estelares y espirales galácticas.
- Órbitas animadas en sistemas explorados, con respeto a movimiento reducido.
- Paneles y navegación fija mejorados.
- Protección contra investigación duplicada entre colonias.
- Pendiente: pruebas de navegador y rendimiento móvil, ilustraciones de edificios y naves, árbol tecnológico ampliado y logotipo definitivo.

## Alpha 0.4 — Cartografía avanzada
- Estrellas seleccionables con posiciones deterministas, estados imperial/explorado/desconocido y selección destacada.
- Zoom 1–3x, arrastre con zoom y centrado.
- Nodos galácticos y cabecera móvil compacta con símbolos de recursos.
- Guardado anterior sin cambios.
- Pendiente: verificar despliegue, interacción táctil y colonización; arte profesional de edificios y naves, nebulosas avanzadas y distribución estelar plenamente orgánica.

## Alpha 0.5 — Identidad artística: infraestructura
- Siete ilustraciones SVG originales integradas sin dependencias externas: mina, extractor de cristal, refinería, central solar, laboratorio, astillero y nave colonizadora clase Arca.
- Tarjetas ilustradas, niveles destacados, botones de ancho completo y pestaña activa visible.
- Sin cambios en costes, producción ni formato de guardado.
- Verificación estática de los siete recursos y su integración; pendiente prueba visual en navegador y despliegue Pages.
- Próxima fase: ampliar tecnologías, flotas, combate y arte cinematográfico.

## Alpha 0.6 — Evolución tecnológica
- Once investigaciones imperiales (incluida la propulsión original) con requisitos y costes.
- Efectos activos: energía +25%, construcción -15%, propulsión de impulsos e hiperespacial, producción +15% y almacenamiento +50%.
- Astillero: Arca colonizadora, sonda, carguero, caza y fragata. Defensa: torreta láser y generador de escudo. Inventarios por planeta y estadísticas preparatorias.
- Vista universal sin espiral de fondo; cinco iconos diferenciados.
- Motor de tiempo ordenado cronológicamente para eventos de todos los planetas; compatibilidad con partidas y trabajos anteriores.
- Pruebas JavaScript aisladas: sintaxis, migración v1, finalización de órdenes antiguas y nuevas, investigación, flota, defensa, colonización, guardado y generación de vistas.
- Pendiente: pruebas en navegador/móvil y despliegue; misiones de nuevas naves, combate, efectos defensivos reales, arte específico y balance. Las investigaciones son desbloqueos únicos y no niveles repetibles.

## Alpha 0.6.1 — Arte hiperrealista: integración preparada
- Regla de aceptación del usuario: cada elemento nuevo debe incluir su imagen hiperrealista desde su incorporación. No añadir nuevas mecánicas visuales dejando sus ilustraciones para después.
- Pack HD preparado fuera del repositorio: 17 WebP optimizados (6 edificios, 5 naves, 2 defensas, 4 investigaciones). Carga diferida y manifiesto assets/hd/artwork.js; el juego conserva los gráficos anteriores mientras el manifiesto esté vacío.
- Código de integración publicado; las imágenes binarias todavía NO se han subido a GitHub. Se deben cargar los 17 WebP y reemplazar artwork.js en assets/hd/.
- Pruebas aisladas: sintaxis, rutas de edificios, naves, defensa e investigación con manifiesto activo, y gráficos anteriores con manifiesto vacío.
- Pendiente: 7 investigaciones sin arte propio (ingeniería, impulsos, hiperespacio, espionaje, armamento, escudos, blindaje), planetas, galaxias y recursos. No cerrar fase artística hasta integrar y comprobar en navegador.

## Alpha 0.6.2 — Activación de arte hiperrealista
- 24 ilustraciones WebP integradas y activadas en GitHub: 6 edificios, 5 naves, 2 defensas, 11 investigaciones.
- Seis tecnologías usan recortes de una composición, de menor resolución; ingeniería estructural tiene una ilustración individual.
- Los 24 hashes Git de los archivos coinciden con los calculados localmente. Prueba aislada del renderizado confirma las 24 rutas.
- Se conserva el formato de guardado y las mecánicas. Pendiente comprobar despliegue Pages y visualización en móvil.
- Pendiente arte de planetas, galaxias y recursos. Todo elemento nuevo deberá incluir arte integrado antes de cerrar su fase.

## Alpha 0.6.3 — Universo hiperrealista
- 20 recursos gráficos WebP adicionales (6 clases planetarias, 5 galaxias, 4 recursos, 4 fondos, 1 estrella recortada). Total: 44 imágenes activas, 1,33 MB adicionales.
- Imágenes en planeta activo, miniaturas, órbitas animadas, mapas universal y galáctico, recursos y vista imperial. La cartografía sigue siendo procedural; una ilustración se comparte por clase planetaria, no por planeta individual. Fondos decorativos, no nuevas mecánicas.
- HUD actualizado sin reemplazar las imágenes cada segundo. Modo de movimiento reducido y gráficos de reserva si falta el manifiesto.
- Integridad de los 20 archivos contrastada con SHA local. Pruebas JavaScript aisladas de rutas y compatibilidad del manifiesto. Pendiente comprobar ejecución visual en móvil y despliegue Pages.
- Se mantiene la regla: cada elemento nuevo incluye imagen hiperrealista integrada. Próxima fase funcional: misiones de flota, transporte y espionaje; combate y conquista después.

## Alpha 0.7 — Operaciones de flota (primera entrega)
- Centro de flotas e informes: transporte entre colonias propias mediante cargueros y reconocimiento planetario mediante sondas. Origen, destino, cantidad, combustible, tiempos de ida y vuelta; las naves quedan reservadas hasta regresar.
- Capacidad inicial de 1.000 unidades por carguero; entrega limitada por almacenamiento, sobrante de regreso y espera en órbita si no cabe en origen. Descarga posterior manual. Los viajes se procesan cronológicamente junto a construcción, investigación y colonización, incluso al volver al juego.
- Reconocimiento descubre sistemas y registra tipo planetario y, para colonias propias, recursos observados. No hay todavía espionaje de rivales, civilizaciones IA, combate, saqueos ni conquista militar.
- Se reutilizan las ilustraciones hiperrealistas ya creadas del carguero, la sonda y la tecnología de espionaje en las nuevas pantallas y sus informes; no se han añadido entidades sin arte. No se han generado imágenes nuevas en esta entrega. Se mantienen los 44 recursos gráficos y el guardado local anterior.
- Pruebas JavaScript aisladas: sintaxis, migración, carga inválida, límite de capacidad, despacho, reserva de unidades, entrega, retorno, reconocimiento durante ausencia, exceso de almacenamiento, descarga, recarga de informes y rutas de arte. Pendiente prueba integral en navegador móvil y confirmación de Pages.
- Próxima entrega: civilizaciones autónomas, con identidad visual propia e informes de inteligencia; después combate, saqueos y conquista. No cerrar la fase 0.7 completa hasta verificar estas funciones.
