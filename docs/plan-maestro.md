# Nova Imperium — Plan maestro

NovaRise Games · Cliente Alpha 0.7 / desarrollo técnico Alpha 0.8

Objetivo: estrategia espacial persistente inspirada en OGame, con identidad propia, exploración procedural, colonización y conquista.

## Dirección estratégica vigente — MMORTS y razas (7 de diciembre de 2026)

Requisito confirmado por el creador: Nova Imperium debe ser un juego web multijugador masivo persistente, inspirado en la experiencia de OGame, con elección de raza y asimetría estratégica inspiradas en StarCraft, pero con universo, nombres, arte y mecánicas propios. Esta sección prevalece sobre el orden histórico de fases que aparece más abajo.

### Experiencia de juego
- Registro e inicio de sesión; selección de universo, raza y nombre del imperio antes de fundar el planeta natal. Al volver, recuperar el mismo imperio; no escoger raza de nuevo en cada sesión. Una raza por imperio y universo inicialmente (propuesta).
- Universo compartido con tiempo de servidor: ocupación exclusiva de planetas, producción, investigaciones, colonización, misiones, comercio, espionaje y guerras persistentes incluso con el jugador desconectado.
- Objetivo de diseño: miles de conexiones simultáneas. Propuesta de validación escalonada: 100, 1.000, 5.000 y, si la capacidad y presupuesto lo permiten, 10.000 usuarios concurrentes. Son objetivos de pruebas, no capacidad demostrada. Universos independientes como unidades de aislamiento y expansión; evitar que dividir jugadores impida la interacción dentro de un universo.
- Civilizaciones NPC en el mismo modelo de propiedad y acciones que los jugadores, sin privilegios ocultos; protección de principiantes, alianzas, diplomacia y clasificaciones.

### Razas iniciales — propuesta creativa pendiente de balance y aprobación
| Raza | Identidad | Ventaja conceptual | Contrapartida |
|---|---|---|---|
| Terranos de Aster | Civilización humana industrial | Economía, logística y adaptación | Menor especialización extrema |
| Veyrathi | Civilización alienígena de energía y cristales | Investigación y escudos | Mayor coste de unidades avanzadas |
| Khar'Zul | Especie orgánica de mundos hostiles | Crecimiento y expansión | Menor eficiencia tecnológica avanzada |
| Nexari | Inteligencia sintética distribuida | Automatización y precisión | Dependencia energética |
Cada raza tendrá su propia identidad narrativa, arquitectura, naves, árbol tecnológico, habilidades y arte hiperrealista. Las cuatro son propuestas, no contenido implementado. Mantener roles viables y equilibrados, sin raza universalmente superior; no copiar facciones, diseños o nombres de otros juegos. Reutilizar el catálogo humano existente cuando corresponda. Ninguna raza se publicará sin su arte integrado.

### Arquitectura técnica obligatoria antes del PvP
- GitHub Pages puede mantenerse como cliente estático. El servidor autoritativo valida cada acción; localStorage solo para preferencias o modo de demostración separado, nunca como fuente de recursos o propiedad en partidas competitivas.
- API autenticada, base de datos transaccional persistente con universos, cuentas, razas, imperios, planetas, recursos, inventarios, investigaciones, misiones, eventos e informes. Restricciones únicas para propiedad planetaria y transacciones atómicas para evitar doble gasto/colonización.
- Reloj del servidor, cálculo de producción por tiempo transcurrido, cola durable de eventos con trabajadores, reintentos idempotentes, recuperación tras reinicio. No simular todos los planetas por segundo ni enviar el universo entero a cada cliente.
- Actualizaciones en tiempo real de eventos relevantes por jugador, imperio, alianza o sector mediante suscripciones limitadas; reconexión con sincronización de estado. Combates estratégicos resueltos en el servidor al llegar las flotas, no necesariamente combate táctico en directo.
- Autorización de lectura y escritura, visibilidad limitada por espionaje, protección antiabuso, límites de peticiones, copias de seguridad y pruebas de restauración. Observabilidad, métricas de concurrencia, latencia, tasa de errores y retraso de eventos; pruebas de carga realistas y evaluación de costes.
- Separar entornos de desarrollo, pruebas y producción. No importar automáticamente recursos de partidas locales a un universo competitivo; conservar la Alpha local como modo de pruebas y definir migración legítima antes de lanzamiento.

### Nuevo orden de desarrollo
1. Alpha 0.8: especificación de servidor, modelo de datos, reglas de razas y selección inicial; elección de infraestructura y presupuesto.
2. Autenticación, creación de imperio y asignación planetaria segura en un universo compartido.
3. Migración de economía, construcción, investigación, flotas, colonización e informes al servidor; sincronización en tiempo real.
4. Civilizaciones autónomas, espionaje de rivales, comercio y combate autoritativo; conquista con reglas de protección.
5. Alianzas, diplomacia, clasificación y expansión de universos.
6. Seguridad, recuperación, pruebas de concurrencia escalonadas, balance entre razas y beta pública.

Estado actual: Alpha 0.7 es un prototipo local de un jugador; no existe todavía servicio multijugador verificado ni selección de raza. Esta actualización del plan no altera el código del juego ni crea infraestructura. La prioridad es construir la base compartida antes de extender las mecánicas competitivas locales.

## Fases históricas (orden original)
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

## Alpha 0.9 · "Horizonte Vivo" (10 de diciembre de 2026)
Capa visual inmersiva en `assets/fx/` (ver `docs/experiencia-visual.md`): planeta en tiempo real por WebGL, fondo espacial vivo, sistema solar iluminado, intro hiperespacial y sonido ambiental opcional. No cambia reglas, guardado ni backend.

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

## Alpha 0.8 — Primera entrega de arquitectura multijugador
- Esquema PostgreSQL privado en backend/schema.sql: universos, razas, imperios, planetas, economía, edificios, investigación, inventario, comandos, eventos e informes. Fundación transaccional y mapa determinista compatible con coordenadas del prototipo.
- Catálogo provisional de cuatro razas y multiplicadores en backend/races-draft.json. Razas deshabilitadas hasta completar arte y balance.
- Contrato de API, seguridad, concurrencia y criterios de carga en docs/arquitectura-multijugador.md. Pruebas SQL preparadas en backend/schema-test.sql.
- Comprobaciones en JavaScript: catálogo, protección RLS declarada y equivalencia matemática del hash en los 50356 planetas previstos (8451 terrestres). SQL aún no ejecutado en PostgreSQL. No hay API ni infraestructura dedicada activa.
- Cliente Alpha 0.7 y 44 ilustraciones sin modificaciones; no se ha contratado infraestructura ni tocado otros proyectos. Próximo: entorno de desarrollo aislado, ejecutar pruebas SQL y de concurrencia, autenticación e interfaz de elección de raza con ilustraciones propias.

## Alpha 0.8.1 — Identidad visual y selección preliminar
- Cuatro retratos hiperrealistas originales recortados de una composición 2x2, optimizados WebP e integrados en razas.html y el manifiesto (48 imágenes). La pantalla permite elegir raza y previsualizar nombre imperial, ventajas y contrapartidas. Enlace desde Alpha 0.7; no modifica localStorage ni funda un imperio real.
- Catálogo de razas actualizado con rutas de retratos. Las razas siguen deshabilitadas en servidor hasta completar arte específico, balance y autenticación.
- Script backend/run-schema-tests.sh preparado para PostgreSQL desechable. Rechaza una base que ya contenga el esquema nova. La ejecución SQL se ha validado posteriormente mediante CI; no hay servidor dedicado. Pendientes: pruebas reales, alta autenticada, arte de unidades/edificios propios de raza, selección conectada a servidor y pruebas en navegador.

