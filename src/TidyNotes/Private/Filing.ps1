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

    $words = @{}
    foreach ($m in [regex]::Matches($Text.ToLowerInvariant(), '[a-z0-9]+')) { $words[$m.Value] = $true }

    foreach ($m in [regex]::Matches($Note.Name.ToLowerInvariant(), '[a-z0-9]{3,}')) { if ($words[$m.Value]) { return $true } }
    foreach ($t in $Note.Tags) {
        $tag = ([string]$t).ToLowerInvariant()
        if ($tag.Length -ge 2 -and $words[$tag]) { return $true }
    }
    $false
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
        [Parameter(Mandatory)][string]$NotesDir
    )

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

    $answer = Invoke-TidyNotesLlm -Stage Tidy -Schema $schema `
        -System (Get-TidyNotesFilingPrompt -Candidates $candidates -Vocabulary $vocabulary) `
        -Prompt "Snippet to file:`n`nHeading: $($Fragment.Heading)`n`n$bodyForModel"

    Write-Verbose ("Filing decision: fit={0} target={1} newName='{2}' tags=[{3}] (candidates: {4})" -f
        $answer['fit'], $answer['target'], $answer['newName'], ($answer['tags'] -join ', '), ($candidates.Name -join ', '))

    $tags = ConvertTo-TidyNotesTagList $answer['tags']

    # An existing note chosen from the list (case-insensitive, trimmed). It is accepted when the model
    # judged the fit clear (a missing fit is accepted too), or when the note is actually mentioned in
    # the snippet. A weak pick with no such evidence becomes a new note instead of polluting one.
    $target = ([string]$answer['target']).Trim()
    $fit    = ([string]$answer['fit']).Trim()
    $match  = $null
    if ($target -and $target -ne 'NEW') {
        $chosen = $Index | Where-Object { $_.Name -eq $target } | Select-Object -First 1
        if ($chosen -and (-not $fit -or $fit -eq 'clearly' -or (Test-TidyNotesNoteMentioned -Note $chosen -Text $snippet))) {
            $match = $chosen
        }
    }

    # Otherwise a new name: model suggestion, else the heading, else a catch-all.
    if (-not $match) {
        $name = ConvertTo-TidyNotesSafeName $answer['newName']
        if (-not $name) { $name = ConvertTo-TidyNotesSafeName $Fragment.Heading }
        if (-not $name) { $name = 'Unsorted' }
        $match = $Index | Where-Object { $_.Name -eq $name } | Select-Object -First 1   # already exists?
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
