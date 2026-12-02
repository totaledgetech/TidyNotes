function Update-TidyNotesIndex {
    <#
    .SYNOPSIS
        Brings the search-by-meaning index up to date: embeds new and changed notes, forgets deleted ones.
    .DESCRIPTION
        Each note is split into sections and every section is turned into a vector by the embedding model
        (the EmbeddingModel setting, default nomic-embed-text). Only notes whose content changed since the
        last run are embedded again, so this is quick once the first build is done. The index is stored
        next to your settings file, never in your notes folder. Searching with -Semantic calls this first,
        so you rarely need to run it yourself.
    .PARAMETER Force
        Rebuild everything from scratch.
    .PARAMETER Quiet
        Do not print progress.
    .PARAMETER PassThru
        Return a summary object (notes, embedded, unchanged, removed, sections).
    .EXAMPLE
        Update-TidyNotesIndex -Force
    #>
    [CmdletBinding()]
    param(
        [switch]$Force,
        [switch]$Quiet,
        [switch]$PassThru
    )

    $config = Get-TidyNotesConfig
    $model  = $config.EmbeddingModel
    $notes  = @(Get-TidyNotesIndex -NotesDir $config.NotesDir)

    $store = if ($Force) { @{ version = 1; model = $model; files = @{} } } else { Read-TidyNotesEmbeddingStore -Model $model }

    $summary = [ordered]@{ Model = $model; Notes = $notes.Count; Embedded = 0; Unchanged = 0; Removed = 0; Sections = 0 }
    $changed = $false

    foreach ($gone in @($store.files.Keys | Where-Object { $_ -notin $notes.Name })) {
        $store.files.Remove($gone)
        $summary.Removed++
        $changed = $true
    }

    foreach ($note in $notes) {
        $hash = (Get-FileHash -LiteralPath $note.Path -Algorithm SHA1).Hash
        if ($store.files.ContainsKey($note.Name) -and $store.files[$note.Name].hash -eq $hash) { $summary.Unchanged++; continue }

        $chunks = @(Get-TidyNotesNoteChunk -Path $note.Path)
        if ($chunks.Count -eq 0) { $store.files[$note.Name] = @{ hash = $hash; chunks = @() }; $changed = $true; continue }

        if (-not $Quiet) { Write-Host "  embedding $($note.Name) ($($chunks.Count) sections)" -ForegroundColor DarkGray }
        $texts   = @($chunks | ForEach-Object { "$($note.Name)`n$($_.Heading)`n$($_.Text)" })
        $vectors = @(Invoke-TidyNotesEmbed -Text $texts -Kind Document -Model $model)

        $store.files[$note.Name] = @{
            hash   = $hash
            chunks = @(for ($i = 0; $i -lt $chunks.Count; $i++) {
                    @{
                        heading = $chunks[$i].Heading
                        line    = $chunks[$i].Line
                        snippet = ((($chunks[$i].Text -replace '\s+', ' ').Trim()) -replace '^(.{0,170}).*$', '$1')
                        vector  = (ConvertTo-TidyNotesVectorString -Vector $vectors[$i].Vector)
                    }
                })
        }
        $summary.Embedded++
        $changed = $true
    }

    if ($changed -or -not (Test-Path -LiteralPath (Get-TidyNotesEmbeddingStorePath))) { Write-TidyNotesEmbeddingStore -Store $store }

    $summary.Sections = @($store.files.Values | ForEach-Object { $_.chunks.Count } | Measure-Object -Sum).Sum
    if (-not $Quiet) {
        Write-Host ("Index: {0} notes ({1} embedded now, {2} unchanged, {3} removed), {4} sections, model {5}" -f
            $summary.Notes, $summary.Embedded, $summary.Unchanged, $summary.Removed, $summary.Sections, $model) -ForegroundColor DarkGray
    }
    if ($PassThru) { [pscustomobject]$summary }
}