- CI: workflow `.github/workflows/mmo-database.yml` creado para ejecutar esquema y pruebas secuenciales en PostgreSQL 16 desechable de GitHub Actions. Ejecución asociada al commit e2bd9ebfc99effcbaafd42a4f0040f2421c5132a confirmada como completada con éxito mediante GitHub Actions. Pasan el esquema y las aserciones secuenciales; las pruebas concurrentes quedan pendientes.

## Alpha 0.8.2 — API autenticada y pruebas simultáneas
- API WSGI candidata, validación de identidad mediante proveedor Auth, listado de imperios propios y fundación transaccional; rol de base de datos restringido. No desplegada.
- CI ampliada con ocho solicitudes simultáneas de dos cuentas, disputa del último planeta, reintentos y controles de acceso. Autenticación simulada únicamente en pruebas; resultado de CI pendiente de confirmar.
- No se modifica la demo ni se introducen entidades visuales. Pendiente entorno dedicado, registro e inicio de sesión reales, pruebas con proveedor Auth y conexión del cliente; razas deshabilitadas fuera de pruebas hasta completar arte y balance.

- CI 0.8.2: primera ejecución 47929553697 superó esquema y pruebas secuenciales, pero falló al instalar psycopg-binary 3.2.9 por incompatibilidad con Python del runner. Se fijó la versión 3.3.9 (commit 901dbba8c9991357f6f1fd2a5a3d31b735c2b523); ejecución de corrección 47929750804 completada con éxito; las pruebas API y de concurrencia inicial pasaron.

## Alpha 0.8.3 — Estado privado e aislamiento de cuentas
- Endpoint GET /v1/empires/:id/state: planeta, saldo persistido, edificios, reloj del servidor y protección inicial. Es una instantánea almacenada, no producción multijugador activa.
- RLS reforzada para imperios, economía y edificios mediante identidad transaccional establecida por el servidor autenticado; no se acepta identidad del cuerpo. El rol sigue siendo de backend de confianza, no de navegador.
- Pruebas añadidas: intento de leer imperio ajeno, rol sin identidad, acceso limitado a recursos propios y lote de 100 fundaciones distintas con hasta 16 hilos. Autenticación simulada; ejecución 47932139350 completada con éxito. No es una prueba de 100 usuarios conectados en tiempo real.
- Sin cambios en la demo, 48 imágenes ni razas habilitadas; pendiente servidor dedicado y autenticación real.

## Alpha 0.8.4 — Producción persistente calculada en servidor
- Nueva función PostgreSQL SECURITY INVOKER para proyectar saldos desde el último instante persistido hasta el reloj de servidor. API de estado devuelve saldo, producción/hora, energía, eficiencia y capacidad; las lecturas no modifican balances ni requieren simular cada segundo todos los planetas.
- Base 120 metal, 80 cristal, 40 hidrógeno/hora por nivel; 100 energía por nivel solar, demanda 20 por nivel de mina, multiplicadores provisionales por raza y almacenamiento 100.000 por recurso. Sin límite temporal adicional al almacenamiento; se protege el saldo existente si supera el límite. Investigación energética, IA y terraformación aún no aplicadas en servidor.
- Pruebas SQL añadidas: acumulación offline, reloj anterior al último cálculo, falta de energía, energía parcial, multiplicadores, almacenamiento, lecturas sin doble abono y RLS. CI 47932655872 completada con éxito. Próxima etapa: liquidación transaccional antes de gastar o modificar tasas, cola de construcción y eventos. No se ha desplegado infraestructura ni alterado demo local, razas o 48 imágenes.

## Alpha 0.8.5 — Construcción planetaria autoritativa
- backend/construction.sql añade órdenes idempotentes, una obra simultánea por planeta, coste y duración calculados por servidor, liquidación de producción previa al gasto y finalización cronológica. GET state sincroniza las obras vencidas y devuelve la cola activa; no se necesita conexión continua del jugador. La finalización es diferida hasta consulta/orden, no existe aún trabajador global en tiempo real.
- Seis edificios existentes: metal, cristal, hidrógeno, solar, laboratorio, astillero. Costes de prototipo y multiplicadores de tiempo por raza; nivel máximo provisional 20, sujeto a capacidad de almacenamiento y balance. No se añaden entidades ni imágenes; se mantienen 48 ilustraciones y demo local.
- RLS restringe mutaciones a cuenta autenticada del servicio; el rol de backend ahora puede actualizar balances y edificios propios, nunca se expone al navegador. Pruebas añadidas de doble envío, cola ocupada, coste, rechazo de acceso ajeno, falta de recursos, finalización única y producción antes/después de la obra. CI 47936041681 completada con éxito tras separar inserción inicial y actualización de niveles para respetar RLS.
- Próxima fase: ejecución de eventos independiente de solicitudes y tecnología, después astillero y flotas. Infraestructura dedicada, Auth real y pruebas de capacidad masiva siguen pendientes.

## Alpha 0.8.6 — Trabajador autónomo de eventos (construcción)
- backend/worker.py procesa construcciones vencidas sin llamadas de jugadores; consulta limitada de eventos debidos, transacciones por imperio, bloqueo compartido con API, reintentos y parada ordenada. Se reutiliza sync_construction para evitar dos motores de finalización. No procesa todavía investigación, flotas, NPC ni combate.
- Rol nova_event_scan con lectura limitada de eventos vencidos y cuentas; el trabajador cambia al rol de servicio y fija identidad por transacción. Credenciales separadas y nunca públicas. No hay servidor activo; el proceso se ejecutará al instalar la infraestructura.
- Pruebas añadidas: ejecución sin consulta de jugador, dos trabajadores concurrentes, bloqueo por API, evento futuro intacto, rollback ante evento defectuoso y recuperación tras reinicio. CI 47937350365 completada con éxito.
- Oracle Cloud queda pendiente hasta que el creador confirme que ha creado su cuenta; no se contratan servicios ni se toca la demo local. 48 imágenes conservadas; no se introducen entidades visuales. Próximo: trasladar las 11 investigaciones existentes y su efecto económico al servidor, con la misma cola de eventos.

## Alpha 0.8.7 — Investigación imperial
- Catálogo de 11 tecnologías originales, requisitos de laboratorio y dependencias, coste, duración por raza, una investigación imperial a la vez y cola compartida por planeta. Órdenes idempotentes y RLS de cuenta. Worker descubre investigaciones vencidas, motor común ordena obras e investigación por fecha.
- Efectos activos en servidor: energía +25%, ingeniería -15% construcción, IA +15% producción, terraformación +50% almacenamiento. Antes de cambiar tecnología, liquidación de todos los planetas con tasas antiguas. Propulsión, espionaje, armamento, escudos y blindaje quedan registrados para futuras flotas y combate, aún sin sus efectos operativos. 48 ilustraciones existentes conservadas.
- CI añade pruebas de requisitos, reintento, cola, acceso ajeno, finalización por worker y producción por tramos. CI 47938217915 completada con éxito. Oracle pendiente de aviso del creador; no se contratan servicios. Próximo astillero y flotas.

