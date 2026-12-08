# Trabajador autónomo de Nova Imperium 0.8.6
Instalar schema.sql, onboarding-role.sql, economy.sql, construction.sql y worker-role.sql, en ese orden, en entorno dedicado. Crear login NOINHERIT no propietario con permiso SET ROLE para nova_event_scan y nova_onboarding. Configurar NOVA_WORKER_DATABASE_URL mediante secreto de entorno y TLS cuando corresponda. Ejecutar python3 backend/worker.py en servicio separado (supervisor con reinicio y límites de memoria/conexiones).

El trabajador busca hasta 64 imperios con construcciones vencidas; procesa cada uno en transacción independiente usando el mismo bloqueo asesor y función de sincronización de la API. El rol scanner no lee economía. Las conexiones del trabajador se cierran tras cada transacción. Reintento por bloqueo de 2 s y por error PostgreSQL de 30 s, en memoria; los eventos no completados persisten en base de datos. Una interrupción revierte la transacción y un reinicio redescubre el evento. Vigilar errores repetidos, latencia y cantidad pendiente; falta dead-letter durable y alertas. La métrica processed cuenta transacciones de imperio sincronizadas, no número exacto de eventos. Los bloqueos, polling y capacidad deben medirse en servidor real. No se simulan NPC todavía.

No se debe abrir un servidor de desarrollo a Internet. Antes de beta: auditoría de permisos, supervisor, backups/restauración, rate limits, autenticación real, HTTPS y pruebas de carga. El proveedor Oracle se configurará solo cuando el creador confirme acceso; no hay gastos ni despliegue actual.

## Alpha 0.9.3
Instalar las migraciones posteriores en orden: research.sql, shipyard.sql, transport.sql, colonization.sql, espionage.sql y attacks.sql. El login del worker necesita permiso SET ROLE para nova_battle_worker, además de los dos roles anteriores. No conceder este rol a la API. El worker drena ataques pendientes incluso si NOVA_PVP_ENABLED no está definido o vale 0. Mantener PvP deshabilitado hasta completar validación y auditoría.

## Alpha 0.9.4
Instalar loot.sql después de attacks.sql. No requiere nuevos roles. Los retornos con botín se procesan por el worker habitual; el estado holding espera descarga manual.

## Alpha 0.9.5
Instalar conquest.sql tras loot.sql. El trabajador militar resuelve intentos de conquista aceptados aun cuando se cierren las banderas. No hay nuevos roles; función de captura interna no concedida a API ni al trabajador directamente.

## Alpha 0.9.6
Instalar npc.sql después de conquest.sql. Conceder SET ROLE nova_npc_worker solo al login del worker. NOVA_NPC_ENABLED=1 activa decisiones; sin flag, finaliza órdenes previas. Siembra manual del administrador. Ver docs/npc.md.

## Alpha 0.9.7
Instalar expansion-ranking.sql después de npc.sql. Mismo rol nova_npc_worker; recalcula un ranking de universo vencido por ciclo. La planificación NPC deshabilitada sigue permitiendo finalizar colonizaciones pendientes.

## Alpha 1.0.5
Instalación privada reproducible y servicio systemd en deploy/. Ver docs/despliegue-privado.md. Worker usa LOGIN nova_worker NOINHERIT por peer, con SET ROLE a roles internos. No activar NPC hasta revisar entorno.
