# TidyNotes module loader.
# Dot-sources every .ps1 in Private\ (internal helpers) and Public\ (exported commands).

$script:ModuleRoot = $PSScriptRoot

foreach ($folder in 'Private', 'Public') {
    $path = Join-Path $PSScriptRoot $folder
    if (Test-Path $path) {
        Get-ChildItem -Path $path -Filter '*.ps1' -File | ForEach-Object { . $_.FullName }
    }
}
