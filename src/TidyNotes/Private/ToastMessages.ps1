# Internal: turns capture and tidy results into short toast messages.
# A toast has room for a title line and about two short lines of text.

function Limit-TidyNotesToastText {
    param([AllowNull()][string]$Text, [int]$Max = 110)
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t.Length -le $Max) { return $t }
    $t.Substring(0, $Max - 1).TrimEnd() + '…'
}

function Join-TidyNotesToastNames {
    # "A, B, C" that never gets longer than Max characters (adds "+N more" instead).
    param([string[]]$Names, [int]$Max = 70)

    $Names = @($Names)
    $shown = [System.Collections.Generic.List[string]]::new()
    $length = 0
    foreach ($name in $Names) {
        $add = $name.Length + 2
        if ($shown.Count -gt 0 -and ($length + $add) -gt $Max) { break }
        $shown.Add($name)
        $length += $add
    }
    $text = $shown -join ', '
    if ($shown.Count -lt $Names.Count) { $text += " +$($Names.Count - $shown.Count) more" }
    $text
}

function ConvertTo-TidyNotesToastMessage {
    <#
    Returns @{ Lines = two short strings; Level = Info | Warning | Error } for the result of
    Invoke-TidyNotesCapture (-Kind Capture) or Invoke-TidyNotesTidy (-Kind Tidy).
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('Capture', 'Tidy')][string]$Kind,
        [Parameter(Mandatory)]$Result
    )

    if ($Kind -eq 'Capture') {
        switch ($Result.Status) {
            'Distilled' {
                return [pscustomobject]@{ Level = 'Info'; Lines = @('Captured', (Limit-TidyNotesToastText $Result.Heading)) }
            }
            'Empty' {
                return [pscustomobject]@{ Level = 'Warning'; Lines = @('Nothing to capture', 'The clipboard is empty.') }
            }
            default {   # Raw
                $why = switch -Regex ([string]$Result.ErrorId) {
                    'OllamaUnreachable'   { "Ollama isn't running. It will be distilled at tidy." }
                    'OllamaTimeout'       { 'Ollama timed out. It will be distilled at tidy.' }
                    'OllamaBadOutput'     { 'The model gave no usable answer. It will be retried at tidy.' }
                    'OllamaModelNotFound' {
                        $pull = [regex]::Match([string]$Result.Reason, 'ollama pull \S+').Value
                        if ($pull) { "Model not installed. Run: $pull" } else { 'Model not installed.' }
                    }
                    default { Limit-TidyNotesToastText "$($Result.Reason) It will be retried at tidy." }
                }
                return [pscustomobject]@{ Level = 'Warning'; Lines = @('Saved as raw text', $why) }
            }
        }
    }

    # Tidy
    switch ($Result.Status) {
        'Empty' {
            return [pscustomobject]@{ Level = 'Info'; Lines = @('Inbox is empty', 'Nothing to tidy.') }
        }
        'Aborted' {
            $first = ([string]$Result.Message -split '(?<=\.)\s')[0]
            return [pscustomobject]@{ Level = 'Error'; Lines = @('Tidy could not run', (Limit-TidyNotesToastText $first)) }
        }
    }

    $created = @($Result.Created)
    $updated = @($Result.Updated)
    $failed  = @($Result.Failed)

    $counts = "$($Result.Processed) processed"
    if ($created.Count -gt 0) { $counts += ", $($created.Count) new" }
    if ($updated.Count -gt 0) { $counts += ", $($updated.Count) updated" }
    if ($Result.Duplicates -gt 0) { $counts += ", $($Result.Duplicates) already filed" }

    if ($failed.Count -gt 0) {
        $noun   = if ($failed.Count -eq 1) { 'entry' } else { 'entries' }
        $reason = Limit-TidyNotesToastText $failed[0].Reason 70
        return [pscustomobject]@{
            Level = 'Warning'
            Lines = @("$counts, $($failed.Count) failed", "$($failed.Count) $noun stayed in the inbox: $reason")
        }
    }

    $names = @()
    if ($created.Count -gt 0) { $names += "New: $(Join-TidyNotesToastNames $created 45)" }
    if ($updated.Count -gt 0) { $names += "Updated: $(Join-TidyNotesToastNames $updated 45)" }

    [pscustomobject]@{
        Level = 'Info'
        Lines = @($counts, $(if ($names.Count -gt 0) { $names -join '  |  ' } else { 'Everything was already filed.' }))
    }
}
