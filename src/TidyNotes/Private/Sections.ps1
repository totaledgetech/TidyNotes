# Internal: finding one section of a note, and remembering the last search so its results can be opened by number.

$script:LastSemanticResults = @()

function Get-TidyNotesHeading {
    <#
    Lists the headings in a note's lines, top to bottom, as Index (0-based line), Level and Text.
    The frontmatter and anything inside code fences are skipped.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines)

    $start = Get-TidyNotesBodyStart -Lines $Lines
    $inFence = $false
    for ($i = $start; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if ($line.Contains('```') -and $line -match '^\s*```') { $inFence = -not $inFence; continue }
        if (-not $inFence -and $line.StartsWith('#') -and $line -match '^(#{1,6})\s+(.+?)\s*#*\s*$') {
            [pscustomobject]@{ Index = $i; Level = $Matches[1].Length; Text = $Matches[2] }
        }
    }
}

function Get-TidyNotesBodyStart {
    # The index of the first line after the frontmatter, or 0 when there is none.
    param([Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines)

    if ($Lines.Count -gt 0 -and $Lines[0].Trim() -eq '---') {
        for ($i = 1; $i -lt $Lines.Count; $i++) { if ($Lines[$i].Trim() -eq '---') { return $i + 1 } }
    }
    0
}

function Find-TidyNotesHeading {
    <#
    Matches a typed section name against headings of level 2 and deeper (the level 1 title can cover
    the whole note). Ignores case. Exact matches win; otherwise headings that start with the name.
    Returns every match, so the caller decides what to do when there are none or several.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Headings,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name
    )

    $wanted = $Name.Trim()
    if (-not $wanted) { return }

    $sections = @($Headings | Where-Object { $_.Level -ge 2 })
    $exact = @($sections | Where-Object { $_.Text -eq $wanted })
    if ($exact.Count -gt 0) { return $exact }

    $sections | Where-Object { $_.Text.StartsWith($wanted, [StringComparison]::OrdinalIgnoreCase) }
}

function Get-TidyNotesSectionCompletion {
    <#
    Tab completion results for a section name: the note's headings of level 2 and deeper that start
    with the typed word, or contain it when none start with it. In the order they appear in the note.
    #>
    param(
        [Parameter(Mandatory)][string]$NoteName,
        [AllowEmptyString()][AllowNull()][string]$Word
    )

    $note = Resolve-TidyNotesNote -Name $NoteName
    if (-not $note) { return }

    $typed = ([string]$Word -replace "^['`"]|['`"]$", '').Trim()
    $names = @(Get-TidyNotesHeading -Lines ([System.IO.File]::ReadAllLines($note.Path)) |
        Where-Object { $_.Level -ge 2 } | ForEach-Object { $_.Text } | Select-Object -Unique)

    $hits = @($names | Where-Object { $_.StartsWith($typed, [StringComparison]::OrdinalIgnoreCase) })
    if ($hits.Count -eq 0 -and $typed) { $hits = @($names | Where-Object { $_.Contains($typed, [StringComparison]::OrdinalIgnoreCase) }) }

    foreach ($name in $hits) {
        # Anything beyond a plain word is quoted: headings often hold spaces, brackets or symbols.
        $text = if ($name -match '^\w[\w.-]*$') { $name }
        else { "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($name) + "'" }
        [System.Management.Automation.CompletionResult]::new($text, $name, 'ParameterValue', $name)
    }
}

function Get-TidyNotesSectionEnd {
    <#
    The index of the line after a section's last line of content. The section runs to the next heading
    of the same or a higher level; the blank lines and "---" rules before that heading are not part of it.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines,
        [Parameter(Mandatory)][object[]]$Headings,
        [Parameter(Mandatory)][object]$Target
    )

    $next = $Headings | Where-Object { $_.Index -gt $Target.Index -and $_.Level -le $Target.Level } | Select-Object -First 1
    $end  = if ($next) { $next.Index } else { $Lines.Count }
    while ($end -gt $Target.Index + 1 -and $Lines[$end - 1].Trim() -in '', '---') { $end-- }
    $end
}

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
    $start    = Get-TidyNotesBodyStart -Lines $lines
    $headings = @(Get-TidyNotesHeading -Lines $lines)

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
        $after = [array]::IndexOf($headings, $target) + 1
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
