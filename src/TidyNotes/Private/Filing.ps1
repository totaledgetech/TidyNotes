# Internal: asks the model which note a fragment belongs in.

function Get-TidyNotesFilingPrompt {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Candidates,
        [string[]]$Vocabulary = @()
    )

    $list = if ($Candidates.Count -eq 0) { '(none yet)' } else {
        ($Candidates | ForEach-Object {
            $line = "- $($_.Name)"
            if ($_.Description) { $line += ": $($_.Description)" }
            if ($_.Tags.Count -gt 0) { $line += " [$($_.Tags -join ', ')]" }
            $line
        }) -join "`n"
    }
    $tagList = if ($Vocabulary.Count -eq 0) { '(none yet)' } else { $Vocabulary -join ', ' }

    @"
You file knowledge snippets into a personal notes collection. Each note covers one broad topic.

First rate how well the snippet fits the best existing note (fit):
- clearly: the snippet is about that note's own topic.
- partly: it only overlaps, or mentions something related (for example both involve Windows, or both involve code).
- no: nothing fits.
Be strict. A shared word or a related technology is NOT enough for clearly.

Then choose the target:
- If fit is clearly, use the name of that existing note.
- Otherwise use NEW and give newName: 1 to 3 words naming the main technology, product or subject. Prefer a broad reusable topic over a narrow detail, and name the topic itself, not a tool merely mentioned in passing. If the snippet is mainly a script or code, name it after the problem it solves. Proper capitalization, no punctuation.
- Always give a one-sentence description of what the note covers (it is only used when the note is new).
- Give up to 3 lowercase tags. Prefer tags from the existing tag list; add a new tag only when none fit.

Examples of good new names:
Linux support on Snapdragon X devices -> Snapdragon X
BitLocker recovery key rotation through Intune -> BitLocker
Vanta requires Azure Activity Log monitoring -> Vanta

Existing notes:
$list

Existing tags: $tagList
"@
}

function Format-TidyNotesDescription {
    # One clean sentence: first line only, no markdown or quotes, no "This note covers" preamble, ending in a period.
    param([AllowEmptyString()][AllowNull()][string]$Text, [Parameter(Mandatory)][string]$Fallback)

    $lines = @(([string]$Text -split '\r?\n') | Where-Object { $_.Trim() })
    $line  = if ($lines.Count -gt 0) { [string]$lines[0] } else { '' }   # selecting from nothing would give $null
    $d = $line.Trim() -replace '^[>#*\s"''`]+', '' -replace '[*\s"''`]+$', ''
    $d = $d -replace '(?i)^(this|the) note (covers|is about|describes|explains|discusses|details|outlines|documents|summarizes|records|contains|provides)\s+', ''
    $d = ($d -replace '\s+', ' ').Trim()
    if (-not $d) { $d = $Fallback.Trim() }
    if ($d.Length -gt 200) { $d = $d.Substring(0, 200).Trim() }
    $d = $d.Substring(0, 1).ToUpperInvariant() + $d.Substring(1)
    if ($d -notmatch '[.!?]$') { $d += '.' }
    $d
}