## Alpha 0.8.8 — Astillero y defensa persistentes
- Catálogo de cinco naves y dos defensas, costes/requisitos/estadísticas del prototipo y fabricación de 1–100 unidades por lote. Una cola de fabricación independiente por planeta; tiempo lineal por lote y entrega completa al vencimiento (decisiones provisionales). No se aplica multiplicador racial de construcción a fabricación por ahora. Descuento de recursos atómico, idempotencia, inventario privado y worker compartido.
- Las siete unidades conservan su arte existente; 48 ilustraciones y demo sin cambios. No se crean nuevas clases. Las estadísticas militares se registran pero no se resuelven batallas todavía. Pruebas API de requisitos, cantidades, doble envío, coste, inventario, defensa, worker concurrente y acceso ajeno. CI 47939492621 completada con éxito.
- Oracle pendiente de aviso del creador. Próximo: misiones, transporte, espionaje y colonización autoritativa. Sin servidor público ni autenticación real desplegados.

## Alpha 0.8.9 — Transporte espacial persistente (primera entrega)
- Transporte entre planetas propios: hasta 1.000 cargueros por misión, capacidad 1.000 unidades por carguero, combustible y duración calculados por servidor; propulsión y multiplicadores raciales de viaje; 20 misiones activas por imperio como límite provisional. Reserva atómica de naves/carga y dos eventos de llegada/regreso persistentes. Se conserva la fórmula de distancia del prototipo.
- Descarga al llegar hasta capacidad, retorno de excedentes y espera orbital si origen lleno; reintento de descarga idempotente. Informes privados de llegada/regreso. Motor común y worker autónomo; sin operaciones entre imperios todavía. Las colonias propias adicionales se crean como fixtures de prueba hasta implementar colonización; no hay transferencia de propiedad en esta etapa.
- Pruebas nuevas: validación, reintento, reserva, dos eventos vencidos, dos workers, excedentes, espera, descarga y privacidad. CI 47941561740 completada con éxito. Sin nuevas entidades visuales; se mantienen 48 imágenes y demo individual. Oracle pendiente de aviso. Próximo: colonización segura con carreras por planeta, reconocimiento/espionaje, luego PvP.

## Alpha 0.9.0 — Colonización de planetas libres
- Expediciones con arca, propulsión requerida, 150 hidrógeno, tiempos del prototipo con bonificación de raza. Consumo de arca solo si funda colonia; si pierde la disputa, regresa sin reembolso de combustible. Recursos iniciales 500/250/100 y cuatro edificios nivel 1. Límite provisional de 20 expediciones activas por imperio (separado de transportes). Se mantiene toda la ilustración existente.
- Sector autenticado devuelve coordenadas orbitales, tipo, id y ocupación (sin datos privados de rivales). No se exige reconocimiento previo hasta implementar exploración del servidor. Colonización excluye gaseosos, ocupados y otros universos. Prioridad de llegada programada entre expediciones comprometidas, desempate estable por UUID; bloqueo por destino y función de arbitraje de solo lectura SECURITY DEFINER con search_path fijo y validación de cuenta. Un planeta puede ser ocupado por fundación natal antes de la llegada, en cuyo caso el arca vuelve. Reintento si contendiente anterior sigue pendiente; no se ejecutan batallas ni conquista. Auditoría del rol de arbitraje antes de producción.
- Pruebas: lanzamiento duplicado, dos imperios en disputa, intento de resolver llegada posterior primero, workers concurrentes, recursos iniciales, retorno, mapa y privacidad. CI 47942809559 completada con éxito. Oracle queda pendiente de aviso; no se contratan servicios. Próximo: reconocimiento y espionaje.

## Alpha 0.9.1 — Reconocimiento y espionaje persistentes
- Sondas 1–100, coste/velocidad del prototipo y multiplicadores raciales, investigación requerida y propulsión para cambio de galaxia. Hasta 20 misiones espía activas por imperio como límite provisional separado. Reserva, llegada y regreso autónomos, informes privados y registro de sistemas explorados. No hay pérdidas de sondas ni contraespionaje todavía.
- Información escalonada provisional: 1 sonda tipo/ocupación/nombre y raza si no protegido; 2–4 también recursos persistidos aproximados a centenas inferiores con fecha del saldo; 5+ también inventario estacionado confirmado. No incluye flotas en vuelo, investigación, rutas, datos personales ni saldos futuros. Protección inicial de 72h limita informe rival a tipo/ocupación. Snapshot de estado confirmado al observar, no reconstrucción histórica del rival; eventos pendientes del rival pueden no estar reflejados. Función SECURITY DEFINER de lectura restringida a misión propia vencida no resuelta; revisar permisos antes de producción. Colonización todavía no exige exploración previa.
- Pruebas: autorización, tecnología, cantidad, reintentos, protección, tres niveles de información, retorno único, exploración privada y privacidad de informes. CI 47943858840 completada con éxito. 48 ilustraciones y demo local conservadas; no se contratan servicios, Oracle pendiente. Próximo: preparación del motor de combate y protección de jugadores.

## Alpha 0.9.2 — Motor de combate aislado
- backend/combat.py: resolución determinista por clases, hasta seis rondas simultáneas, daño repartido proporcionalmente a unidades vivas, escudos recargados cada ronda y daño de casco acumulado por clase. Resultados: victoria atacante, victoria defensora, empate o destrucción mutua. Sin aleatoriedad y sin bucle por nave. Conservación de unidades; no se permite desplazar defensas planetarias.
- Siete unidades del catálogo real; bonificaciones provisionales armamento +10% ataque, blindaje +10% casco, escudos +20% escudo, Veyrathi +15% y Khar'Zul -5% de escudo multiplicativos conforme al catálogo racial. Cálculo entero de precisión fija, límites de un millón de unidades por clase. No se aplica reparación entre rondas, no hay fuego rápido, botín ni conquista. Daño sobrante de una clase no se redistribuye durante la ronda. Balance pendiente.
- Pruebas automatizadas: escenarios conocidos, 1.000 enfrentamientos aleatorios reproducibles, conservación, orden de entrada, límites, tecnologías, paridad de catálogo racial y de PostgreSQL. CI 47945035470 completada con éxito. No se exponen rutas API de ataque ni se modifican inventarios reales. Las 48 ilustraciones y demo local permanecen intactas. Oracle pendiente de aviso del creador.
- Próxima fase: integración transaccional de ataques y retorno, protección de 72h al lanzamiento y llegada, arbitraje cronológico entre imperios, informes de ambos bandos, antes de habilitar PvP. Diseñar bloqueo ordenado por imperio y tratamiento de eventos vencidos del defensor; no reutilizar sin revisión el procesamiento unipersonal.

## Alpha 0.9.3 — Expediciones militares (candidato restringido)
- Ataques de cazas/fragatas con cargueros opcionales; 1–1.000 unidades, 5 expediciones activas provisionales. Propulsión, combustible, reserva, viaje y retorno. Protección de ambos imperios al lanzar y al llegar, sin botín ni conquista. API desactivada por defecto (NOVA_PVP_ENABLED=1 solo entorno autorizado de pruebas).
- Trabajador militar separado en privilegios (nova_battle_worker), motor Python validado, locks de ambos imperios, barrera de eventos vencidos, sincronización hasta llegada, prioridad entre ataques pendientes por llegada y UUID, aplicación atómica de pérdidas y dos informes privados. No se habilita público antes de auditoría de cronología, concurrencia y permisos. Durante resolución una consulta puede devolver 409 temporal; reintentar. No existe aún recuperación de eventos militares defectuosos más allá de reintentos; si falla un ataque vencido bloquea ambos imperios hasta corregir. Los inventarios se limitan a un millón por clase en motor de combate; falta política de crecimiento global.
- Pruebas añadidas de protección, flag, permisos, reserva idempotente, dos workers, retorno, informes y aislamiento. CI 47946226084 completada con éxito; recuperación y cierre de admisiones validados en CI 47946360377. Sin nuevas unidades ni cambios gráficos; Oracle pendiente de aviso. Próximo: validar integración y endurecer cronología, saqueo, interfaz online y despliegue privado.

