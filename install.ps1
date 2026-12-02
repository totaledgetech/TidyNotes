<#
.SYNOPSIS
    Installs TidyNotes. Run from the repository root.
.DESCRIPTION
    Works from Windows PowerShell 5.1 (a fresh machine) and from PowerShell 7:
    when PowerShell 7 is missing it is installed with winget and this script relaunches itself in it.
    Everything else is done by Install-TidyNotes in the module. Safe to run again.

      .\install.ps1                      ask where the notes should live, then set everything up
      .\install.ps1 -Yes                 accept all defaults
      .\install.ps1 -NotesDir D:\Notes   choose the notes folder up front
      .\install.ps1 -TidyModel <model>   choose models (-CaptureModel, -TidyModel, -EmbeddingModel)
      .\install.ps1 -WhatIf              show what would happen, change nothing
      .\install.ps1 -Uninstall           remove the profile block and the logon shortcut

    If scripts are blocked on this machine, start it with:
      powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$NotesDir,
    [string]$CaptureModel,
    [string]$TidyModel,
    [string]$EmbeddingModel,
    [switch]$SkipDependencies,
    [switch]$SkipModels,
    [switch]$SkipHotkeys,
    [switch]$SkipProfile,
    [switch]$InstallNeovim,
    [switch]$Yes,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

# This part must stay valid Windows PowerShell 5.1 syntax: no ternary operators, no ?? and no &&.
if ($PSVersionTable.PSVersion.Major -lt 7) {
    $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
    if (-not $pwsh) { $known = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'; if (Test-Path $known) { $pwsh = Get-Item $known } }

    if (-not $pwsh) {
        Write-Host 'PowerShell 7 is required. Installing it with winget...' -ForegroundColor Cyan
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            throw 'winget was not found. Install "App Installer" from the Microsoft Store, or install PowerShell 7 from https://aka.ms/powershell, then run this script again.'
        }
        if ($WhatIfPreference) { Write-Host 'What if: would install Microsoft.PowerShell with winget and relaunch.'; return }
        winget install --id Microsoft.PowerShell -e --silent --accept-package-agreements --accept-source-agreements
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
        $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
        if (-not $pwsh) { $known = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'; if (Test-Path $known) { $pwsh = Get-Item $known } }
        if (-not $pwsh) { throw 'PowerShell 7 was installed but could not be found. Open a new terminal and run this script again.' }
    }

    $forward = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
    foreach ($entry in $PSBoundParameters.GetEnumerator()) {
        if ($entry.Value -is [System.Management.Automation.SwitchParameter]) {
            if ($entry.Value.IsPresent) { $forward += "-$($entry.Key)" }
        }
        else { $forward += "-$($entry.Key)"; $forward += [string]$entry.Value }
    }
    $exe = if ($pwsh.Source) { $pwsh.Source } else { $pwsh.FullName }
    & $exe @forward
    exit $LASTEXITCODE
}

Import-Module (Join-Path $PSScriptRoot 'src\TidyNotes\TidyNotes.psd1') -Force

if ($Uninstall) {
    Uninstall-TidyNotes -WhatIf:$WhatIfPreference
    return
}

$bound = @{} + $PSBoundParameters
$null = $bound.Remove('Uninstall')
$null = Install-TidyNotes @bound
