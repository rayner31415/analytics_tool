#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Registra as tarefas no Agendador de Tarefas do Windows (Task Scheduler) para
  executar core_django (Waitress) e analytics_fastapi (Uvicorn) automaticamente
  ao iniciar o servidor, sem necessidade de NSSM ou login de usuário.
#>
$ErrorActionPreference = "Stop"

$DjangoScript  = (Resolve-Path (Join-Path $PSScriptRoot "start_django.ps1")).Path
$FastApiScript = (Resolve-Path (Join-Path $PSScriptRoot "start_fastapi.ps1")).Path

function Register-BackendTask {
    param(
        [string]$TaskName,
        [string]$Description,
        [string]$ScriptPath
    )

    $action = New-ScheduledTaskAction `
        -Execute "powershell.exe" `
        -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""

    $trigger = New-ScheduledTaskTrigger -AtStartup

    $principal = New-ScheduledTaskPrincipal `
        -UserId "NT AUTHORITY\SYSTEM" `
        -LogonType ServiceAccount `
        -RunLevel Highest

    $settings = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 3 `
        -RestartInterval (New-TimeSpan -Minutes 1) `
        -MultipleInstances IgnoreNew

    Register-ScheduledTask `
        -TaskName $TaskName `
        -Description $Description `
        -Action $action `
        -Trigger $trigger `
        -Principal $principal `
        -Settings $settings `
        -Force | Out-Null

    Start-ScheduledTask -TaskName $TaskName
    Write-Host "[OK] Tarefa '$TaskName' registrada e iniciada." -ForegroundColor Green
}

Register-BackendTask `
    -TaskName "AnalyticsCoreDjango" `
    -Description "Analytical Tools - Backend Django (Waitress :8000)" `
    -ScriptPath $DjangoScript

Start-Sleep -Seconds 3

Register-BackendTask `
    -TaskName "AnalyticsFastAPI" `
    -Description "Analytical Tools - Backend FastAPI/DuckDB (Uvicorn :8001)" `
    -ScriptPath $FastApiScript

Write-Host "`nLogs disponiveis em: $(Join-Path $PSScriptRoot 'logs')" -ForegroundColor Cyan

