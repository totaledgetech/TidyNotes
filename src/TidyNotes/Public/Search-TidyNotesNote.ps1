function Search-TidyNotesNote {
    <#
    .SYNOPSIS
        Searches all notes for text, case-insensitively, and returns the matches as objects.
    .DESCRIPTION
        The text is matched literally (symbols and apostrophes are safe) unless -Regex is given.
        No shell is involved. Each result has a Kind:
          Name  the note's name matches
          Tag   one of the note's tags matches (Text is the tag)
          Line  a line inside the note matches (LineNumber and Text are set)
          More  a note had more matching lines than -MaxPerNote (Text says how many)
        The frontmatter block at the top of a note is not searched; tags are reported as Tag results.

        With -Semantic the search is by meaning instead of by words: the question is compared with every
        section of every note using the embedding model, and the best section of each note is returned
        (Kind Semantic: Note, Heading, Score from 0 to 1, Text, LineNumber). The index is brought up to
        date first, which only re-embeds notes that changed.
    .EXAMPLE
        Search-TidyNotesNote "it's working"
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Text,
        [switch]$Regex,
        # 0 means no limit.
        [int]$MaxPerNote = 0,
        # Search by meaning rather than by words. -s for short.
        [Alias('s')][switch]$Semantic,
        # With -Semantic: how many notes to return.
        [int]$Top = 6
    )

    if ($Semantic) { return Search-TidyNotesSemantic -Query $Text -Top $Top }

    $source = if ($Regex) { $Text } else { [regex]::Escape($Text) }
    try   { $rx = [regex]::new($source, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase) }
    catch { throw "Invalid regular expression '$Text': $($_.Exception.Message)" }

    $notes = @(Get-TidyNotesIndex -NotesDir (Get-TidyNotesConfig).NotesDir | Sort-Object Name)

    foreach ($note in $notes) {
        if ($rx.IsMatch($note.Name)) {
            [pscustomobject]@{ Kind = 'Name'; Note = $note.Name; Path = $note.Path; LineNumber = 0; Text = $note.Name }
        }
        foreach ($tag in $note.Tags) {
            if ($rx.IsMatch($tag)) {
                [pscustomobject]@{ Kind = 'Tag'; Note = $note.Name; Path = $note.Path; LineNumber = 0; Text = $tag }
            }
        }

        $lines = [System.IO.File]::ReadAllLines($note.Path)
        $start = 0
        if ($lines.Count -gt 0 -and $lines[0].Trim() -eq '---') {
            for ($i = 1; $i -lt $lines.Count; $i++) {
                if ($lines[$i].Trim() -eq '---') { $start = $i + 1; break }
            }
        }

        $found = 0
        for ($i = $start; $i -lt $lines.Count; $i++) {
            $m = $rx.Match($lines[$i])
            if (-not $m.Success) { continue }
            $found++
            if ($MaxPerNote -gt 0 -and $found -gt $MaxPerNote) { continue }

            $line = $lines[$i].TrimEnd()
            if ($line.Length -gt 240) {
                # Show a window around the match instead of a wall of text.
                $from = [Math]::Max(0, $m.Index - 80)
                $line = '…' + $line.Substring($from, [Math]::Min(200, $line.Length - $from)) + '…'
            }
            [pscustomobject]@{ Kind = 'Line'; Note = $note.Name; Path = $note.Path; LineNumber = $i + 1; Text = $line }
        }

        if ($MaxPerNote -gt 0 -and $found -gt $MaxPerNote) {
            [pscustomobject]@{
                Kind = 'More'; Note = $note.Name; Path = $note.Path; LineNumber = 0
                Text = "(+$($found - $MaxPerNote) more matching lines)"
            }
        }
    }
}