- Corrección preventiva 0.9.3: el flag solo controla nuevos lanzamientos; el worker sigue drenando ataques existentes. Nueva prueba de protección reactivada durante el viaje y recuperación con flag cerrado.

## Alpha 0.9.4 — Botín de guerra y descarga orbital
- Solo victoria decisiva con cargueros supervivientes: capacidad 1.000 unidades por carguero, saqueo máximo 50% de cada saldo proyectado al instante de llegada. Distribución inicial en tercios, redistribución de espacio sobrante en orden metal/cristal/hidrógeno. Reglas provisionales; no captura edificios ni planetas. Descuento atómico en la misma transacción de combate y almacenamiento del botín en la expedición. Informe de botín a ambas partes.
- Regreso descarga hasta el límite del almacén; excedente queda en órbita con toda la flota reservada hasta descarga completa. Orden unload_loot idempotente, disponible aunque nuevos ataques estén desactivados. Sin captura ni pérdida de propiedad de planetas. Pruebas de reparto, concurrencia, conservación, exceso, privacidad y recuperación; CI 47947343765 falló por ambigüedad de columna result en retry_loot, corregida en a8cbc064; CI 47948126930 completada con éxito. PvP cerrado por defecto, no desplegado. Sin nuevas unidades ni imágenes; 48 ilustraciones conservadas. Próxima fase: endurecimiento de operaciones entre imperios y especificación de conquista (migración de eventos/propiedad, protección y límites), antes de activar captura.

## Alpha 0.9.5 — Conquista restringida de colonias
- Orden explícita conquer, protegida por NOVA_PVP_ENABLED y NOVA_CONQUEST_ENABLED, ambas desactivadas por defecto. Solo colonias no natales y victoria decisiva con fragata superviviente; no saqueo en misión de conquista. El ganador conserva edificios y saldo liquidado con tasas del defensor al instante de llegada; investigación sigue vinculada al imperio original; fuerzas supervivientes regresan. Protecciones de 72h del combate siguen aplicándose.
- Transferencia conservadora: no se captura si existen órdenes pendientes del defensor en esa colonia, transportes vinculados, sondas/arcas salientes o cualquier otra expedición militar vinculada. Si no se cumplen condiciones, se informa del motivo y la flota regresa; las bajas de combate sí se mantienen. No se cancelan ni transfieren órdenes ajenas. Función interna solo accesible desde transacción de combate privilegiada. Sin nuevas unidades ni cambios gráficos.
- Pruebas: doble bandera, planeta natal, fragata, permisos, repetición, captura bloqueada por construcción pendiente, transferencia de saldo/edificios, retorno, RLS y workers concurrentes. CI 47948448039 completada con éxito. Auditoría de cronología/privilegios y balance necesarias antes de abrir PvP. No hay integración cliente ni servidor público todavía. Próximo: NPC y clasificación, tras validar esta entrega.

## Alpha 0.9.6 — Civilizaciones autónomas (primera entrega)
- NPC reales sin cuenta humana, uno por raza habilitada y universo mediante seed_npcs (administrador, idempotente). Mismos recursos iniciales y edificios que un jugador, asignación exclusiva de planeta terrestre en extremo del mapa. Cuatro perfiles deterministas: economía, ciencia, expansión e industria; plan finito de inversiones y fabricación de defensas/naves. No usa IA generativa ni servicios de pago.
- Reutiliza órdenes de construcción, investigación, fabricación y sincronización; identidad NPC válida solo bajo propietario de esquema en función interna; rol nova_npc_worker exclusivo, no accesible a API. Hasta una orden por NPC cada 30 segundos, lotes limitados, locks, agenda persistente. NOVA_NPC_ENABLED=1 habilita decisiones, por defecto solo termina órdenes pendientes. No se crean NPC automáticamente al desplegar, se requiere siembra administrativa. No hay colonización/ataques/diplomacia NPC todavía; humanos tampoco pueden atacar NPC. Las 48 ilustraciones existentes permanecen intactas; los perfiles usan las razas existentes.
- Pruebas: siembra idempotente, separación de identidades, bloqueo de falsificación, coste real, concurrencia, pausa, finalización, investigación y fabricación. CI 48026948635 completada con éxito. Próximo: expansión NPC, clasificación pública limitada y revisión de seguridad. Oracle pendiente de aviso, sin despliegue ni gastos.

## Alpha 0.9.7 — Expansión NPC y clasificación galáctica
- NPC colonizan mediante la misma cola, coste de 150 hidrógeno, arca, propulsión y arbitraje por llegada que humanos. Búsqueda de planetas libres en la galaxia natal, radio de cinco sistemas; una expedición activa, hasta tres planetas totales para Khar'Zul y dos para otros perfiles, límites provisionales. Sin construcción en nuevas colonias por NPC todavía ni ataques NPC. El arbitraje privado de NPC no se concede a API. Completa expediciones aceptadas con planificación apagada.
- Clasificación autenticada GET /v1/universes/:id/ranking, 100 primeros por universo, instantánea cada cinco minutos cuando worker la procesa. 500 puntos por planeta, 100 por nivel de edificio, 150 por nivel tecnológico y suma de costes de unidades/100 redondeada al entero inferior (incluye flotas en vuelo y espera orbital). No puntúa recursos sin gastar ni órdenes pendientes. Empates por UUID interno estable; solo nombre, raza, tipo NPC y total visible, sin UUID de cuenta, rutas ni inventario. Recalculo acotado a un universo por ciclo, requiere prueba de carga. Ranking provisional, no hay temporadas.
- Pruebas: NPC consume combustible y arca, recuperación con bandera apagada, arbitraje anterior conservado, puntos de nave durante viaje, crecimiento tras colonizar, refresco, privacidad, orden y cierre de universo. CI 48028145513 completada con éxito. Sin nuevas clases ni imágenes; 48 ilustraciones y demo local conservadas. Próximo: comercio y alianzas, interfaz online y auditoría integral antes de publicación. Oracle pendiente de aviso del creador, sin gastos.

## Alpha 0.9.8 — Mercado intergaláctico (trueque)
- Ofertas de intercambio de metal, cristal e hidrógeno entre humanos del mismo universo, cantidades 1–100.000, recursos distintos, máximo diez ofertas abiertas por imperio. Precio libre y compra completa, sin comisión, sin dinero real ni NPC. Reserva inmediata del recurso ofrecido en depósito; aceptación y cancelación idempotentes. Intercambio instantáneo entre planetas natales (no colonias, sin viaje por ahora), con validación de saldos y espacio de ambos almacenes, locks ordenados de ambos imperios, barrera de combate y sincronización al mismo instante. Fallo revierte toda la operación. Si almacén lleno, cancelación espera espacio y depósito se conserva. Sin caducidad automática ni compras parciales todavía. Informes privados para ambas partes.
- GET mercado muestra hasta 100 ofertas abiertas por orden de creación a miembros del universo; nombre público, cantidades y marca propia, no saldos, cuentas ni rutas. Funciones SECURITY DEFINER estrechas sin acceso directo a tabla; NOVA_MARKET_ENABLED=1 solo pruebas, por defecto no se crean/aceptan ofertas, cancelación sigue disponible. Requiere auditoría antiabuso, límites de ratios/transferencias entre cuentas, paginación y política de protección antes de lanzamiento competitivo. Sin nuevas unidades ni imágenes; recursos existentes. CI 48031104457 completada con éxito. Próximo: alianzas y diplomacia. Oracle pendiente de aviso, sin despliegue ni gastos.

