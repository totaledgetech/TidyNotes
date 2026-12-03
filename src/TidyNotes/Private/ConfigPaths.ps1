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
        # Context window in tokens. Ollama's own default is small and silently truncates long
        # input, so we set it explicitly. Raise it for long captures if your hardware allows.
        NumCtx       = '8192'
        # Thinking models (for example qwen3 and gemma4) reason before they answer, which is slower.
        # off = switch thinking off (fast, and safe: a small thinking model can overthink until it runs out of context
        # and give no answer). auto = the model's own default, which can be a little more accurate on large models.
        # Measure the effect with Test-TidyNotesModel -Thinking Auto, Off.
        CaptureThinking = 'off'
        TidyThinking    = 'off'
        # The model that turns notes and questions into vectors for search by meaning (notes -Semantic).
        # nomic-embed-text is small (274 MB). Install it with: ollama pull nomic-embed-text
        EmbeddingModel  = 'nomic-embed-text'
        # on = after Win+; a small window suggests a topic you can accept or change. off = never ask.
        AskTopic        = 'on'
        # Program used by editnote. Falls back to $env:EDITOR, then notepad, then edit, if it is not installed.
        Editor       = 'nvim'
    }
}
