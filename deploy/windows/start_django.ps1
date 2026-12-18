# Inicia o backend core_django via Waitress (Windows Server)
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

$PythonExe   = Join-Path $RootDir ".venv\Scripts\python.exe"
$WaitressExe = Join-Path $RootDir ".venv\Scripts\waitress-serve.exe"
$DjangoDir   = Join-Path $RootDir "core_django"
$LogFile     = Join-Path $LogDir "django.log"

Set-Location $DjangoDir
& $PythonExe manage.py migrate --noinput *>> $LogFile
& $PythonExe manage.py seed_demo *>> $LogFile
& $WaitressExe --host=127.0.0.1 --port=8000 --threads=8 config.wsgi:application *>> $LogFile