## Alpha 0.9.9 — Alianzas galácticas (primera entrega)
- Alianzas humanas por universo, nombre único y etiqueta 2–6 caracteres, un imperio por alianza, máximo 50 miembros y 100 solicitudes pendientes por alianza, una solicitud por imperio. Fundación, solicitud, aceptación/rechazo, retirada, salida, expulsión, ascenso/descenso, transferencia de liderazgo y disolución solo por líder sin otros miembros. Líder, oficial (gestiona solicitudes) y miembro. Idempotencia y lock breve por universo exclusivamente para membresía, sin bloquear economía. Sin coste de fundación por ahora.
- Directorio autenticado de 100 alianzas por etiqueta, consulta privada de miembros y solicitudes solo para líder/oficial, sin identificadores de cuenta ni recursos. Tablas privadas y funciones acotadas con validación de identidad. NOVA_ALLIANCE_ENABLED=1 solo pruebas, por defecto deshabilitada creación y gestión; salida, retirada y disolución permitidas en universos abiertos. No hay pactos, guerras ni protección militar entre aliados todavía; no habilitar PvP público antes de integrarlos y auditar. Sin ranking colectivo ni chat. Pruebas de ciclo completo, concurrencia, idempotencia, rangos y privacidad. CI 48034522637 completada con éxito. Próximo: diplomacia y bloqueo de agresiones entre aliados, clasificación colectiva. Oracle pendiente de aviso, sin despliegue ni gastos, 48 ilustraciones conservadas.

## Alpha 1.0.0 — Diplomacia y clasificación colectiva
- Líderes de alianzas humanas pueden proponer pactos bilaterales, aceptar/rechazar/retirar propuestas, declarar guerra desde neutralidad y negociar paz que se convierte en pacto. Pacto mínimo 24h antes de terminarlo unilateralmente, máximo 100 relaciones por alianza. Neutralidad y guerra permiten PvP existente; guerra no elimina protección inicial ni añade bonificaciones. Protección entre miembros de una misma alianza y alianzas con pacto al lanzamiento y resolución; ataques ya en vuelo regresan sin bajas/botín cuando se establece protección, sin reembolso de combustible.
- Membresía, diplomacia y decisión militar comparten lock breve por universo; cambios esperan si hay batallas vencidas pendientes, para evitar retroactividad. Conservador, requiere pruebas de carga y futura optimización. Salir/disolver puede eliminar protección; falta periodo de gracia contra abuso de membresía. NOVA_DIPLOMACY_ENABLED=1 solo pruebas, reglas protectoras siempre vigentes. Ranking colectivo top 100, suma de puntos completos de todos los miembros (no solo top 100 individual), misma instantánea de cinco minutos. Sin chat ni defensa conjunta; no se habilita PvP público antes de auditoría. Pruebas de ciclo diplomático, rangos, protección en vuelo, batalla pendiente y puntuación colectiva. CI 48035668822 completada con éxito. Sin nuevas unidades ni gráficos; 48 ilustraciones conservadas. Próximo: interfaz online y auditoría/deployment privado, Oracle pendiente de aviso, sin gastos.

## Alpha 1.0.1 — Centro de mando online (cliente inicial)
- online.html separado de la demo local, acceso por correo y contraseña mediante proveedor Auth HTTPS, registro con verificación de correo, sesión solo en memoria (reingreso al recargar), selección de imperios existentes, universo y raza habilitados por API, fundación real y lectura de estado del servidor. Sin cuenta simulada ni importación local. Configuración pública online/config.mjs deshabilitada por defecto; no incluye URL real ni claves. No crear proyecto Auth ni reutilizar otros proyectos sin autorización. El servidor actual sigue verificando identidad; no se confía en claims del cliente. Sin dependencias JS externas, sin guardar tokens ni contraseñas, texto dinámico mediante textContent. CSP básica; restringir connect-src a orígenes concretos antes de producción.
- Panel de solo lectura: planetas, recursos, producción, energía, edificios, inventario, investigación y recuentos de operaciones/informes; refresco manual. Reutiliza 48 ilustraciones. No se conectan aún las órdenes de juego ni actualizaciones realtime; sin recuperación de contraseña en esta entrega. Las pruebas Node simulan respuestas de red y validan configuración, aislamiento credenciales, sesión, errores y fundación; no sustituyen prueba navegador/servicio real. CI 48036736662 completada con éxito. Próximo: órdenes online y despliegue privado, revisión de seguridad, carga y sincronización. Oracle pendiente de aviso. Sin gastos.

## Alpha 1.0.2 — Gestión imperial interactiva
- Cliente online permite construir/mejorar seis edificios, investigar once tecnologías y fabricar siete clases de naves/defensas (lotes de 1–100). Catálogo autenticado GET /v1/catalog desde tablas reales; costes de edificios calculados con fórmula entera exacta, catálogo para otras órdenes, disponibilidad orientativa basada en la última instantánea. Servidor valida costes, requisitos y colas. Selección de planeta actualiza también investigación. Progreso local basado en hora del servidor y reloj monotónico, no da por terminada una orden hasta nueva lectura; actualización manual tras vencimiento, automática tras aceptación. Sin polling continuo ni cambios en demo.
- Orden con UUID inmutable y reintento explícito de misma carga si respuesta incierta, en memoria durante sesión; no se reenvía una orden aceptada por fallo de refresco. Si se recarga o cierra sesión se pierde identificador local pendiente: consultar estado antes de reenviar, persistencia segura pendiente. Sin actualización optimista de saldo. Portal deshabilitado hasta conectar infraestructura. Sin nuevas unidades ni gráficos; 48 ilustraciones conservadas. Pruebas Node de costes, progreso, validación de payload y reintento; API catálogo y regresión SQL. CI 48039622065 completada con éxito. Próximo 1.0.3 operaciones galácticas, 1.0.4 comunidad, 1.0.5 despliegue privado, 1.0.6 auditoría integral y carga, 1.1 beta condicionada a validación. Oracle pendiente de aviso, sin gastos.

## Alpha 1.0.3 — Mapa y operaciones galácticas online
- Mapa por sectores de 5 galaxias y 1.000 sistemas, órbitas y tipos reales desde API, marca propio/libre/ocupado y reconocimiento; reutiliza imágenes de planetas. Formularios con origen seleccionado, destino consultado y confirmación de colonización, reconocimiento, transporte, ataque y conquista; descarga de carga/botín retenido. Validación estricta, UUID de reintento y carga inmutable, identificadores de planetas como texto, sin costes ni tiempos enviados al servidor. GET /v1/features informa banderas militares; protección diplomática, inicial y requisitos se validan en backend.
- Lista de misiones activas, cuenta atrás estimada, descarga orbital, informes privados expandibles (JSON legible de primera versión), actualización manual o tras orden aceptada. No modifica demo local. No mapa animado aún ni notificación realtime ni cotización exacta previa al lanzamiento. Portal cerrado hasta infraestructura, CI 48041571592 completada con éxito. Pruebas de límites, flags, rutas, tipos y payloads, regresión PostgreSQL. Próximo 1.0.4 comunidad y mercado, 1.0.5 despliegue privado, 1.0.6 auditoría/carga. No se han añadido entidades gráficas nuevas ni gastos; 48 ilustraciones conservadas.

