function notes {
    <#
    .SYNOPSIS
        Find, view and search your notes.
    .DESCRIPTION
        notes                 list all notes, newest first
        notes Git             show the note called Git (case-insensitive, unambiguous prefix works)
        notes some words      search every note for that phrase (case-insensitive, literal)
        notes -Tag ai         list notes with a tag
        notes 'a.*b' -Regex   search with a regular expression
        notes -s how do I undo a commit          search by meaning, not by words (-s is short for -Semantic)
        notes -r 2            read the whole section of result 2 from that search (-r is short for -Read)
        notes -e 2            open result 2 in your editor, at its line (-e is short for -Edit)
    .EXAMPLE
        notes ollama pull
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][string]$Name,
        [Parameter(ValueFromRemainingArguments)][string[]]$Rest,
        [string]$Tag,
        [switch]$Regex,
        # Search by meaning (needs the embedding model: ollama pull nomic-embed-text). -s for short.
        [Alias('s')][switch]$Semantic,
        [int]$Top = 6,
        # Show the full section of this result number. Alone, it uses the last search by meaning.
        [Alias('r')][int]$Read,
        # Open this result number in your editor, at its line.
        [Alias('e')][int]$Edit
    )

    $term = (@($Name) + @($Rest) | Where-Object { $_ }) -join ' '

    $pick = $PSBoundParameters.ContainsKey('Read') -or $PSBoundParameters.ContainsKey('Edit')
    if ($pick -and -not $Semantic) {
        if ($term) { Write-Host '-r and -e pick a result of a search by meaning: notes -s <question>, then notes -r 1' -ForegroundColor DarkGray; return }
    }

    if ($Semantic) {
        if (-not $term) { Write-Host 'Say what you are looking for, for example: notes -Semantic how do I undo a commit' -ForegroundColor DarkGray; return }
        $hits = @(Search-TidyNotesNote -Text $term -Semantic -Top $Top)
        if ($hits.Count -eq 0) { Write-Host 'There are no notes to search yet.' -ForegroundColor DarkGray; return }
        if (-not $pick) { Format-TidyNotesSemanticResult -Results $hits | Write-Host; return }
    }

    if ($pick) {
        try {
            if ($PSBoundParameters.ContainsKey('Read')) { Show-TidyNotesSection -Number $Read -ErrorAction Stop }
            if ($PSBoundParameters.ContainsKey('Edit')) {
                $result = Get-TidyNotesLastResult -Number $Edit
                Edit-TidyNotesNote -Name $result.Note -Line $result.LineNumber
            }
        }
        catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
        return
    }

    if ($Tag) {
        $found = @(Get-TidyNotesNote -Tag $Tag)
        if ($found.Count -eq 0) { Write-Host "No notes are tagged '$Tag'." -ForegroundColor DarkGray; return }
        ($found | Format-Table Name, @{ Label = 'Updated'; Expression = { $_.Updated.ToString('yyyy-MM-dd') } },
            @{ Label = 'Tags'; Expression = { $_.Tags -join ', ' } } -AutoSize | Out-String -Width 200).TrimEnd() | Write-Host
        return
    }

    if (-not $term) {
        $all = @(Get-TidyNotesNote)
        if ($all.Count -eq 0) { Write-Host 'There are no notes yet. Capture something, then run tidy.' -ForegroundColor DarkGray; return }
        ($all | Format-Table Name, @{ Label = 'Updated'; Expression = { $_.Updated.ToString('yyyy-MM-dd') } },
            @{ Label = 'Tags'; Expression = { $_.Tags -join ', ' } } -AutoSize | Out-String -Width 200).TrimEnd() | Write-Host
        return
    }

    # A name that matches one note shows that note, otherwise the words are a search.
    if (-not $Regex) {
        $note = Resolve-TidyNotesNote -Name $term
        if ($note) { Show-TidyNotesNote -Name $note.Name; return }
    }

    $results = @(Search-TidyNotesNote -Text $term -Regex:$Regex -MaxPerNote 10)
    if ($results.Count -eq 0) { Write-Host "No notes match '$term'." -ForegroundColor DarkGray; return }

    Format-TidyNotesSearchResult -Results $results -Pattern $term -Regex:$Regex | Write-Host
}
