# Inicia o backend analytics_fastapi via Uvicorn (1 worker para lock do DuckDB)
$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$LogDir  = Join-Path $PSScriptRoot "logs"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

# Carrega variáveis do .env na raiz do projeto (se existir)
$EnvFile = Join-Path $RootDir ".env"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
            $idx = $line.IndexOf("=")
            $k = $line.Substring(0, $idx).Trim()
            $v = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
            [Environment]::SetEnvironmentVariable($k, $v, "Process")
        }
    }
}

if (-not $env:CORE_DJANGO_URL) {
    $env:CORE_DJANGO_URL = "http://127.0.0.1:8000/api"
}

$UvicornExe = Join-Path $RootDir ".venv\Scripts\uvicorn.exe"
$FastApiDir = Join-Path $RootDir "analytics_fastapi\app"
$LogFile    = Join-Path $LogDir "fastapi.log"

Set-Location $FastApiDir
& $UvicornExe main:app --host 127.0.0.1 --port 8001 --workers 1 *>> $LogFile

