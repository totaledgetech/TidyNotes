# Internal helpers for reading the notes folder and writing notes.

$script:ReservedNoteNames = @('inbox', 'con', 'prn', 'aux', 'nul') + (1..9 | ForEach-Object { "com$_"; "lpt$_" })

function ConvertTo-TidyNotesSafeName {
    <#
    Turns a model-suggested note name into something safe to use as a file name.
    Returns $null when nothing usable is left (empty, reserved, or only punctuation).
    #>
    param([AllowEmptyString()][AllowNull()][string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }

    $n = ($Name -split '\r?\n')[0]                              # first line only
    $n = $n -replace '\.md$', ''                                # the model may add an extension
    $n = $n -replace '[\\/:*?"<>|\x00-\x1f]', ' '               # characters Windows forbids
    $n = $n -replace '^[#\s*_`>.\-]+', '' -replace '[\s.]+$', ''  # markdown decoration, edge dots
    $n = ($n -replace '\s+', ' ').Trim()

    if ($n.Length -gt 50) { $n = $n.Substring(0, 50).Trim() }
    if ([string]::IsNullOrWhiteSpace($n)) { return $null }
    if ($n.ToLowerInvariant() -in $script:ReservedNoteNames) { return $null }

    $n
}

function ConvertTo-TidyNotesTagList {
    # Lowercase, hyphenated, no punctuation, no duplicates, at most $Max tags.
    param([AllowNull()]$Tags, [int]$Max = 3)

    @($Tags | ForEach-Object {
            ([string]$_).ToLowerInvariant() -replace '[^a-z0-9\s-]', '' -replace '\s+', '-' -replace '^-+|-+$', ''
        } | Where-Object { $_ } | Select-Object -Unique | Select-Object -First $Max)   # unique BEFORE first
}

function Get-TidyNotesIndex {
    # One entry per note in the notes folder (top level only): Name, Path, Tags, Description.
    param([Parameter(Mandatory)][string]$NotesDir)

    if (-not (Test-Path -LiteralPath $NotesDir)) { return @() }

    @(Get-ChildItem -LiteralPath $NotesDir -Filter '*.md' -File |
        Where-Object { $_.Name -ne 'inbox.md' -and $_.Name -notlike '.*' } |
        ForEach-Object {
            $head = @(Get-Content -LiteralPath $_.FullName -TotalCount 30 -Encoding utf8)
            $tags = @()
            $desc = ''

            if ($head.Count -gt 0 -and $head[0].Trim() -eq '---') {
                $end = [array]::IndexOf($head, '---', 1)
                if ($end -gt 0) {
                    $line = $head[1..($end - 1)] | Where-Object { $_ -match '^tags:\s*\[(.*)\]\s*$' } | Select-Object -First 1
                    if ($line -match '^tags:\s*\[(.*)\]\s*$') {
                        $tags = @($Matches[1] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    }
                }
            }
            $descLine = $head | Where-Object { $_ -match '^>\s+\S' } | Select-Object -First 1
            if ($descLine) { $desc = ($descLine -replace '^>\s+', '').Trim() }

            [pscustomobject]@{
                Name        = $_.BaseName
                Path        = $_.FullName
                Tags        = $tags
                Description = $desc
                Updated     = $_.LastWriteTime
            }
        })
}

function Select-TidyNotesCandidates {
    <#
    Narrows a large notes collection to the notes most likely to fit a snippet, by word overlap
    with each note's name, tags and description. Small collections are returned whole.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
        [Parameter(Mandatory)][string]$Text,
        [int]$Max = 30
    )

    if ($Index.Count -le $Max) { return @($Index) }

    $words = @{}
    foreach ($w in ([regex]::Matches($Text.ToLowerInvariant(), '[a-z0-9]{3,}') | ForEach-Object { $_.Value })) { $words[$w] = $true }

    $scored = foreach ($note in $Index) {
        $score = 0
        foreach ($w in ([regex]::Matches($note.Name.ToLowerInvariant(), '[a-z0-9]{3,}') | ForEach-Object { $_.Value })) { if ($words[$w]) { $score += 3 } }
        foreach ($t in $note.Tags) { if ($words[$t.ToLowerInvariant()]) { $score += 2 } }
        foreach ($w in ([regex]::Matches($note.Description.ToLowerInvariant(), '[a-z0-9]{3,}') | ForEach-Object { $_.Value })) { if ($words[$w]) { $score += 1 } }
        [pscustomobject]@{ Note = $note; Score = $score }
    }

    @($scored | Sort-Object Score -Descending | Select-Object -First $Max | ForEach-Object { $_.Note })
}

function Format-TidyNotesSectionBody {
    # A fragment lives under the note's single "# Title", so stray # and ## headings are demoted to ###.
    # Lines inside fenced code blocks (for example shell comments) are left alone.
    param([Parameter(Mandatory)][string]$Body)

    $inFence = $false
    $lines = foreach ($line in ($Body -split '\r?\n')) {
        if ($line -match '^\s*```') { $inFence = -not $inFence; $line; continue }
        if (-not $inFence -and $line -match '^#{1,2}(\s+\S.*)$') { "###$($Matches[1])" } else { $line }
    }
    ($lines -join "`n").Trim()
}

function New-TidyNotesNoteText {
    # The text of a brand-new note: tags, title, one-line description, then the first section.
    param(
        [Parameter(Mandatory)][string]$Title,
        [string]$Description,
        [string[]]$Tags = @(),
        [Parameter(Mandatory)][string]$Heading,
        [Parameter(Mandatory)][string]$Body
    )

    $desc = ($Description -replace '\s+', ' ').Trim()
    if ($desc.Length -gt 200) { $desc = $desc.Substring(0, 200).Trim() }
    $descBlock = if ($desc) { "`n> $desc`n" } else { '' }

    "---`ntags: [$($Tags -join ', ')]`n---`n# $Title`n$descBlock`n---`n`n## $Heading`n`n$(Format-TidyNotesSectionBody $Body)`n"
}

function Add-TidyNotesSection {
    <#
    Appends a "## Heading" section to an existing note. Never writes a title: an existing note
    already has one, or deliberately does not. Skips the write when the same content is already
    there. Adds new tags to a single-line "tags: [...]" frontmatter entry, if the note has one.
    Returns 'Appended' or 'Duplicate'.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Heading,
        [Parameter(Mandatory)][string]$Body,
        [string[]]$Tags = @()
    )

    $existing = [System.IO.File]::ReadAllText($Path)
    $clean    = Format-TidyNotesSectionBody $Body

    if (($existing -replace '\s+', ' ').Contains(($clean -replace '\s+', ' '))) { return 'Duplicate' }

    $prefix  = if ($existing.EndsWith("`n") -or $existing.Length -eq 0) { '' } else { "`n" }
    $newText = $existing + $prefix + "`n---`n`n## $Heading`n`n$clean`n"

    if ($Tags.Count -gt 0 -and $newText -match '(?s)\A---\r?\n(.*?)\r?\n---\r?\n') {
        $frontmatter = $Matches[1]
        if ($frontmatter -match '(?m)^tags:\s*\[(.*)\]\s*$') {
            $current = @($Matches[1] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $merged  = @($current + $Tags | Select-Object -Unique | Select-Object -First 8)
            if ($merged.Count -ne $current.Count) {
                $line    = "tags: [$($merged -join ', ')]"
                $newText = ([regex]'(?m)^tags:\s*\[.*\]\s*$').Replace($newText, $line, 1)
            }
        }
    }

    Write-TidyNotesFileAtomic -Path $Path -Text $newText
    'Appended'
}
