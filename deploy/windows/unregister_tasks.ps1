#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Para e remove as tarefas agendadas AnalyticsCoreDjango e AnalyticsFastAPI.
#>
$ErrorActionPreference = "SilentlyContinue"

foreach ($name in @("AnalyticsFastAPI", "AnalyticsCoreDjango")) {
    Stop-ScheduledTask -TaskName $name
    Unregister-ScheduledTask -TaskName $name -Confirm:$false
    Write-Host "[OK] Tarefa '$name' removida." -ForegroundColor Yellow
}

