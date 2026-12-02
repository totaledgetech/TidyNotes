$result = wsl bash -lc "tidy"

$processedLine = ($result | Select-String '^PROCESSED=').Line
$updatedLine   = ($result | Select-String '^UPDATED=').Line

$processed = $processedLine -replace '^PROCESSED=', ''
$updated   = $updatedLine   -replace '^UPDATED=', ''

if ([string]::IsNullOrWhiteSpace($updated)) {
    $message = "No notes updated"
}
else {
    $message = "$processed Notes Processed"
}
$ImagePath = Join-Path -Path $PSScriptRoot -ChildPath "..\assets\TidyNotes.png"
New-BurntToastNotification `
    -Text "TidyNotes", $message, $updated -AppLogo $ImagePath
