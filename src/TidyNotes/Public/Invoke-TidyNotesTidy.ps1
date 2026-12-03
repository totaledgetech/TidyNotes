function Invoke-TidyNotesTidy {
    <#
    .SYNOPSIS
        Files every inbox entry into the right note, then removes it from the inbox.
    .DESCRIPTION
        For each entry, the model picks an existing note (or proposes a new one). The section is
        appended to that note, or a new note is created with tags, a title and a description.
        Entries that capture had to store raw are distilled first.

        Safe by design:
          * The note is written BEFORE the entry leaves the inbox, so a failure never loses text.
          * Entries that fail stay in the inbox and are reported.
          * The inbox is backed up first, and a lock protects entries captured while tidy runs.
          * Filing the same content twice is detected and skipped.
          * If you already use search by meaning, its index is brought up to date at the end, so the next
            search has nothing to wait for. A problem there never makes tidy fail.
        Use -WhatIf to see what would happen without changing anything.
    .EXAMPLE
        Invoke-TidyNotesTidy -WhatIf
    .EXAMPLE
        Invoke-TidyNotesTidy
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()

    $config = Initialize-TidyNotes

    $summary = [ordered]@{
        Status     = 'Done'
        Message    = ''
        Processed  = 0
        Created    = [System.Collections.Generic.List[string]]::new()
        Updated    = [System.Collections.Generic.List[string]]::new()
        Duplicates = 0
        Failed     = [System.Collections.Generic.List[object]]::new()
        IndexUpdated = $null      # $true / $false when the search index was refreshed, $null when it was not needed
    }

    $entries = @(Read-TidyNotesInbox -Path $config.InboxPath)
    if ($entries.Count -eq 0) {
        $summary.Status  = 'Empty'
        $summary.Message = 'The inbox is empty.'
        return [pscustomobject]$summary
    }

    $health = Test-TidyNotesOllama -Stage Tidy
    if (-not $health.Ready) {
        $summary.Status  = 'Aborted'
        $summary.Message = $health.Message
        return [pscustomobject]$summary
    }

    if (-not $WhatIfPreference) { $null = Backup-TidyNotesInbox -NotesDir $config.NotesDir -InboxPath $config.InboxPath }

    $index = @(Get-TidyNotesIndex -NotesDir $config.NotesDir)

    foreach ($entry in $entries) {
        try {
            $decision = $null
            # 1. Get a heading and a body. Distilled entries already have them; raw ones need distilling.
            if ($entry.Status -eq 'distilled' -and $entry.Content -match '(?s)\A##[ \t]+([^\r\n]+)\r?\n+(.+)\z') {
                $fragment = [pscustomobject]@{ Heading = $Matches[1].Trim(); Body = $Matches[2].Trim() }
            }
            else {
                $fragment = Get-TidyNotesFragment -Text $entry.Content -Stage Tidy
            }

            # 2. Decide where it goes.
            $decision = if ($entry.Topic) { Get-TidyNotesTopicDecision -Topic $entry.Topic -Index $index -NotesDir $config.NotesDir }
            if (-not $decision) { $decision = Get-TidyNotesFilingDecision -Fragment $fragment -Index $index -NotesDir $config.NotesDir }

            # 3. Write it.
            $outcome = 'Appended'
            if ($decision.IsNew) {
                $action = "Create note '$($decision.Name)' (tags: $($decision.Tags -join ', ')) with section '$($fragment.Heading)'"
                if ($PSCmdlet.ShouldProcess($decision.Path, $action)) {
                    # Written from the new entry alone, so nothing from other notes can leak into it.
                    $decision.Description = Get-TidyNotesNoteDescription -Name $decision.Name -Fragment $fragment
                    $text = New-TidyNotesNoteText -Title $decision.Name -Description $decision.Description `
                        -Tags $decision.Tags -Heading $fragment.Heading -Body $fragment.Body
                    [System.IO.File]::WriteAllText($decision.Path, $text, [System.Text.UTF8Encoding]::new($false))
                }
                else { $outcome = 'Skipped' }

                # Later entries in this run may belong in the note we just created.
                $index += [pscustomobject]@{
                    Name = $decision.Name; Path = $decision.Path; Tags = $decision.Tags; Description = $decision.Description
                }
                if ($outcome -ne 'Skipped') { $outcome = 'Created' }
            }
            else {
                $action = "Append section '$($fragment.Heading)' to note '$($decision.Name)'"
                if ($PSCmdlet.ShouldProcess($decision.Path, $action)) {
                    $outcome = Add-TidyNotesSection -Path $decision.Path -Heading $fragment.Heading `
                        -Body $fragment.Body -Tags $decision.Tags
                }
                else { $outcome = 'Skipped' }
            }

            if ($outcome -eq 'Skipped') { continue }

            # 4. Only now, with the note safely written, remove the entry from the inbox.
            if (-not (Remove-TidyNotesInboxEntry -Path $config.InboxPath -Block $entry.Block)) {
                Write-Warning "The inbox entry from $($entry.Stamp) changed while tidy was running; it was left in place."
            }

            $summary.Processed++
            switch ($outcome) {
                'Created'   { $summary.Created.Add($decision.Name) }
                'Appended'  { if ($decision.Name -notin $summary.Updated) { $summary.Updated.Add($decision.Name) } }
                'Duplicate' { $summary.Duplicates++ }
            }
        }
        catch {
            # Leave the entry in the inbox and carry on with the others.
            $summary.Failed.Add([pscustomobject]@{ Stamp = $entry.Stamp; Reason = $_.Exception.Message })
        }
    }

    # Keep the search-by-meaning index current, so the next `notes -s` has nothing to wait for. Only when an
    # index already exists (someone who never searches by meaning should not need the embedding model), only
    # when notes really changed, and never at the cost of the tidy itself: the notes are already filed.
    if (-not $WhatIfPreference -and ($summary.Created.Count + $summary.Updated.Count) -gt 0 -and
        (Test-Path -LiteralPath (Get-TidyNotesEmbeddingStorePath))) {
        try {
            $null = Update-TidyNotesIndex -Quiet
            $summary.IndexUpdated = $true
        }
        catch {
            $summary.IndexUpdated = $false
            Write-Verbose "The search index was not updated: $($_.Exception.Message)"
        }
    }

    $summary.Message = "$($summary.Processed) processed, $($summary.Created.Count) new, $($summary.Updated.Count) updated, $($summary.Failed.Count) failed."
    [pscustomobject]$summary
}
