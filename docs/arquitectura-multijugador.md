# Alpha 0.8 — Backend multijugador: primera entrega
Estado: código de esquema y pruebas preparado, **sin desplegar**. No es una API en funcionamiento. El cliente Alpha 0.7 no cambia.

## Infraestructura
PostgreSQL como fuente de verdad, API de aplicación autenticada y trabajadores de eventos. Supabase es candidato para PostgreSQL y autenticación, no una contratación ni una elección irreversible. Se necesita un proyecto independiente o entorno de desarrollo aislado. No usar la base de otros productos. Revisar costes y límites de conexiones/mensajes antes de elegir plan. GitHub Pages continúa sirviendo el cliente y las imágenes.

## Modelo
Universos independientes; coordenadas 1-based (el prototipo usa 0-based internamente). Cada universo contiene cinco galaxias y mil sistemas por galaxia; las órbitas se generan con el mismo hash del prototipo. Restricciones únicas para ocupación de coordenadas, nombre imperial y un imperio por cuenta y universo. El planeta natal se reserva dentro de una transacción con bloqueo de fila y reintentos por cuenta. Las razas permanecen desactivadas hasta integrar su arte y balance inicial.

## Contrato de API (pendiente implementación)
- GET /v1/universes: universos abiertos.
- GET /v1/races: catálogo habilitado, arte y reglas versionadas.
- GET /v1/me/empires: imperios del usuario autenticado.
- POST /v1/empires: universeId, raceId, name; identidad extraída de sesión verificada, nunca del cuerpo. Devuelve imperio/planeta; reintentos seguros; conflicto de nombre o cambio de raza devuelve 409.
- GET /v1/empires/:id/state: autorización de propiedad, reloj del servidor y estado privado.
- POST /v1/empires/:id/commands: requestId UUID, acción y parámetros; propiedad, límites, requisitos, cálculo de recursos y transacción con registro idempotente. Nunca aceptar saldos ni tiempos aportados por cliente.
- GET /v1/empires/:id/reports?after=...: paginación y control de propiedad.
- GET /v1/universes/:id/sectors/...: vistas públicas limitadas; información privada solo según autorización.

## Seguridad y eventos
El esquema nova es privado, RLS sin políticas de cliente, permisos públicos revocados. Las funciones son SECURITY INVOKER; configurar credenciales de servidor con privilegios mínimos y políticas explícitas antes de desplegar. La función de fundación recibe una identidad ya verificada por el servidor, no es invocable por el navegador. No publicar secretos.
Los trabajadores reclamarán eventos vencidos con FOR UPDATE SKIP LOCKED, aplicarán efectos y marcarán completado en una transacción corta; los efectos externos requerirán outbox y claves de idempotencia. No hay trabajador ni transporte realtime implementados todavía. Usar suscripciones privadas por imperio/sector y recuperación por cursor; evitar emitir los recursos de todos los planetas cada segundo.
Protección inicial de 72 horas registrada como propuesta, aún no aplicada a combate. Moderación de nombres, límites por cuenta/IP, políticas de privacidad y protección antiabuso antes de abrir acceso.

## Criterios de validación
1. Ejecutar backend/schema.sql en PostgreSQL desechable y backend/schema-test.sql (transacción con rollback).
2. Probar concurrencia real: dos solicitudes para la misma cuenta, nombres repetidos, dos usuarios compitiendo por el último planeta, aislamiento entre universos y falta de permisos de navegador.
3. Probar reinicios, duplicación de comandos, recuperación de eventos, autorización de lectura/escritura y restauración.
4. Escalar 100 → 1.000 → 5.000 → 10.000 usuarios concurrentes solo si presupuesto y mediciones lo permiten. Propuesta de aceptación: p95 de lecturas <300 ms y comandos <500 ms, errores inesperados <1%, retraso p95 de eventos <2 s durante carga sostenida; sin doble gasto ni pérdida de eventos. Medir reconexiones, tráfico, CPU, conexiones y costes. No son resultados demostrados.

## Razas
backend/races-draft.json contiene cuatro diseños y multiplicadores preliminares. No se muestran en el juego ni modifican su economía actual. Cada multiplicador es relativo a la base; valores menores para tiempos son ventajas. Pendiente simulación de balance, diseños exclusivos de edificios/naves y retratos originales. No activar raza sin ilustración integrada.
