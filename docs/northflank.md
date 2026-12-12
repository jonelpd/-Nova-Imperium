# Northflank — preparación de la Alpha privada

Estado: PostgreSQL 16 creado por el propietario; captura confirma Free, Running, red privada y TLS. 512 MB, 0.2 vCPU, 6 GB, Londres. No se ha conectado ni inicializado desde ChatGPT. Oracle Madrid: intentos A1 y E2 Micro rechazados por capacidad. No contratar planes de pago.

## Puertas de salida (en orden)
1. Confirmar facturación Sandbox y recursos gratuitos antes de crear cada servicio. No usar escalado ni almacenamiento adicional de pago.
2. Desde el ordenador del propietario, conectar la base mediante túnel oficial Northflank CLI (https://northflank.com/docs/v1/application/databases-and-persistence/access-a-database). Mantener TLS y red privada. No pegar URLs con contraseñas en chats, repositorio ni logs. Confirmar identidad del servidor/certificado según documentación del proveedor. Comprobar PostgreSQL 16, nombre real de base, privilegios del administrador y capacidad de CREATE ROLE y SET ROLE. No ejecutar install-db.sh hasta revisar estos resultados; exige nova_imperium y un clúster dedicado fresco. No cambiar el nombre ni borrar datos existentes a ciegas.
3. Adaptar instalación para autenticación remota mediante roles nova_api y nova_worker separados, sin privilegios de administración. Usar contraseñas distintas generadas fuera del repositorio y TLS verificado. Revisar roles y migraciones, crear universo cerrado. Probar restauración y acceso limitado antes de desplegar.
4. Dos servicios combinados desde main, contexto raíz /, Dockerfiles deploy/northflank-api.Dockerfile y deploy/northflank-worker.Dockerfile. Un contenedor por servicio, sin autoscaling. Construcciones todavía no verificadas en Northflank. API en 8080 inicialmente privado, GET /health solo comprueba proceso, no base. Worker sin puerto. No arrancar worker antes de inicialización. No enlazar secretos de administrador a servicios. Inyectar DATABASE_URL (API) y NOVA_WORKER_DATABASE_URL (worker) solo en ejecución, con roles restringidos; ninguna credencial en argumentos de build. Mantener todos los flags de PvP, conquista, mercado, alianzas, diplomacia y NPC apagados.
5. Autenticación externa y origen HTTPS exacto todavía pendientes. No habilitar online/config.mjs ni abrir registro o universo sin auditoría y prueba real entre dos cuentas. Probar límites de memoria y CPU, copias de seguridad y monitorización antes de ampliar.

Los Dockerfiles son preparación inicial, no un despliegue. Conservan los scripts de VM existentes. No se añaden entidades de juego ni arte.

## Actualización: instalación completada
La salida del instalador ejecutado por el propietario confirma 50.356 planetas y universo cerrado. No volver a ejecutar el instalador. Conectar como administrador a nova_imperium por túnel TLS, ejecutar \password nova_api y \password nova_worker con contraseñas fuertes independientes guardadas en un gestor. Verificar cada login antes de desplegar; no usar POSTGRES_URI_ADMIN como DATABASE_URL. Mantener credenciales separadas por servicio, sin argumentos de build. Antes de abrir acceso, comprobar backup/restauración de la base nueva (no asumir que el backup del addon incluye bases adicionales), autenticación y pruebas de permisos.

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

## Actualización a Alpha 1.8 (portal en vivo, tutorial, expediciones, lunas…)
La base privada se instaló desde el commit c547303 y le faltan 8 migraciones: `fleet-view`, `debris`, `races-units`, `races-tiers`, `research-levels`, `expeditions`, `tutorial` y `moons`. El código nuevo de la API y del worker las necesita, así que el orden es obligatorio:

1. **Base primero.** Con el túnel abierto, ejecutar `deploy/upgrade-northflank-windows.ps1 -Commit <sha>`. El script:
   - comprueba el estado de la base;
   - hace un `pg_dump` verificado en `Documentos\NovaImperium-backups`;
   - pide escribir ACTUALIZAR;
   - aplica `deploy/upgrade-1.8.sql` en una sola transacción.

   La transacción se niega a ejecutarse si alguna migración ya está aplicada, y comprueba al final que planetas, imperios, universos y razas no han cambiado. Ensayada sobre una copia de la instalación c547303 con el universo sembrado (50.356 planetas): aplica en un solo paso, la segunda ejecución se bloquea sin cambios, y `nova_api` y `nova_worker` funcionan después.
2. **Código después.** Fusionar la rama `alpha-1.8` en `main`: Northflank reconstruye `nova-imperium-api` y `nova-imperium-worker` (Dockerfiles sin cambios). Comprobar Running 1/1 y GET /health.
3. **Apertura (pendiente de decisión del propietario).** `online/config.mjs` sigue con `enabled:false`, el universo sigue `closed` y las razas deshabilitadas. Para la alpha por invitación:
   - poner el UUID de tu cuenta NovaRise en `NOVA_ALPHA_ALLOWED_USERS`;
   - abrir el universo y habilitar las razas solo para esa prueba;
   - activar `enabled:true` y comprobar la fundación, el tutorial y el portal en vivo desde el navegador.

`deploy/upgrade-1.8.sql` se genera con `python3 deploy/build-upgrade.py` y no se edita a mano.

### Estado tras la actualización (12-12-2026)
- **Base de datos:** Alpha 1.8 aplicada a las 14:31 UTC con el trabajo manual `nova-db-upgrade`.
  - Imagen oficial `postgres:16-alpine`. Descarga `deploy/upgrade-1.8.sql` del commit 80166a0, comprueba su SHA-256 (`58589e00…534f`) y lo aplica con `--single-transaction`.
  - Verificación: 50.356 planetas, 88 unidades, universo cerrado y razas sin cambios.
  - Las credenciales de administrador se inyectaron con un grupo de secretos restringido a ese trabajo, que se eliminó después. El trabajo queda creado sin credenciales para futuras migraciones: para reutilizarlo, cambiar el commit y la huella en su comando y volver a vincular las credenciales solo durante la ejecución.
- **Código:** API y worker en `d97a06c` (PR #1). El usuario `nova` ya tiene carpeta personal, así que ha desaparecido el error «Control server … Permission denied».
  - Prueba desde la consola de la API, con `nova_api`: `tutorial_status`, `moon_status`, `expedition_slots` y el catálogo responden.
- **Copias de seguridad:**
  - manuales: `antes-alpha-1-8` (dump) y `antes-alpha-1-8-disco` (disco completo);
  - programadas: dump los domingos y disco los miércoles, ambas a las 04:00 UTC y conservadas 28 días.

  El plan gratuito no permite copias diarias.
- **Comprobación de salud:** liveness HTTP `/health` en el puerto 8080 (margen inicial de 20 s, cada 30 s, 5 s de espera, 3 fallos). `/health` no consulta la base, así que una caída de la base no reinicia la API.
- **Alpha por invitación abierta (12-12-2026, 15:05 UTC):**
  - `NOVA_ALPHA_ALLOWED_USERS` viene del grupo de secretos `nova-alpha-access`, restringido a `nova-imperium-api`. Contiene una sola cuenta, la del propietario. Para invitar a alguien, añadir su UUID separado por comas en ese grupo y reiniciar la API.
  - Se eliminó la variable antigua del servicio, que tenía otro UUID y prevalecía sobre el grupo.
  - Universo `alpha-privada` en `open` y las 4 razas habilitadas, con el trabajo `nova-db-upgrade`. Las credenciales de administrador se vincularon solo durante la ejecución y se retiraron después.
  - Puerto 8080 de la API en Public: https://p01--nova-imperium-api--86z47ffppxgs.code.run (`/health` responde 200 y `/v1/me/empires` sin sesión responde 401).
  - `online/config.mjs` con `enabled:true`; el alta de cuentas sigue cerrada. Portal: https://jonelpd.github.io/-Nova-Imperium/online.html
  - Para cerrar de nuevo, basta con cualquiera de estas acciones: puerto en Private, `enabled:false` o vaciar el grupo `nova-alpha-access` (la API rechaza a todo el mundo si la lista no tiene ningún UUID).

## Actualización a Alpha 2.0 (mensajería)
1. Copia de seguridad manual del addon (`antes-alpha-2-0`).
2. Ejecutar el job `nova-db-upgrade` con las credenciales de administrador temporales (mismo patrón que la 1.8) y el comando
   `psql -X -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f upgrade-2.0.sql`, verificando antes el SHA256 que imprime `deploy/build-upgrade-2.0.py`.
3. Comprobar el aviso final `Alpha 2.0 aplicada: …` (mismos planetas, imperios, universos y razas que antes) y retirar las credenciales.
4. Solo entonces fusionar la rama en `main` para que Northflank reconstruya la API y el worker.

Si el paso 2 falla, la transacción se revierte entera: la API actual sigue funcionando sin cambios.

### Estado tras la actualización 2.0
- 12-12-2026 18:55 UTC: `upgrade-2.0.sql` aplicada con el job `nova-db-upgrade` (commit e104486, SHA256 32201c68…607a verificado). Aviso final: 50.356 planetas, universo `alpha-privada=open`, 4 razas habilitadas.
- Copia previa: `antes-alpha-2-0` (disco). Grupo temporal de credenciales `nova-db-admin-temp` eliminado tras la ejecución.
- 12-12-2026 22:02 UTC: universo `alpha-privada` renombrado a «Nova Prime · Alpha abierta» (solo el nombre visible; el slug interno no cambia). Credenciales temporales eliminadas tras la ejecución.