function Get-TidyNotesNoteDescription {
    <#
    Writes the one-line description of a NEW note. It is a separate request that sees only the new note's
    name and first entry. When the description came from the filing request, which lists every existing
    note, small models borrowed from that list (a taskbar tip was described as part of the WSL note).
    If this fails, the entry's heading is used, so creating a note never depends on it.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Fragment
    )

    $system = 'You write a one-sentence description of what a personal note covers. Use only the information given: add no other tools, products or topics. At most 20 words. Answer with the sentence only, no preamble.'
    $body   = if ($Fragment.Body.Length -gt 1500) { $Fragment.Body.Substring(0, 1500) } else { $Fragment.Body }

    $answer = ''
    try {
        $answer = Invoke-TidyNotesLlm -Stage Tidy -System $system `
            -Prompt "Note name: $Name`n`nFirst entry:`n$($Fragment.Heading)`n$body"
    }
    catch { Write-Verbose "No description from the model, using the heading: $($_.Exception.Message)" }

    Format-TidyNotesDescription -Text $answer -Fallback $Fragment.Heading
}

function Test-TidyNotesNoteMentioned {
    <#
    Deterministic evidence that a snippet belongs to a note: a word of the note's name, or one of its
    tags, actually appears in the snippet. Small models rate "fit" inconsistently, so this backs up
    their choice without replacing it.
    #>
    param(
        [Parameter(Mandatory)]$Note,
        [Parameter(Mandatory)][string]$Text
    )

    $words = ' ' + (($Text.ToLowerInvariant() -replace '[^a-z0-9]+', ' ').Trim()) + ' '
    foreach ($phrase in @($Note.Name) + @($Note.Tags)) {
        $p = (([string]$phrase).ToLowerInvariant() -replace '[^a-z0-9]+', ' ').Trim()
        if ($p.Length -ge 2 -and $words.Contains(" $p ")) { return $true }
    }
    $false
}

function Test-TidyNotesNoteVocabularyOverlap {
    <#
    Weaker evidence: the snippet shares at least one meaningful word with the note's description.
    Used to back up a "clearly fits" rating from a small model, which is sometimes wrong.
    #>
    param(
        [Parameter(Mandatory)]$Note,
        [Parameter(Mandatory)][string]$Text
    )

    $filler = @('about', 'also', 'and', 'are', 'for', 'from', 'have', 'how', 'into', 'note', 'notes',
        'that', 'the', 'their', 'this', 'with', 'your', 'using', 'used', 'use', 'when', 'what', 'which', 'will')

    $words = @{}
    foreach ($m in [regex]::Matches($Text.ToLowerInvariant(), '[a-z0-9]+')) { $words[$m.Value] = $true }

    foreach ($m in [regex]::Matches(([string]$Note.Description).ToLowerInvariant(), '[a-z0-9]{4,}')) {
        if ($m.Value -notin $filler -and $words[$m.Value]) { return $true }
    }
    $false
}

function Find-TidyNotesNoteNamedIn {
    <#
    Returns the existing note whose name appears, as whole words, inside Text (the longest name wins),
    or $null. "PowerShell execution policy" -> the PowerShell note; "Windows Taskbar" -> nothing.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
        [AllowEmptyString()][AllowNull()][string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $words = ' ' + (($Text.ToLowerInvariant() -replace '[^a-z0-9]+', ' ').Trim()) + ' '

    $hits = foreach ($note in $Index) {
        $name = ($note.Name.ToLowerInvariant() -replace '[^a-z0-9]+', ' ').Trim()
        if ($name.Length -ge 2 -and $words.Contains(" $name ")) { [pscustomobject]@{ Note = $note; Length = $name.Length } }
    }
    ($hits | Sort-Object Length -Descending | Select-Object -First 1).Note
}

function Get-TidyNotesTopicDecision {
    # The user named the topic: that note, created if it does not exist. Returns $null for an unusable name.
    param(
        [Parameter(Mandatory)][string]$Topic,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
        [Parameter(Mandatory)][string]$NotesDir
    )
    $name = ConvertTo-TidyNotesSafeName $Topic
    if (-not $name) { return $null }
    $note = $Index | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if ($note) {
        return [pscustomobject]@{ Name = $note.Name; Path = $note.Path; IsNew = $false; Description = $note.Description; Tags = @() }
    }
    [pscustomobject]@{
        Name = $name; Path = [System.IO.Path]::Combine($NotesDir, "$name.md"); IsNew = $true
        Description = ''; Tags = @(ConvertTo-TidyNotesTagList @($name))
    }
}

function Test-TidyNotesSubjectElsewhere {
    <#
    True when the name the model suggested is plainly what the text is about (it appears three times or
    more) while the note the model picked is never named in it: a long Docker guide "clearly" filed into
    DrawIO while the model itself suggested "Docker".
    #>
    param([Parameter(Mandatory)]$Note, [AllowEmptyString()][AllowNull()][string]$NewName, [Parameter(Mandatory)][string]$Text)

    $name = ConvertTo-TidyNotesSafeName $NewName
    if (-not $name) { return $false }
    $one = [pscustomobject]@{ Name = $name }
    if ((Find-TidyNotesNoteNamedIn -Index @($Note) -Text $name) -or (Find-TidyNotesNoteNamedIn -Index @($one) -Text $Note.Name)) { return $false }
    if (Find-TidyNotesNoteNamedIn -Index @($Note) -Text $Text) { return $false }
    [regex]::Matches($Text, "(?i)(?<![a-z0-9])$([regex]::Escape($name))(?![a-z0-9])").Count -ge 3
}

function Get-TidyNotesFilingDecision {
    <#
    Decides where a fragment goes. Returns Name, Path, IsNew, Description and Tags.
    The model chooses from a shortlist of real notes (a JSON enum), so it cannot invent a name
    that nearly matches an existing note; NEW names are sanitized and matched case-insensitively
    against every existing note before a new file is created.
    #>
    param(
        [Parameter(Mandatory)]$Fragment,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
        [Parameter(Mandatory)][string]$NotesDir,
        # Overrides the configured model for this call (used by the benchmark).
        [string]$Model,
        [ValidateSet('Auto', 'Off')][string]$Thinking
    )

    $modelArgs = @{}
    if ($Model)    { $modelArgs['Model'] = $Model }
    if ($Thinking) { $modelArgs['Thinking'] = $Thinking }

    $snippet    = "$($Fragment.Heading)`n$($Fragment.Body)"
    $candidates = @(Select-TidyNotesCandidates -Index $Index -Text $snippet)
    $vocabulary = @($Index | ForEach-Object { $_.Tags } | Where-Object { $_ } | Select-Object -Unique)

    $schema = @{
        type       = 'object'
        properties = @{
            # fit comes first on purpose: the model must judge the match before it picks a target.
            fit         = @{ type = 'string'; enum = @('clearly', 'partly', 'no') }
            target      = @{ type = 'string'; enum = @(@($candidates | ForEach-Object { $_.Name }) + 'NEW') }
            newName     = @{ type = 'string' }
            description = @{ type = 'string' }
            tags        = @{ type = 'array'; items = @{ type = 'string' }; maxItems = 3 }
        }
        required   = @('fit', 'target', 'newName', 'description', 'tags')
    }

    # Keep the prompt small for small models: the start of a long snippet is enough to classify it.
    $bodyForModel = if ($Fragment.Body.Length -gt 3000) { $Fragment.Body.Substring(0, 3000) } else { $Fragment.Body }

    $answer = Invoke-TidyNotesLlm -Stage Tidy -Schema $schema @modelArgs `
        -System (Get-TidyNotesFilingPrompt -Candidates $candidates -Vocabulary $vocabulary) `
        -Prompt "Snippet to file:`n`nHeading: $($Fragment.Heading)`n`n$bodyForModel"

    Write-Verbose ("Filing decision: fit={0} target={1} newName='{2}' tags=[{3}] (candidates: {4})" -f
        $answer['fit'], $answer['target'], $answer['newName'], ($answer['tags'] -join ', '), ($candidates.Name -join ', '))

    $tags = ConvertTo-TidyNotesTagList $answer['tags']

    # An existing note chosen from the list (case-insensitive, trimmed). The model proposes and plain
    # evidence confirms, because small models rate "fit" unreliably. Accepted when:
    #   - the note is actually mentioned in the snippet (its name or a tag), whatever the rating, or
    #   - the model says "clearly" AND the snippet shares vocabulary with the note's description, or
    #   - no rating was given (older answers).
    # Anything else becomes a new note instead of polluting an existing one.
    $target = ([string]$answer['target']).Trim()
    $fit    = ([string]$answer['fit']).Trim()
    $match  = $null
    # Long text shares some ordinary word with almost any description, so there that is no evidence at all.
    $long      = $snippet.Length -gt 600
    $elsewhere = $false
    $rejected  = $null
    if ($target -and $target -ne 'NEW') {
        $chosen = $Index | Where-Object { $_.Name -eq $target } | Select-Object -First 1
        if ($chosen) {
            $elsewhere = Test-TidyNotesSubjectElsewhere -Note $chosen -NewName $answer['newName'] -Text $snippet
            if (-not $elsewhere -and (
                    -not $fit -or
                    (Test-TidyNotesNoteMentioned -Note $chosen -Text $snippet) -or
                    (-not $long -and $fit -eq 'clearly' -and (Test-TidyNotesNoteVocabularyOverlap -Note $chosen -Text $snippet)))) {
                $match = $chosen
            }
            elseif ($long) { $rejected = $chosen.Name }
        }
    }

    # Otherwise a new name: model suggestion, else the heading, else a catch-all.
    if (-not $match) {
        $name = ConvertTo-TidyNotesSafeName $answer['newName']
        if ($name -and $name -eq $rejected) { $name = $null }     # not back in through the side door
        if (-not $name) { $name = ConvertTo-TidyNotesSafeName $Fragment.Heading }
        if (-not $name) { $name = 'Unsorted' }
        $match = $Index | Where-Object { $_.Name -eq $name } | Select-Object -First 1   # already exists?

        # The model often names the note it means without choosing it: "PowerShell execution policy",
        # tags such as [ollama, vram]. If that name or one of those tags contains an existing note's
        # name as a whole word, file it there instead of creating a near-duplicate note. A snippet
        # filed into the wrong note by the model's "clearly" has no such hint (it was named "Windows
        # Taskbar" when it chose Git), so it still becomes a new note.
        if (-not $match) {
            $match = Find-TidyNotesNoteNamedIn -Index $Index -Text $name
            if ($match) { Write-Verbose "Filed into '$($match.Name)' because the suggested name '$name' contains it." }
        }
        # Tags are looser labels than a name (a small model once tagged a registry tip "powershell"), so
        # a tag only counts when the snippet also shares vocabulary with that note.
        if (-not $match -and -not $elsewhere -and -not $long) {
            foreach ($tag in @($answer['tags'])) {
                $candidate = Find-TidyNotesNoteNamedIn -Index $Index -Text ([string]$tag)
                if ($candidate -and ((Test-TidyNotesNoteMentioned -Note $candidate -Text $snippet) -or
                                     (Test-TidyNotesNoteVocabularyOverlap -Note $candidate -Text $snippet))) {
                    $match = $candidate
                    Write-Verbose "Filed into '$($match.Name)' because the model tagged it '$tag' and the snippet fits its description."
                    break
                }
            }
        }
        if (-not $match) {
            return [pscustomobject]@{
                Name        = $name
                Path        = [System.IO.Path]::Combine($NotesDir, "$name.md")
                IsNew       = $true
                Description = [string]$answer['description']
                Tags        = $tags
            }
        }
    }

    # Tags do not spread onto existing notes unless they are already in use somewhere,
    # so a misjudged snippet cannot slowly pollute a note with new tags.
    [pscustomobject]@{
        Name        = $match.Name
        Path        = $match.Path
        IsNew       = $false
        Description = $match.Description
        Tags        = @($tags | Where-Object { $_ -in $vocabulary })
    }
}
