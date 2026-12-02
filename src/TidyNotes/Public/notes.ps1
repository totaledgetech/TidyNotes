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
    .EXAMPLE
        notes ollama pull
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][string]$Name,
        [Parameter(ValueFromRemainingArguments)][string[]]$Rest,
        [string]$Tag,
        [switch]$Regex
    )

    $term = (@($Name) + @($Rest) | Where-Object { $_ }) -join ' '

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
