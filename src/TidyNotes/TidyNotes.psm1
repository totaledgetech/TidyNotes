# TidyNotes module loader.
# Dot-sources every .ps1 in Private\ (internal helpers) and Public\ (exported commands).

$script:ModuleRoot = $PSScriptRoot

foreach ($folder in 'Private', 'Public') {
    $path = Join-Path $PSScriptRoot $folder
    if (Test-Path $path) {
        Get-ChildItem -Path $path -Filter '*.ps1' -File | ForEach-Object { . $_.FullName }
    }
}

# Tab completion. These script blocks are defined here, so they can call the module's own functions.
Register-ArgumentCompleter -CommandName 'notes', 'editnote', 'Show-TidyNotesNote', 'Edit-TidyNotesNote', 'Get-TidyNotesNote' `
    -ParameterName 'Name' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete)
    try {
        $word  = ($wordToComplete -replace "^['`"]|['`"]$", '').Trim()
        $names = @(Get-TidyNotesNote | ForEach-Object { $_.Name } | Sort-Object)

        $hits = @($names | Where-Object { $_.StartsWith($word, [StringComparison]::OrdinalIgnoreCase) })
        if ($hits.Count -eq 0 -and $word) { $hits = @($names | Where-Object { $_ -like "*$word*" }) }

        foreach ($name in $hits) {
            $text = if ($name -match '[\s'']') { "'" + ($name -replace "'", "''") + "'" } else { $name }
            [System.Management.Automation.CompletionResult]::new($text, $name, 'ParameterValue', $name)
        }
    }
    catch { }
}

Register-ArgumentCompleter -CommandName 'editnote', 'Edit-TidyNotesNote' -ParameterName 'Section' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    try {
        # Unquoted multi-word note names arrive in two parts: editnote wsl 2 -s
        $note = (@($fakeBoundParameters['Name']) + @($fakeBoundParameters['Rest']) | Where-Object { $_ }) -join ' '
        if ($note) { Get-TidyNotesSectionCompletion -NoteName $note -Word $wordToComplete }
    }
    catch { }
}

Register-ArgumentCompleter -CommandName 'Set-TidyNotesConfig' -ParameterName 'Name' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete)
    (Get-TidyNotesDefaults).Keys | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}

Register-ArgumentCompleter -CommandName 'Test-TidyNotesModel' -ParameterName 'Model' -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete)
    try {
        Get-TidyNotesInstalledModel | Where-Object { $_.Name -like "$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_.Name, $_.Name, 'ParameterValue', "$($_.Name) ($($_.SizeGB) GB)")
        }
    }
    catch { }
}