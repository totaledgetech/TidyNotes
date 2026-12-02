# Internal: embeddings, the on-disk vector store, and chunking notes into searchable sections.

function Initialize-TidyNotesVectorMath {
    # A tiny compiled helper: a dot product over hundreds of thousands of numbers is far too slow as a PowerShell loop.
    if (-not ('TidyNotes.VectorMath' -as [type])) {
        Add-Type -TypeDefinition @'
namespace TidyNotes
{
    public static class VectorMath
    {
        public static float Dot(float[] a, float[] b)
        {
            int n = a.Length < b.Length ? a.Length : b.Length;
            float sum = 0f;
            for (int i = 0; i < n; i++) { sum += a[i] * b[i]; }
            return sum;
        }
    }
}
'@
    }
}

function Get-TidyNotesEmbeddingPrefix {
    <#
    Some embedding models are trained to expect a short prefix that says whether the text is a question
    or a document. These come from the models' own cards (the Ollama pages do not list them), so the
    effect is measured in the tests with a real model rather than assumed.
    #>
    param([string]$Model)

    $name = ([string]$Model -split ':')[0].ToLowerInvariant()
    switch ($name) {
        'nomic-embed-text'  { @{ Query = 'search_query: '; Document = 'search_document: ' } }
        'embeddinggemma'    { @{ Query = 'task: search result | query: '; Document = 'title: none | text: ' } }
        'mxbai-embed-large' { @{ Query = 'Represent this sentence for searching relevant passages: '; Document = '' } }
        default             { @{ Query = ''; Document = '' } }
    }
}

function ConvertTo-TidyNotesUnitVector {
    # Length 1, so that a plain dot product equals the cosine similarity.
    param([Parameter(Mandatory)][double[]]$Vector)

    $sum = 0.0
    foreach ($x in $Vector) { $sum += $x * $x }
    $length = [math]::Sqrt($sum)
    $result = [single[]]::new($Vector.Length)
    if ($length -gt 0) { for ($i = 0; $i -lt $Vector.Length; $i++) { $result[$i] = [single]($Vector[$i] / $length) } }
    , $result
}

function ConvertTo-TidyNotesVectorString {
    param([Parameter(Mandatory)][single[]]$Vector)
    $bytes = [byte[]]::new($Vector.Length * 4)
    [System.Buffer]::BlockCopy($Vector, 0, $bytes, 0, $bytes.Length)
    [Convert]::ToBase64String($bytes)
}

function ConvertFrom-TidyNotesVectorString {
    param([Parameter(Mandatory)][string]$Text)
    $bytes  = [Convert]::FromBase64String($Text)
    $vector = [single[]]::new($bytes.Length / 4)
    [System.Buffer]::BlockCopy($bytes, 0, $vector, 0, $bytes.Length)
    , $vector
}

function Invoke-TidyNotesEmbed {
    <#
    Turns texts into unit vectors with the embedding model. Kind says whether they are Documents (note
    sections) or Queries (what the user typed), because some models treat them differently.
    Returns one object per text, in order, each with a Vector property.
    #>
    param(
        [Parameter(Mandatory)][string[]]$Text,
        [Parameter(Mandatory)][ValidateSet('Query', 'Document')][string]$Kind,
        [string]$Model
    )

    if (-not $Model) { $Model = (Get-TidyNotesConfig).EmbeddingModel }
    $prefix = (Get-TidyNotesEmbeddingPrefix -Model $Model)[$Kind]

    $results = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $Text.Count; $i += 16) {
        $last  = [Math]::Min($i + 15, $Text.Count - 1)
        $batch = @($Text[$i..$last] | ForEach-Object { $prefix + $_ })

        $response = Invoke-OllamaRequest -Path '/api/embed' -Method Post -Body @{ model = $Model; input = $batch } -TimeoutSec 120
        $vectors  = @($response.embeddings)
        if ($vectors.Count -ne $batch.Count) {
            throw "The embedding model '$Model' returned $($vectors.Count) vectors for $($batch.Count) texts."
        }
        foreach ($v in $vectors) {
            $results.Add([pscustomobject]@{ Vector = (ConvertTo-TidyNotesUnitVector -Vector ([double[]]$v)) })
        }
    }
    $results.ToArray()
}

