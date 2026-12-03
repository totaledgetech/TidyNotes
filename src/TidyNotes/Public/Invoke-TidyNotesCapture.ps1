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
        [switch]$NoDistill,
        # What the text is about. Tidy files the entry into the note of this name, without asking the model.
        [string]$Topic
    )

    $config = Initialize-TidyNotes

    if (-not $PSBoundParameters.ContainsKey('Text')) { $Text = Get-Clipboard -Raw }

    $text = ([string]$Text -replace '\r\n?', "`n").Trim()

    $result = [ordered]@{
        Status    = 'Empty'
        Heading   = $null
        Reason    = $null
        ErrorId   = $null     # for example OllamaUnreachable, when the cause was a typed Ollama error
        Chunks    = 0
        Length    = $text.Length
        InboxPath = $config.InboxPath
        Entry     = $null     # the exact text added to the inbox
    }

    if (-not $text) {
        $result.Reason = 'There was no text to capture.'
        return [pscustomobject]$result
    }

    $saveRaw = {
        param($reason, $errorId)
        $result.Entry   = Add-TidyNotesInboxEntry -Path $config.InboxPath -Status raw -Content $text -Topic $Topic
        $result.Status  = 'Raw'
        $result.Reason  = $reason
        $result.ErrorId = $errorId
        [pscustomobject]$result
    }

    if ($NoDistill) { return & $saveRaw 'Distilling was skipped (NoDistill).' }

    try {
        $fragment = Get-TidyNotesFragment -Text $text -Stage Capture
    }
    catch {
        return & $saveRaw $_.Exception.Message $_.FullyQualifiedErrorId
    }

    $result.Entry = Add-TidyNotesInboxEntry -Path $config.InboxPath -Status distilled -Topic $Topic `
        -Content "## $($fragment.Heading)`n`n$($fragment.Body)"
    $result.Status  = 'Distilled'
    $result.Heading = $fragment.Heading
    $result.Chunks  = $fragment.Chunks
    [pscustomobject]$result
}