## Alpha 1.0.4 — Comunidad galáctica online
- Mercado de trueque con publicación, aceptación y cancelación; directorio de alianzas, fundación, solicitudes, rangos, expulsión, transferencia, salida y disolución. Diplomacia de líderes, pactos, guerra y paz, clasificación individual y colectiva con fecha de instantánea. Consultas bajo demanda, no polling; tras aceptar cualquier orden se invalida panel social y se consulta explícitamente de nuevo. Banderas sociales en GET /v1/features; permisos y operaciones siguen validados en servidor. Confirmación de acciones sensibles, UUID conservado durante sesión. Sin datos ficticios. Reutiliza recursos y arte existente. Corregido contador de construcción que intentaba interpretar filas de misión sin data-job.
- Directorios y mercado limitados por API a 100 registros, sin paginación ni chat; no hay escudos de alianza personalizados ni nuevas entidades gráficas. Sin prueba de navegador real ni Auth público, portal desactivado. Pruebas de órdenes estrictas, permisos de presentación, rutas y flags, CI 48045230287 completada con éxito. Próximo 1.0.5 preparación del despliegue privado (sin crear servicios hasta aviso del creador), 1.0.6 auditoría integral y escalabilidad, 1.1 beta condicionada. Mantiene demo y 48 ilustraciones. Sin gastos.

## Alpha 1.0.5 — Infraestructura privada reproducible (candidato)
- Paquete deploy/ para VM Ubuntu 24.04/PostgreSQL 16, Gunicorn 27.0.1 con API local 2 procesos × 4 hilos, worker separado systemd, roles LOGIN dedicados sin privilegios de administrador y peer por socket Unix. Instalación desde cero de 18 scripts SQL ordenados sin fixtures de prueba; rechaza esquema/roles existentes. Universo alpha en development y razas apagadas. Plantilla Nginx HTTPS con allowlist privada, límites por IP y tamaño; sin certificados/dominio reales. Backups diarios locales con checksum y ensayo de restauración a DB temporal; sin borrado automático, copia externa cifrada y retención pendientes. No se crea VM, Auth, dominio ni se abre puerto. Portal sigue cerrado. Sin gastos.
- CI de despliegue aislado: instalación, rechazo de reinstalación, logins reales restringidos, smoke HTTP, copia y restauración. Pendiente resultado. No comprueba peer/systemd/TLS/ARM64 ni Auth real hasta disponer de VM. No hay realtime ni pooling todavía; sincronización actual por lectura manual y órdenes. Objetivos 100/500/1.000/5.000/10.000 concurrentes requieren mediciones, no garantizados. Próximo 1.0.6 auditoría integral y escalabilidad, después despliegue privado cuando creador confirme Oracle, beta condicionada. Mantiene demo y 48 ilustraciones.

- Verificación 1.0.5: regresión MMO 48046074178 superada. Primer ensayo de despliegue bloqueado por coincidencia del rol CI con prefijo de guardia (corregido af4279d). Segundo ensayo 48046144953 pasó instalación, protección de reinstalación, logins y HTTP; copia generada con checksum correcto, restauración falló por cliente PostgreSQL de versión mayor. Se fijan herramientas 16 y se relanza ensayo. Restauración pendiente de validación.

## Alpha 1.0.6 — Auditoría integral, primera entrega de endurecimiento
- Detectados y corregidos en código: fecha futura en sync_until y barrera de batalla para invocador, retorno militar antes de vencimiento, outcome nulo en conquista, JSON duplicado/no finito/truncado/anidado. Migración audit-hardening.sql después de diplomacy.sql; pruebas de JSON, fecha e identidad. CI pendiente.
- Ensayo 48046437983 falló porque apt no ofrece postgresql-client-16; se sustituye instalación de paquetes por ejecución de las herramientas del contenedor postgres:16. No se afirma restauración superada hasta comprobar CI.
- Informe docs/auditoria-1.0.6.md con riesgos y criterios de salida. Pendientes especialmente privilegios DML del rol de confianza, reintentos durables, antiabuso, balance, carga, realtime y pruebas de infraestructura real. No cerrar fase ni abrir beta hasta validación. Oracle pendiente de aviso. Sin gastos ni nuevas entidades gráficas.

## Edición visual de la demo — Cabina de mando Nova Imperium
- Diseño aprobado por el creador el 8 de diciembre de 2026: interfaz futurista de azul cian y dorado, fondo espacial hiperrealista, emblema y navegación con iconos SVG, HUD de recursos con indicadores reales de capacidad, visor planetario con anillos y telemetría real, panel de mando y CTA. CSS responsive separado assets/ui/cockpit.css. Se reutilizan las ilustraciones existentes (sin incrustar captura de maqueta); geometría de cabina realizada en CSS y SVG. Solo demo index.html, se mantiene etiqueta Alpha 0.7 y localStorage nova-imperium-v1, sin cambios de lógica económica, misiones o guardado. Portal online sigue independiente y cerrado. Prueba Playwright escritorio y móvil, navegación, construcción y persistencia. CI pendiente.
- Auditoría 1.0.6: regresión MMO 48047347517 y ensayo de despliegue/restauración 48047347374 completados con éxito; riesgos pendientes del informe no cerrados. No servidor público ni gastos.

## Edición visual — reproducción directa de la portada aprobada
- El creador solicitó máxima fidelidad a la ilustración original. Se utiliza la ilustración de la cabina generada en la conversación como textura real (recorte de barra del navegador, eliminación de datos estáticos para superponer valores vivos), conservando naves, estación, luces y marcos. Nuevo assets/ui/nova-cockpit-reference.webp, CSS y controles HTML superpuestos en la pantalla del planeta natal de la demo, con navegación y enlaces accesibles. Datos de recursos, energía, capacidades, colonias y coordenadas se obtienen del estado real. No se inventan métricas de bioma/atmósfera. Arte completo visible en escritorio, adaptación responsive anterior en móviles, colonias y otras pestañas, fallback si falla el recurso. No cambia lógica ni guardado. CI visual pendiente.

## Edición visual — navegación y verificación de la cabina (8 de diciembre de 2026)
- Pages del commit cb54f2be se desplegó correctamente (48058283236). Prueba visual 48058284326 falló al buscar el botón Desarrollar planeta por nombre exacto; había generado las capturas de ambos tamaños. El botón responsive carecía de nombre accesible explícito y su CSS añade un símbolo decorativo. Se fija aria-label sin cambiar el dibujo ni la acción.
- Se amplían las pruebas Playwright: recorrido mediante clic real de las diez zonas interactivas de la cabina de escritorio, vuelta a la vista natal, nombre accesible único del CTA en escritorio y móvil, visibilidad de la cola y persistencia tras recarga. Conserva los gráficos existentes, reglas, economía y formato de partida. Resultado de esta ejecución pendiente; no se cierra la fase visual hasta comprobarlo. No se toca el backend ni se crean servicios.

## Alpha 1.0.7 — Identidad visual del cliente multijugador (primera entrega)
- Fase anterior: pruebas visuales escritorio/móvil 48059313394 y Pages 48059311907 completadas con éxito. Se valida navegación y persistencia de la demo, no una comparación pixel a pixel con la maqueta.
- Portal online: emblema, acceso cinematográfico, panel orbital, navegación directa de cinco secciones, medidores de almacén y consumo energético calculados desde instantánea autenticada; responsive y accesible, reutiliza arte existente. Sin valores de juego simulados en producción, sin cambios de economía, órdenes, autenticación ni configuración pública. La cuenta sigue deshabilitada hasta infraestructura real. No copia de la cabina estática exacta a todo el portal: se priorizan controles y datos adaptables. Prueba de navegador de acceso cerrado y panel con API/Auth simuladas exclusivamente en pruebas; CI pendiente. No nuevas entidades ni imágenes; sin gastos.
- Copias del código fuente: ZIP fijado al commit validado 80c2e1804a151491dd82c693e232ac3c614b3547; enlace https://github.com/jonelpd/-Nova-Imperium/archive/80c2e1804a151491dd82c693e232ac3c614b3547.zip. Facilitar copias en cada hito importante y resumen semanal. Nunca incluir credenciales ni datos de producción.

