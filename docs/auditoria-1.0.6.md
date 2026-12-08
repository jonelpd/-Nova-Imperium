# Auditoría Alpha 1.0.6 — primera revisión (8 de diciembre de 2026)

**Resultado: no autorizado para lanzamiento público.** Revisión focalizada del código de API, roles, sincronización, retorno de flotas, trabajador y despliegue. No equivale a pentest ni revisión exhaustiva de todas las funciones. No hay servidor real.

| Prioridad | Hallazgo | Estado |
|---|---|---|
| Alta | sync_until aceptaba fechas futuras y permitía invocación interna directa sin barrera de combate | Guardas añadidas, CI 48047347517 superada |
| Alta | Descarga/retorno militar interno podía adelantarse a evento de retorno | Guarda de evento y fecha, CI 48047347517 superada |
| Alta | Resultado de batalla sin outcome podía satisfacer condición SQL de conquista por NULL | Rechazo explícito de resultado inválido, CI 48047347517 superada |
| Media | JSON repetido, no finito, truncado o excesivamente anidado | Rechazo estricto en API, CI 48047347517 superada |
| Media | Copia/restauración con cliente más reciente incompatible; instalación de paquete 16 en CI no disponible | Ensayo mediante contenedor postgres:16, CI 48047347374 superada |
| Alta | Rol nova_onboarding de confianza puede modificar directamente saldos/órdenes propias y llamar a helpers internos, incluido unload_transport_cargo; una credencial comprometida tiene impacto transversal por GUC | Pendiente: interfaz SQL de capacidades mínimas, eliminar DML directo y separar identidades. Nunca exponer credencial |
| Alta | Batalla corrupta puede bloquear imperios y cambios diplomáticos; reintentos sin cola persistente de incidentes | Pendiente: backoff persistente, diagnóstico y reparación autorizada, sin saltar cronología |
| Alta | No hay protección completa contra multicuentas, mercado de transferencias asimétricas ni abuso de membresía | Pendiente antes de competencia |
| Alta | Sin pruebas reales de autenticación, TLS, firewall, ARM64, navegador y recuperación en Oracle | Bloqueo de infraestructura |
| Media | Autenticación remota por petición, conexiones DB nuevas, bloqueos de lectura y universo | Medir antes de optimizar; pool y límites |
| Media | Sin realtime ni recuperación de órdenes tras recarga | Pendiente, diseñar sincronización privada y reanudación |
| Media | Balance racial y puntuaciones son propuestas, no resultados de partidas | Pendiente simulación y telemetría |
| Media | Backups locales sin retención, copia externa ni RTO medido | Pendiente |
 
## Pruebas y puertas de salida
Regresión existente + pruebas nuevas de JSON y fecha, luego ensayo real de roles no privilegiados y restauración en PostgreSQL 16. Antes de beta: corregir riesgos altos, probar dos cuentas reales aisladas, reinicio de API/worker, respaldo y restauración en VM, medir latencias p50/p95/p99, tasa de errores, cola pendiente, uso CPU/RAM/conexiones y retraso de eventos con tráfico representativo. Objetivos escalonados 100/500/1000/5000/10000 conexiones no son resultados medidos. No activar PvP/mercado/alianzas/NPC automáticamente. Sin gasto ni creación de servicios.
