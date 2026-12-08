# Windows PowerShell 5.1+, private Northflank tunnel required.
$ErrorActionPreference = 'Stop'
& {
    $psql = 'C:\Program Files\PostgreSQL\19\bin\psql.exe'
    $ca = Join-Path $env:USERPROFILE 'isrgrootx1.pem'
    if (!(Test-Path -LiteralPath $psql) -or !(Test-Path -LiteralPath $ca)) { throw 'Falta psql o certificado TLS.' }
    if (!(Test-NetConnection 127.24.1.1 -Port 5432 -InformationLevel Quiet)) { throw 'Abre primero el tunel privado Northflank.' }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('nova-install-' + [guid]::NewGuid().ToString('N'))
    $secret = $null
    $envNames = @('PGHOST','PGHOSTADDR','PGPORT','PGUSER','PGPASSWORD','PGSSLMODE','PGSSLROOTCERT','PGCLIENTENCODING')
    $previous = @{}
    foreach ($n in $envNames) { $previous[$n] = [Environment]::GetEnvironmentVariable($n,'Process') }
    function SqlScalar($db,$sql) {
        $result = & $psql -X -w -qAt -v ON_ERROR_STOP=1 -d $db -c $sql
        if ($LASTEXITCODE -ne 0) { throw 'Error SQL. Instalacion detenida.' }
        return (($result -join '').Trim())
    }
    try {
        New-Item -ItemType Directory -Path $temp | Out-Null
        $zip = Join-Path $temp 'source.zip'
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/jonelpd/-Nova-Imperium/archive/c5473034c4e8872316d60d0d3355c513b862db4b.zip' -OutFile $zip
        Expand-Archive -LiteralPath $zip -DestinationPath $temp
        $dirs = @(Get-ChildItem -LiteralPath $temp -Directory)
        if ($dirs.Count -ne 1) { throw 'Archivo fuente inesperado.' }
        $root = $dirs[0].FullName
        $paths = @('schema','onboarding-role','economy','construction','worker-role','research','shipyard','transport','colonization','espionage','attacks','loot','conquest','npc','expansion-ranking','market','alliances','diplomacy','audit-hardening') | ForEach-Object { "backend/$_.sql" }
        $paths = @($paths) + @('deploy/runtime-roles.sql','deploy/seed-private.sql')
        $parts = @()
        foreach ($path in $paths) {
            $s = [IO.File]::ReadAllText((Join-Path $root $path))
            if ([regex]::Matches($s,'(?m)^BEGIN;\r?$').Count -ne 1 -or [regex]::Matches($s,'(?m)^COMMIT;\r?$').Count -ne 1) { throw "Transaccion inesperada: $path" }
            $parts += [regex]::Replace($s,'(?m)^(BEGIN|COMMIT);\r?$','')
        }
        $guard = @'
DO $$
BEGIN
 IF current_database() <> 'nova_imperium' OR current_setting('server_version_num')::int < 160000 THEN RAISE EXCEPTION 'Wrong database/version'; END IF;
 IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('public','information_schema') AND nspname NOT LIKE 'pg_%') THEN RAISE EXCEPTION 'Unexpected schema'; END IF;
 -- Northflank template1 contains extension-owned monitoring views. Allow only the observed pairs.
 IF EXISTS (
   SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND NOT (
     c.relkind='v' AND EXISTS (
       SELECT 1 FROM pg_depend d JOIN pg_extension e ON e.oid=d.refobjid
       WHERE d.classid='pg_class'::regclass AND d.objid=c.oid AND d.objsubid=0
         AND d.refclassid='pg_extension'::regclass AND d.refobjsubid=0 AND d.deptype='e'
         AND (c.relname::text,e.extname::text) IN (
           ('pg_stat_statements_info','pg_stat_statements'),
           ('pg_stat_statements','pg_stat_statements'),
           ('pg_stat_kcache_detail','pg_stat_kcache'),
           ('pg_stat_kcache','pg_stat_kcache')
         )
     )
   )
 ) THEN RAISE EXCEPTION 'Unexpected public objects; manual review required'; END IF;
 IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('nova_onboarding','nova_event_scan','nova_battle_worker','nova_npc_worker','nova_api','nova_worker')) THEN RAISE EXCEPTION 'Existing Nova roles'; END IF;
END $$;
'@
        $finish = @'