## Edición visual — iluminación dorada interactiva (8 de diciembre de 2026)
- A petición del creador, los botones de la cabina ilustrada se iluminan en oro al pasar el ratón, recibir foco de teclado o pulsarlos. Filtro sobre la ilustración cian para conservar iconos, texto y geometría; halo dorado, alternativa por borde si el navegador no soporta el filtro. Planeta y Desarrollar planeta conservan su color dorado original y refuerzan su halo. Al retirar el puntero se recupera el estado normal. Estilo coherente en navegación responsive y botones normales habilitados. Versiones CSS incrementadas para evitar caché obsoleta. Sin cambios en lógica, guardado ni imágenes originales.
- Prueba Playwright ampliada con hover real sobre 13 controles, comprobación de filtro y retorno al reposo, captura del botón Construcción y estilo responsive. CI pendiente; no se afirma equivalencia visual exacta con el botón Planeta hasta revisar captura. Sin gastos.

## Alpha 1.0.8 — Recuperación de órdenes online (primera entrega)
- Iluminación dorada: CI 48061802238 y Pages 48061800852 superados. No se ha comparado visualmente el tono exacto con la maqueta.
- Registro de una orden pendiente por imperio y orígenes API/Auth en sessionStorage, antes de emitir la petición. Recuperación únicamente tras autenticar y consultar el estado autorizado del mismo imperio; valida nuevamente UUID y payload, reintento manual sin generar otro UUID. No guarda tokens ni contraseñas; conserva payload de orden en la pestaña incluso tras cerrar sesión para permitir recuperación. No garantiza persistencia al cerrar pestaña/navegador ni coordinación entre pestañas; en caso de almacenamiento inválido o bloqueado no envía nuevas órdenes. No modifica la autoridad del servidor ni el modo local. Sin nuevas entidades visuales ni gastos.
- Pruebas Node de aislamiento, corrupción, almacenamiento bloqueado y borrado; Playwright simula fallo de red, recarga, nueva autenticación y reintento del mismo payload. CI pendiente. Próximo: sincronización privada acotada sin destruir formularios, resolución de órdenes ambiguas desde servidor y auditoría de privilegios. Oracle pendiente de aviso. Portal público cerrado por configuración.

## Infraestructura Northflank — 8 de diciembre de 2026
- Oracle Madrid sin capacidad para A1 2/12, A1 1/6 y E2 Micro. Propietario creó PostgreSQL 16 en Northflank Londres, Free, Running, 6 GB, 512 MB, 0.2 vCPU; captura confirma Private networking only y TLS. Sin acceso directo ni instalación de esquema verificada.
- Preparados Dockerfiles separados API/worker con usuario no root y concurrencia inicial reducida; guía docs/northflank.md con controles de coste, TLS, roles y autenticación. No se ha probado build en Northflank, no se ha creado servicio ni habilitado acceso online. Siguiente paso: conectar por túnel oficial y comprobar permisos de administrador y base dedicada antes de migrar; no compartir secretos. Mantener universo cerrado.

## Northflank — acceso administrativo y preparación de instalación
- El propietario verificó PostgreSQL 16.16 mediante túnel CLI privado y TLS verify-full con ISRG Root X1. Captura de consulta administrativa: rolsuper=f, rolcreaterole=t, rolcreatedb=t, CREATE=t. No se almacenan credenciales.
- Nuevo deploy/install-northflank-windows.ps1: descarga fuente fijada a c5473034, prepara migraciones en una única transacción, crea exclusivamente nova_imperium dentro del addon existente, rechaza roles/esquemas preexistentes y deja universo explícitamente closed tras sembrarlo. Roles API/worker sin contraseñas hasta configuración segura posterior. El usuario lo ejecutará localmente; no se ha ejecutado ni validado aún en Northflank/Windows. Si falla, la base vacía puede permanecer; no borrar ni reintentar sin revisar. Copias de seguridad de la base nueva y credenciales limitadas pendientes.

## Northflank — corrección del preflight de instalación
- El propietario creó nova_imperium correctamente; el primer instalador se detuvo antes de crear el esquema por cuatro vistas en public. La consulta de diagnóstico confirma pg_stat_statements_info y pg_stat_statements pertenecientes a pg_stat_statements, y pg_stat_kcache_detail y pg_stat_kcache pertenecientes a pg_stat_kcache. Se conserva la base existente.
- Se ajusta el guard exclusivamente para vistas con esos pares nombre/extensión y dependencia de membresía comprobada en catálogo; sigue rechazando otras relaciones en public, esquemas y roles inesperados. No se elimina ninguna extensión ni se modifica el TLS. Instalación transaccional y universo cerrado se mantienen. Corrección publicada, pendiente de ejecutar en Northflank; no se afirma que se hayan creado las tablas.

## Northflank — universo instalado y verificado por el propietario
- Captura de ejecución del instalador corregido confirma instalación SQL completada: 5 galaxias, 5.000 sistemas, 50.356 planetas, universo alpha-privada en estado closed. Roles nova_api y nova_worker creados con rolsuper, rolcreaterole y rolcreatedb falsos. No se ha accedido directamente al servidor desde ChatGPT.
- No repetir instalador. Siguiente paso: configurar contraseñas distintas y aleatorias para ambos roles mediante psql \password, comprobar autenticación y privilegios mínimos, guardar exclusivamente como secretos de ejecución separados en Northflank. No usar credenciales de administrador en workloads. Mantener TLS verify-full, base privada, universo cerrado y flags desactivados. API, worker, autenticación externa, backup/restauración y pruebas de carga aún pendientes. No se ha contratado ningún recurso adicional desde ChatGPT.

## Northflank — autenticación de los roles de ejecución verificada
- Captura del propietario: nova_api conecta por túnel con TLS verify-full y consulta 50.356 planetas; nova_worker conecta y ejecuta SET ROLE nova_event_scan, consulta count(id) de nova.events con resultado 0. Contraseñas independientes configuradas localmente; no se han recibido ni almacenado en el repositorio. Pruebas parciales de acceso, no auditoría integral de permisos.
- Siguiente: crear servicio combinado nova-imperium-api en el proyecto Default, rama main, Dockerfile /deploy/northflank-api.Dockerfile, contexto /, una instancia Free, puerto HTTP 8080 privado y variables secretas de ejecución. Usar hostname interno y TLS verify-full con CA de confianza, sin hostaddr de túnel local. No usar credenciales admin ni exponer el universo. Servicio, worker, backup/restauración y autenticación de jugadores aún pendientes.

## Northflank — API privada conectada al universo
- Capturas del propietario confirman servicio nova-imperium-api Free, Running 1/1, 0.2 vCPU/512 MB, puerto HTTP 8080 privado y GET /health correcto. Tras reinicio para cargar entorno, DATABASE_URL y PGPASSWORD presentes y db_connect() devuelve current_user=nova_api, planetas=50356 desde el contenedor. No se han inspeccionado secretos ni accedido directamente a Northflank.
- Siguiente: desplegar nova-imperium-worker como segundo servicio combinado gratuito, Dockerfile /deploy/northflank-worker.Dockerfile, contexto /, una instancia, sin puertos, NOVA_WORKER_DATABASE_URL con usuario nova_worker y TLS verify-full, PGPASSWORD exclusivo de worker y NOVA_NPC_ENABLED=0. Verificar conexión y roles mediante consultas de solo lectura y revisar logs; los eventos reales, autenticación externa, backup/restauración y apertura del universo siguen pendientes. Mantener API y base privadas.

