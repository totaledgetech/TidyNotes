# Internal helpers for locating the config file and the built-in defaults.

function Get-TidyNotesConfigPath {
    # TIDYNOTES_CONFIG lets tests (or advanced users) point at a different file.
    if ($env:TIDYNOTES_CONFIG) { return $env:TIDYNOTES_CONFIG }

    $appData = [Environment]::GetFolderPath('ApplicationData')
    Join-Path $appData 'TidyNotes\config.json'
}

function Get-TidyNotesDefaults {
    [ordered]@{
        # Where your notes live. Override with Set-TidyNotesConfig or the TIDYNOTES_DIR env var.
        NotesDir     = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Notes'
        OllamaUrl    = 'http://localhost:11434'
        # A different model can be used per stage (small and fast for capture, stronger for tidy).
        CaptureModel = 'gemma3:4b'
        TidyModel    = 'gemma3:4b'
    }
}
