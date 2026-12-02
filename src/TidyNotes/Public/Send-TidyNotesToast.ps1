function Send-TidyNotesToast {
    <#
    .SYNOPSIS
        Shows a Windows toast notification with the TidyNotes icon.
    .DESCRIPTION
        Uses BurntToast. If it is not installed, a warning is written instead and nothing else happens,
        so a missing notification module can never break capture or tidy.
        A toast with the same -Id replaces the previous one (used to swap "Capturing..." for the result).
        Level changes the title marker: Info "TidyNotes", Warning "TidyNotes ⚠", Error "TidyNotes ✖"
        (errors are also sent as urgent toasts).
    .EXAMPLE
        Send-TidyNotesToast -Text 'Captured', 'Ollama Installation' -Level Info
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Text,
        [ValidateSet('Info', 'Warning', 'Error')][string]$Level = 'Info',
        [string]$Id,
        [switch]$Silent
    )

    if (-not (Get-Module BurntToast) -and -not (Get-Module -ListAvailable BurntToast)) {
        Write-Warning "BurntToast is not installed, so no notification was shown: $($Text -join ' - ')"
        return
    }
    Import-Module BurntToast -ErrorAction Stop

    $title = switch ($Level) {
        'Warning' { 'TidyNotes ⚠' }
        'Error'   { 'TidyNotes ✖' }
        default   { 'TidyNotes' }
    }

    $params = @{ Text = @($title) + @($Text | Select-Object -First 2) }

    $icon = (Get-TidyNotesConfig).IconPath
    if ($icon) { $params['AppLogo'] = $icon }
    if ($Id) { $params['UniqueIdentifier'] = $Id }
    if ($Silent) { $params['Silent'] = $true }
    if ($Level -eq 'Error') { $params['Urgent'] = $true }

    New-BurntToastNotification @params
}
