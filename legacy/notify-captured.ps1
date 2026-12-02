# notify-captured.ps1

Import-Module BurntToast

$ImagePath = Join-Path -Path $PSScriptRoot -ChildPath "..\assets\TidyNotes.png"

New-BurntToastNotification `
    -Text "TidyNotes", "Note Captured" -AppLogo $ImagePath
