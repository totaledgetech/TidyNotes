function Invoke-TidyNotesCapture {
    <#
    .SYNOPSIS
        Distills text (the clipboard by default) into a markdown fragment and adds it to the inbox.
    .DESCRIPTION
        The local model turns the text into a "## Heading" plus a concise, formatted body.
        Nothing is ever lost: if Ollama is down, the model fails, a code block would be altered, or
        the result looks empty, the original text is stored in the inbox as a 'raw' entry instead,
        and tidy will distill it later.
        Returns an object describing what happened (Status: Distilled, Raw or Empty).
    .PARAMETER Text
        The text to capture. When omitted, the clipboard is used.
    .PARAMETER NoDistill
        Store the text as a raw entry without calling the model.
    .EXAMPLE
        Invoke-TidyNotesCapture
    #>
    [CmdletBinding()]
    param(
        [string]$Text,
        [switch]$NoDistill
    )

    $config = Initialize-TidyNotes

    if (-not $PSBoundParameters.ContainsKey('Text')) { $Text = Get-Clipboard -Raw }

    $text = ([string]$Text -replace '\r\n?', "`n").Trim()

    $result = [ordered]@{
        Status    = 'Empty'
        Heading   = $null
        Reason    = $null
        Chunks    = 0
        Length    = $text.Length
        InboxPath = $config.InboxPath
    }

    if (-not $text) {
        $result.Reason = 'There was no text to capture.'
        return [pscustomobject]$result
    }

    $saveRaw = {
        param($reason)
        Add-TidyNotesInboxEntry -Path $config.InboxPath -Status raw -Content $text
        $result.Status = 'Raw'
        $result.Reason = $reason
        [pscustomobject]$result
    }

    if ($NoDistill) { return & $saveRaw 'Distilling was skipped (NoDistill).' }

    try {
        # Leave room in the context window for the instructions and the answer (about 3 chars/token).
        $maxChars = [Math]::Max(2000, ([int]$config.NumCtx - 1500) * 3)
        $chunks   = @(Split-TidyNotesText -Text $text -MaxChars $maxChars)
        $result.Chunks = $chunks.Count

        $system  = Get-TidyNotesCapturePrompt
        $heading = $null
        $bodies  = [System.Collections.Generic.List[string]]::new()

        foreach ($chunk in $chunks) {
            $answer = Invoke-TidyNotesLlm -Stage Capture -System $system `
                -Prompt "<<<`n$chunk`n>>>" -WarningVariable truncated -WarningAction SilentlyContinue

            if ($truncated) { throw 'The text was too long for the model context window.' }

            $parsed = ConvertFrom-TidyNotesCaptureAnswer -Answer $answer
            if (-not $heading) { $heading = $parsed.Heading }
            if ($parsed.Body) { $bodies.Add($parsed.Body) }
        }

        $body = ($bodies -join "`n`n").Trim()

        if ($body.Length -lt 10) { throw 'The model returned an empty result.' }
        if (-not (Test-TidyNotesCodeBlocksPreserved -Original $text -Result $body)) {
            throw 'The model altered a code block, so the original text was kept.'
        }
    }
    catch {
        return & $saveRaw $_.Exception.Message
    }

    Add-TidyNotesInboxEntry -Path $config.InboxPath -Status distilled -Content "## $heading`n`n$body"
    $result.Status  = 'Distilled'
    $result.Heading = $heading
    [pscustomobject]$result
}
