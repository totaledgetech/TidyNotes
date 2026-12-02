function Initialize-TidyNotes {
    <#
    .SYNOPSIS
        Creates the notes folder and an empty inbox if they do not exist yet.
    .DESCRIPTION
        Safe to run repeatedly: existing folders and files are never changed.
    #>
    [CmdletBinding()]
    param()

    $config = Get-TidyNotesConfig

    if (-not (Test-Path -LiteralPath $config.NotesDir)) {
        New-Item -ItemType Directory -Path $config.NotesDir | Out-Null
    }

    if (-not (Test-Path -LiteralPath $config.InboxPath)) {
        New-Item -ItemType File -Path $config.InboxPath | Out-Null
    }

    $config
}