UPDATE nova.universes SET state='closed' WHERE slug='alpha-privada';
DO $$
BEGIN
 IF (SELECT count(DISTINCT galaxy) FROM nova.planets) <> 5 OR (SELECT count(DISTINCT (galaxy,system_no)) FROM nova.planets) <> 5000 THEN RAISE EXCEPTION 'Universe incomplete'; END IF;
 IF NOT EXISTS (SELECT 1 FROM nova.universes WHERE slug='alpha-privada' AND state='closed') THEN RAISE EXCEPTION 'Universe not closed'; END IF;
END $$;
'@
        $sqlFile = Join-Path $temp 'install.sql'
        [IO.File]::WriteAllText($sqlFile,(@($guard)+$parts+@($finish) -join [Environment]::NewLine),[Text.UTF8Encoding]::new($false))
        Write-Host 'Se creara solo la base nova_imperium dentro del addon existente; no se contratara otro recurso.'
        $secret = Read-Host 'Pega POSTGRES_URI_ADMIN de Northflank' -AsSecureString
        $uri = [uri]([pscredential]::new('nf',$secret).GetNetworkCredential().Password.Trim())
        if (!$uri.IsAbsoluteUri -or $uri.Scheme -notin @('postgres','postgresql') -or $uri.Host -notmatch '^primary\.nova-imperium-db--[a-z0-9]+\.addon\.code\.run$' -or $uri.UserInfo -notmatch ':') { throw 'URI administrativa inesperada.' }
        $pair = $uri.UserInfo -split ':',2
        $db = [uri]::UnescapeDataString($uri.AbsolutePath.TrimStart('/'))
        if ($db -notmatch '^[a-zA-Z0-9_]+$') { throw 'Nombre de base inesperado.' }
        $env:PGHOST = $uri.Host
        $env:PGHOSTADDR = '127.24.1.1'
        $env:PGPORT = '5432'
        $env:PGUSER = [uri]::UnescapeDataString($pair[0])
        $env:PGPASSWORD = [uri]::UnescapeDataString($pair[1])
        $env:PGSSLMODE = 'verify-full'
        $env:PGSSLROOTCERT = $ca
        $env:PGCLIENTENCODING = 'UTF8'
        $uri=$null; $pair=$null
        if ((SqlScalar $db "SELECT (rolcreaterole AND rolcreatedb)::int FROM pg_roles WHERE rolname=current_user") -ne '1') { throw 'Permisos administrativos insuficientes.' }
        if ((SqlScalar $db "SELECT count(*) FROM pg_roles WHERE rolname IN ('nova_onboarding','nova_event_scan','nova_battle_worker','nova_npc_worker','nova_api','nova_worker')") -ne '0') { throw 'Ya existen roles Nova: revisar antes de continuar.' }
        if ((Read-Host 'Escribe INSTALAR para confirmar') -cne 'INSTALAR') { throw 'Cancelado sin modificar PostgreSQL.' }
        if ((SqlScalar $db "SELECT count(*) FROM pg_database WHERE datname='nova_imperium'") -eq '0') {
            & $psql -X -w -v ON_ERROR_STOP=1 -d $db -c 'CREATE DATABASE nova_imperium;'
            if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la base dedicada.' }
        }
        if ((SqlScalar 'nova_imperium' "SELECT (pg_get_userbyid(datdba)=current_user)::int FROM pg_database WHERE datname=current_database()") -ne '1') { throw 'La base existente no pertenece al administrador actual.' }
        & $psql -X -w -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f $sqlFile
        if ($LASTEXITCODE -ne 0) { throw 'Instalacion SQL fallida; transaccion revertida. La base vacia puede permanecer. No borres nada.' }
        & $psql -X -w -v ON_ERROR_STOP=1 -d nova_imperium -c "SELECT count(DISTINCT galaxy) AS galaxias,count(DISTINCT (galaxy,system_no)) AS sistemas,count(*) AS planetas FROM nova.planets;" -c "SELECT slug,state FROM nova.universes;" -c "SELECT rolname,rolsuper,rolcreaterole,rolcreatedb FROM pg_roles WHERE rolname IN ('nova_api','nova_worker');"
        if ($LASTEXITCODE -ne 0) { throw 'Instalacion ejecutada; fallo la verificacion final. No repitas sin revisar.' }
        Write-Host 'INSTALACION SQL COMPLETADA. Universo cerrado; API y worker aun sin configurar.' -ForegroundColor Green
    } finally {
        foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n,$previous[$n],'Process') }
        if ($null -ne $secret) { $secret.Dispose() }
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}
