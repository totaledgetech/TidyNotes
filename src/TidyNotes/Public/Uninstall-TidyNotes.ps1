function Uninstall-TidyNotes {
    <#
    .SYNOPSIS
        Removes what Install-TidyNotes added: the profile import block and the logon shortcut.
    .DESCRIPTION
        Your notes, your settings, Ollama and its models, and the programs installed by winget are NOT touched.
        Use -WhatIf to preview.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(DontShow)][string]$ProfilePath,
        [Parameter(DontShow)][string]$StartupDir
    )

    if (-not $ProfilePath) { $ProfilePath = $PROFILE.CurrentUserCurrentHost }
    if (-not $StartupDir)  { $StartupDir  = [Environment]::GetFolderPath('Startup') }
    $shortcut = Join-Path $StartupDir 'TidyNotes.lnk'

    if ($PSCmdlet.ShouldProcess($ProfilePath, 'Remove the TidyNotes import block')) {
        if (Remove-TidyNotesProfileBlock -ProfilePath $ProfilePath) { Write-TidyNotesStep OK "Removed the import block from $ProfilePath" }
        else { Write-TidyNotesStep Skipped 'No TidyNotes block in the profile' }
    }
    if (Test-Path -LiteralPath $shortcut) {
        if ($PSCmdlet.ShouldProcess($shortcut, 'Remove the logon shortcut')) {
            Remove-Item -LiteralPath $shortcut -Force
            Write-TidyNotesStep OK "Removed $shortcut"
        }
    }
    else { Write-TidyNotesStep Skipped 'No logon shortcut' }

    Write-Host "`nLeft in place: your notes, your settings, Ollama and its models, and any programs winget installed." -ForegroundColor DarkGray
    Write-Host 'If the hotkeys are running now, exit AutoHotkey from its tray icon.' -ForegroundColor DarkGray
}
