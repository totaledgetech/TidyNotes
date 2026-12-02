$text = Get-Clipboard -Raw

if (-not $text) {

 Write-Host "Clipboard is empty."

 exit

}

$text | wsl bash -lc "capture"

& "$PSScriptRoot\notify-captured.ps1"
