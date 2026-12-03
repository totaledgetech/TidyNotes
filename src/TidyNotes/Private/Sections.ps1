# Internal: finding one section of a note, and remembering the last search so its results can be opened by number.

$script:LastSemanticResults = @()

function Get-TidyNotesSection {
    <#
    Returns the section that starts at a heading: everything up to the next heading of the same or a
    higher level, so subsections are included. Headings inside code fences do not count. LineNumber and
    Heading come from a search result; if the note has changed since, the heading with that text nearest
    to the line is used. Returns $null when the heading is gone.
    A title (level 1) section that would run past 200 lines is cut at its first subheading, because it
    is usually the whole file. Heading '(top)' means the text before the first heading.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][int]$LineNumber,
        [Parameter(Mandatory)][string]$Heading
    )

    $lines = [System.IO.File]::ReadAllLines($Path)
    $start = 0
    if ($lines.Count -gt 0 -and $lines[0].Trim() -eq '---') {
        for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim() -eq '---') { $start = $i + 1; break } }
    }

    $headings = [System.Collections.Generic.List[object]]::new()
    $inFence = $false
    for ($i = $start; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line.Contains('```') -and $line -match '^\s*```') { $inFence = -not $inFence; continue }
        if (-not $inFence -and $line.StartsWith('#') -and $line -match '^(#{1,6})\s+(.+?)\s*#*\s*$') {
            $headings.Add([pscustomobject]@{ Index = $i; Level = $Matches[1].Length; Text = $Matches[2] })
        }
    }

    $truncated = $false
    if ($Heading -eq '(top)') {
        $from = $start
        $to   = if ($headings.Count -gt 0) { $headings[0].Index } else { $lines.Count }
    }
    else {
        $target = $headings | Where-Object { $_.Text -ceq $Heading } |
            Sort-Object { [Math]::Abs($_.Index - ($LineNumber - 1)) } | Select-Object -First 1
        if (-not $target) { return $null }

        $from  = $target.Index
        $after = $headings.IndexOf($target) + 1
        $to    = $lines.Count
        for ($k = $after; $k -lt $headings.Count; $k++) {
            if ($headings[$k].Level -le $target.Level) { $to = $headings[$k].Index; break }
        }
        if ($target.Level -eq 1 -and ($to - $from) -gt 200 -and $after -lt $headings.Count -and $headings[$after].Index -lt $to) {
            $to = $headings[$after].Index
            $truncated = $true
        }
    }

    # Drop the blank lines and "---" rules that separate this section from the next.
    while ($to -gt $from -and $lines[$to - 1].Trim() -in '', '---') { $to-- }
    if ($to -le $from) { return $null }

    [pscustomobject]@{
        Heading   = $Heading
        StartLine = $from + 1
        EndLine   = $to
        Truncated = $truncated
        Text      = $lines[$from..($to - 1)] -join "`n"
    }
}

function Get-TidyNotesLastResult {
    # Result number N (starting at 1) of the last search by meaning in this session.
    param([Parameter(Mandatory)][int]$Number)

    $results = @($script:LastSemanticResults)
    if ($results.Count -eq 0) { throw 'There is no search to pick from yet. Search first, for example: notes -s how do I undo a commit' }
    if ($Number -lt 1 -or $Number -gt $results.Count) { throw "There is no result $Number. The last search returned $($results.Count)." }
    $results[$Number - 1]
}