function Get-TidyNotesEmbeddingStorePath {
    # Next to config.json: machine-local, never inside the notes folder (so never committed).
    $folder = Split-Path (Get-TidyNotesConfigPath) -Parent
    $notes  = (Get-TidyNotesConfig).NotesDir.ToLowerInvariant()
    $hash   = [BitConverter]::ToString([System.Security.Cryptography.SHA1]::HashData([Text.Encoding]::UTF8.GetBytes($notes))).Replace('-', '').Substring(0, 8)
    Join-Path $folder "embeddings-$hash.json"
}

function Read-TidyNotesEmbeddingStore {
    # { model; files = { <note name> = { hash; chunks = [ { heading; line; snippet; vector } ] } } }
    param([Parameter(Mandatory)][string]$Model)

    $path = Get-TidyNotesEmbeddingStorePath
    if (Test-Path -LiteralPath $path) {
        try {
            $store = [System.IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable
            if ($store.model -eq $Model -and $store.version -eq 1) { return $store }
        }
        catch { }   # unreadable or from another version: start fresh
    }
    @{ version = 1; model = $Model; files = @{} }
}

function Write-TidyNotesEmbeddingStore {
    param([Parameter(Mandatory)]$Store)

    $path = Get-TidyNotesEmbeddingStorePath
    $dir  = Split-Path $path -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    Write-TidyNotesFileAtomic -Path $path -Text ($Store | ConvertTo-Json -Depth 8 -Compress)
}

function Get-TidyNotesNoteChunk {
    <#
    Splits a note into sections for embedding: one chunk per heading, with the text under it. The first
    chunk also carries the note's tags. Long sections are cut into pieces of about 1500 characters,
    because embedding models have a limited context. Headings inside code fences are not headings.
    #>
    param([Parameter(Mandatory)][string]$Path)

    $lines = [System.IO.File]::ReadAllLines($Path)
    $start = 0
    $tags  = ''
    if ($lines.Count -gt 0 -and $lines[0].Trim() -eq '---') {
        for ($i = 1; $i -lt $lines.Count; $i++) {
            if ($lines[$i].Trim() -eq '---') { $start = $i + 1; break }
            if ($lines[$i] -match '^tags:\s*\[(.*)\]\s*$') { $tags = $Matches[1].Trim() }
        }
    }

    $make = {
        param($Heading, $Line, [string[]]$Body)
        $text = (($Body | Where-Object { $_.Trim() -ne '---' -and $_ -notmatch '^\s*```' }) -join "`n").Trim()
        if (-not $text -and $Heading -eq '(top)') { return }
        if ($text.Length -le 1500) { [pscustomobject]@{ Heading = $Heading; Line = $Line; Text = $text }; return }
        for ($pos = 0; $pos -lt $text.Length; $pos += 1500) {
            [pscustomobject]@{ Heading = $Heading; Line = $Line; Text = $text.Substring($pos, [Math]::Min(1500, $text.Length - $pos)) }
        }
    }

    $chunks  = [System.Collections.Generic.List[object]]::new()
    $heading = '(top)'; $headingLine = $start + 1
    $body    = [System.Collections.Generic.List[string]]::new()
    $inFence = $false

    for ($i = $start; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*```') { $inFence = -not $inFence }
        if (-not $inFence -and $line -match '^#{1,6}\s+(.+?)\s*#*\s*$') {
            foreach ($c in (& $make $heading $headingLine $body.ToArray())) { $chunks.Add($c) }
            $heading = $Matches[1]; $headingLine = $i + 1; $body.Clear()
        }
        else { $body.Add($line) }
    }
    foreach ($c in (& $make $heading $headingLine $body.ToArray())) { $chunks.Add($c) }

    if ($tags -and $chunks.Count -gt 0) { $chunks[0].Text = "Tags: $tags`n$($chunks[0].Text)".Trim() }
    $chunks.ToArray()
}
