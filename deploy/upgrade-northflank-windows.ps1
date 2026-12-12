# Windows PowerShell 5.1+. Actualiza la base privada de Northflank a Alpha 1.8 (8 migraciones nuevas).
# Requisitos: túnel privado Northflank abierto (127.24.1.1:5432), psql/pg_dump 16+ y el certificado isrgrootx1.pem.
# Uso:  powershell -ExecutionPolicy Bypass -File upgrade-northflank-windows.ps1 -Commit <sha de 40 caracteres>
# Hace primero una copia pg_dump verificada en Documentos\NovaImperium-backups; después aplica
# deploy/upgrade-1.8.sql en UNA transacción (si algo falla, la base queda exactamente como estaba).
param([Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-f]{40}$')][string]$Commit)
$ErrorActionPreference = 'Stop'
& {
    $bin = @('C:\Program Files\PostgreSQL\19\bin','C:\Program Files\PostgreSQL\18\bin','C:\Program Files\PostgreSQL\17\bin','C:\Program Files\PostgreSQL\16\bin') | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'psql.exe') } | Select-Object -First 1
    if (!$bin) { throw 'Falta psql (PostgreSQL 16 o posterior).' }
    $psql = Join-Path $bin 'psql.exe'; $pgdump = Join-Path $bin 'pg_dump.exe'; $pgrestore = Join-Path $bin 'pg_restore.exe'
    $ca = Join-Path $env:USERPROFILE 'isrgrootx1.pem'
    if (!(Test-Path -LiteralPath $ca)) { throw 'Falta el certificado TLS isrgrootx1.pem en tu carpeta de usuario.' }
    if (!(Test-NetConnection 127.24.1.1 -Port 5432 -InformationLevel Quiet)) { throw 'Abre primero el tunel privado Northflank.' }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('nova-upgrade-' + [guid]::NewGuid().ToString('N'))
    $secret = $null
    $envNames = @('PGHOST','PGHOSTADDR','PGPORT','PGUSER','PGPASSWORD','PGSSLMODE','PGSSLROOTCERT','PGCLIENTENCODING')
    $previous = @{}
    foreach ($n in $envNames) { $previous[$n] = [Environment]::GetEnvironmentVariable($n,'Process') }
    function SqlScalar($sql) {
        $result = & $psql -X -w -qAt -v ON_ERROR_STOP=1 -d nova_imperium -c $sql
        if ($LASTEXITCODE -ne 0) { throw 'Error SQL. Actualizacion detenida sin cambios.' }
        return (($result -join '').Trim())
    }
    try {
        New-Item -ItemType Directory -Path $temp | Out-Null
        $zip = Join-Path $temp 'source.zip'
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/jonelpd/-Nova-Imperium/archive/$Commit.zip" -OutFile $zip
        Expand-Archive -LiteralPath $zip -DestinationPath $temp
        $dirs = @(Get-ChildItem -LiteralPath $temp -Directory)
        if ($dirs.Count -ne 1) { throw 'Archivo fuente inesperado.' }
        $sqlFile = Join-Path $dirs[0].FullName 'deploy\upgrade-1.8.sql'
        if (!(Test-Path -LiteralPath $sqlFile)) { throw 'Ese commit no contiene deploy/upgrade-1.8.sql.' }
        $hash = (Get-FileHash -LiteralPath $sqlFile -Algorithm SHA256).Hash.ToLower()
        Write-Host "upgrade-1.8.sql SHA-256: $hash"

        $secret = Read-Host 'Pega POSTGRES_URI_ADMIN de Northflank' -AsSecureString
        $uri = [uri]([pscredential]::new('nf',$secret).GetNetworkCredential().Password.Trim())
        if (!$uri.IsAbsoluteUri -or $uri.Scheme -notin @('postgres','postgresql') -or $uri.Host -notmatch '^primary\.nova-imperium-db--[a-z0-9]+\.addon\.code\.run$' -or $uri.UserInfo -notmatch ':') { throw 'URI administrativa inesperada.' }
        $pair = $uri.UserInfo -split ':',2
        $env:PGHOST = $uri.Host
        $env:PGHOSTADDR = '127.24.1.1'
        $env:PGPORT = '5432'
        $env:PGUSER = [uri]::UnescapeDataString($pair[0])
        $env:PGPASSWORD = [uri]::UnescapeDataString($pair[1])
        $env:PGSSLMODE = 'verify-full'
        $env:PGSSLROOTCERT = $ca
        $env:PGCLIENTENCODING = 'UTF8'
        $uri=$null; $pair=$null

        if ((SqlScalar "SELECT (to_regclass('nova.planets') IS NOT NULL AND to_regclass('nova.moons') IS NULL)::int") -ne '1') { throw 'La base no esta en el estado esperado (sin Nova o ya actualizada). No se ha cambiado nada.' }
        Write-Host ('Estado actual: ' + (SqlScalar "SELECT count(*)||' planetas, '||(SELECT count(*) FROM nova.empires)||' imperios, universos: '||(SELECT string_agg(slug||'='||state,', ') FROM nova.universes) FROM nova.planets"))

        # 1) Copia de seguridad verificada antes de tocar nada.
        $backupDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'NovaImperium-backups'
        New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
        $backup = Join-Path $backupDir ('nova_imperium-antes-1.8-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.dump')
        & $pgdump -w -Fc -d nova_imperium -f $backup
        if ($LASTEXITCODE -ne 0) { throw 'Fallo la copia de seguridad. No se ha cambiado nada.' }
        & $pgrestore --list $backup | Out-Null
        if ($LASTEXITCODE -ne 0 -or (Get-Item -LiteralPath $backup).Length -lt 100000) { throw 'La copia de seguridad no es valida. No se ha cambiado nada.' }
        Write-Host ("Copia de seguridad verificada: $backup (" + [math]::Round((Get-Item -LiteralPath $backup).Length/1KB) + ' KB)') -ForegroundColor Green

        # 2) Actualizacion en una sola transaccion.
        if ((Read-Host 'Escribe ACTUALIZAR para aplicar Alpha 1.8') -cne 'ACTUALIZAR') { throw 'Cancelado. La copia queda guardada; la base no ha cambiado.' }
        & $psql -X -w -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f $sqlFile
        if ($LASTEXITCODE -ne 0) { throw 'Actualizacion fallida; transaccion revertida. La base sigue como antes. No repitas sin revisar el error.' }
        & $psql -X -w -v ON_ERROR_STOP=1 -d nova_imperium -c "SELECT count(*) AS planetas,(SELECT count(*) FROM nova.unit_catalog) AS unidades,(SELECT count(*) FROM nova.moons) AS lunas FROM nova.planets;" -c "SELECT slug,state FROM nova.universes;"
        Write-Host 'ACTUALIZACION ALPHA 1.8 COMPLETADA. Universo y razas sin cambios. Ya se puede desplegar el codigo nuevo de la API y el worker.' -ForegroundColor Green
    } finally {
        foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n,$previous[$n],'Process') }
        if ($null -ne $secret) { $secret.Dispose() }
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}