## Northflank — worker desplegado y conexión confirmada
- Captura del propietario: nova-imperium-worker Free, Running 1/1, 0.2 vCPU/512 MB; desde Shell, worker.connect() y SET ROLE nova_event_scan funcionan, count(id) de nova.events devuelve 0. API previamente verificada. No se ha comprobado todavía el ciclo completo del proceso ni la resolución de un evento real. No se ha accedido directamente a Northflank.
- Siguiente: revisar logs de la instancia actual, comprobar que el proceso principal es worker.py y que NOVA_NPC_ENABLED=0 sin exponer secretos. No ejecutar un segundo worker en paralelo. Después, backup y prueba de restauración de nova_imperium, auditoría de permisos y prueba controlada de eventos. Mantener el universo closed y servicios privados. CI/CD puede reconstruir servicios tras cambios de documentación; verificar estado tras cada cambio.

## Northflank — recuperación local y preparación de identidad NovaRise
- El propietario confirmó worker Running 1/1, un proceso worker activo, NPC desactivados y ausencia de errores nuevos visibles en los registros posteriores a la configuración. Los errores iniciales de variable ausente son históricos. No se ha probado aún la resolución de un evento real.
- Backup local del 8 de diciembre de 2026: 548.282 bytes, pg_dump custom; pg_restore --list y lectura completa correctos, SHA-256 calculado. Restauración aislada PostgreSQL 19 del esquema nova (precreado, sin propietarios ni ACL originales): 5 galaxias, 5.000 sistemas, 50.356 planetas, alpha-privada closed; servidor temporal detenido. Pendiente ensayo en PostgreSQL 16, recuperación de roles/ACL y copia externa segura.
- Aprobado utilizar identidad común de NovaRise (Supabase Auth existente). Se prepara online/config.mjs con URL y clave publicable, sin secretos, enabled=false y apiUrl vacío. No se cambian ajustes ni datos del proyecto compartido. El API existente verifica usuario por /auth/v1/user y exige correo confirmado. No abrir el universo, no activar registro público ni cambiar ajustes globales de Auth de otros juegos.
- Siguiente: añadir SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY y NOVA_ALLOWED_ORIGIN=https://jonelpd.github.io al entorno de ejecución de nova-imperium-api, conservar todas las variables existentes y puerto privado. Reiniciar y probar que verify_token rechaza un token falso con 401 sin imprimir secretos. Después probar una cuenta propia verificada y dos usuarios aislados antes de activar la interfaz. Revisar redirecciones de correo, cuotas y protección contra abuso antes de habilitar registro. Confirmación de revocación de tokens internos expuestos sigue pendiente. No se ha configurado Northflank desde ChatGPT ni ejecutado prueba real de Auth.

## Alpha privada — transición a pruebas de navegador
- Evidencia del propietario: API desplegada, variables Auth presentes, token inválido 401; una cuenta NovaRise válida inició sesión, consultó /v1/me/empires (0) y cerró sesión. Consulta: universo alpha-privada cerrado, cuatro razas deshabilitadas y 8.451 mundos terrestres libres. Prueba transaccional SQL con dos identidades ficticias: recursos iniciales, cuatro edificios, idempotencia, planetas distintos y aislamiento de lectura correctos; ROLLBACK confirmado, universo cerrado. No consta un imperio permanente.
- Decisión del propietario: priorizar experiencia real desde navegador. Se añade control de acceso Alpha mediante NOVA_ALPHA_ALLOWED_USERS (UUID de cuentas verificadas, separados por comas), después de verificar sesión y antes de conectar a PostgreSQL. En Northflank (NF_PROJECT_ID presente) la ausencia de lista bloquea las rutas autenticadas; configurar el UID autorizado antes de usar la API. /health y OPTIONS permanecen accesibles según CORS. Registro oculto en la interfaz, sin alterar ajustes Auth compartidos. El control de lista no sustituye limitación de tráfico ni revocación de credenciales.
- Mantener puerto 8080 privado y config online disabled hasta confirmar revocación de tokens expuestos, revisar protección contra abuso y verificar despliegue y lista de acceso. Próximo: seleccionar cuenta autorizada, confirmar endpoint HTTPS de Northflank y activar interfaz; habilitar universo/razas para testers solo tras comprobar el control, con base/worker privados y funciones competitivas desactivadas. Probar fundación desde navegador, construcción, persistencia y resolución worker. No se ha modificado Northflank, Supabase ni la base de producción. Las nuevas pruebas se añaden a CI; no afirmar éxito hasta consultar resultados.

## Alpha privada — endpoint HTTPS preparado
- 10 de diciembre de 2026: el propietario mostró puerto 8080 público y respuesta /health de Northflank (nova-onboarding 1.0.6). La URL HTTPS se incorpora a online/config.mjs, conservando enabled=false y registrationEnabled=false. El propietario indica que añadió la lista de acceso; su valor y aplicación no han sido verificados directamente. No publicar acceso jugable hasta confirmar invalidación de los tokens internos previamente expuestos y verificar el control de acceso; mantener puerto privado mientras tanto. No se modifican datos ni configuración de Northflank o Supabase. El universo sigue sin apertura confirmada.

## Rediseño visual de la Alpha — acceso y desarrollo planetario
- Mejora de composición móvil/escritorio, cabecera compacta, acceso con arte orbital existente y galería pública de cuatro instalaciones, etiquetada como presentación sin partida activa.
- Vista de planeta con más protagonismo visual, HUD de recursos con acentos por tipo, seis tarjetas de instalaciones con ilustraciones existentes, niveles, costes por recurso y estados derivados de la instantánea del servidor. Se conservan las acciones, validaciones, temporizadores y lógica de órdenes existentes.
- CSS y módulo versionados para renovar caché. Se amplían pruebas Playwright de escritorio/móvil con respuestas simuladas para comprobar galería, tarjetas e imágenes. Pendiente verificar resultados CI y revisión visual real. Sin nuevas imágenes generadas en esta fase; se reutilizan los WebP del repositorio.
- Sin cambios en backend, datos, credenciales ni activación online. El propietario confirmó solo la incorporación de NOVA_ALPHA_ALLOWED_USERS; invalidación de tokens internos sigue pendiente de confirmación. Mantener acceso online desactivado.

## Rediseño visual — cartografía y telemetría orbital (v111)
- Galería pública de cinco ilustraciones galácticas existentes, identificada como arte conceptual, no datos de partida. Se oculta durante la sesión.
- Telemetría planetaria con coordenadas destacadas y estados reales de construcción/fabricación. Cartografía de sectores con estrella ilustrativa, recuento de mundos propios/libres/ocupados según respuesta API, tarjetas por órbita ordenada y navegación al sistema propio/anterior/siguiente, respetando límites. Los botones de misión conservan las comprobaciones existentes. No se simulan propietarios ni se cambian reglas del motor.
- Pruebas visuales ampliadas para escritorio y móvil con datos aislados; comprueban galería, orden orbital, estados y navegación a sector vacío. Pendiente ejecución CI y revisión real. Se reutilizan imágenes WebP existentes; no se han generado nuevas ilustraciones.
- Acceso online sigue desactivado; pendiente confirmación de seguridad de credenciales internas. No se modifican base de datos, API, worker o ajustes Northflank.
