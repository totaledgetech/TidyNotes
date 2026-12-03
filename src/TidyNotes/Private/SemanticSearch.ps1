# Internal: search by meaning over the embedding index, and how its results are shown.

function Search-TidyNotesSemantic {
    <#
    Embeds the question, compares it with every stored section and returns the best section of each
    note, best first. Scores are cosine similarities: higher is closer in meaning. Their scale depends
    on the model, so compare scores within one search rather than against a fixed number.
    #>
    param(
        [Parameter(Mandatory)][string]$Query,
        [int]$Top = 6
    )

    $config = Get-TidyNotesConfig
    $null   = Update-TidyNotesIndex -Quiet
    $store  = Read-TidyNotesEmbeddingStore -Model $config.EmbeddingModel
    $script:LastSemanticResults = @()
    if ($store.files.Count -eq 0) { return }

    Initialize-TidyNotesVectorMath
    $question = (Invoke-TidyNotesEmbed -Text @($Query) -Kind Query -Model $config.EmbeddingModel)[0].Vector

    $results = foreach ($name in $store.files.Keys) {
        $best = $null; $bestScore = [single]::MinValue
        foreach ($chunk in $store.files[$name].chunks) {
            $score = [TidyNotes.VectorMath]::Dot($question, (ConvertFrom-TidyNotesVectorString -Text $chunk.vector))
            if ($score -gt $bestScore) { $bestScore = $score; $best = $chunk }
        }
        if ($best) {
            [pscustomobject]@{
                Kind       = 'Semantic'
                Note       = $name
                Path       = [System.IO.Path]::Combine($config.NotesDir, "$name.md")
                LineNumber = [int]$best.line
                Heading    = [string]$best.heading
                Score      = [math]::Round([double]$bestScore, 3)
                Text       = [string]$best.snippet
            }
        }
    }

    $script:LastSemanticResults = @($results | Sort-Object Score -Descending | Select-Object -First $Top)
    $script:LastSemanticResults
}

function Format-TidyNotesSemanticResult {
    # Colored lines for the terminal: the score, the note and section, and the start of the section's text.
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results)

    $green = $PSStyle.Foreground.Green
    $cyan  = $PSStyle.Foreground.Cyan
    $dim   = $PSStyle.Foreground.BrightBlack
    $reset = $PSStyle.Reset

    $first = $true
    $number = 0
    foreach ($r in $Results) {
        $number++
        $scoreColor = if ($first) { $green } else { $dim }
        $where = if ($r.Heading -and $r.Heading -ne '(top)') { "$($r.Note) $dim›$reset $($r.Heading)" } else { $r.Note }
        ''
        "[$number]  $scoreColor{0:N2}$reset  $cyan$where$reset  $dim(line $($r.LineNumber))$reset" -f $r.Score
        if ($r.Text) { "      $dim$($r.Text)$reset" }
        $first = $false
    }
    if ($number -gt 0) { ''; "${dim}Read a section: notes -r 1    Open it in your editor: notes -e 1$reset" }
}
