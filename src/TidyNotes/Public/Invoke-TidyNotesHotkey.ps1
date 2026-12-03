function Invoke-TidyNotesHotkey {
    <#
    .SYNOPSIS
        What the hotkeys run: do the action, and tell the user what happened with a toast.
    .DESCRIPTION
        Capture: distills the clipboard into the inbox.
        Tidy:    files the inbox into notes. Only one tidy runs at a time.
        A silent progress toast appears right away and is replaced by the result when it is ready.
        Nothing is ever thrown at the caller: unexpected errors become an error toast.
    .EXAMPLE
        Invoke-TidyNotesHotkey -Action Capture
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Capture', 'Tidy')][string]$Action)

    $id    = "TidyNotes-$Action"
    $mutex = $null
    $held  = $false

    try {
        if ($Action -eq 'Tidy') {
            $mutex = [System.Threading.Mutex]::new($false, 'Local\TidyNotesTidyRun')
            try { $held = $mutex.WaitOne(0) }
            catch [System.Threading.AbandonedMutexException] { $held = $true }

            if (-not $held) {
                Send-TidyNotesToast -Text 'Tidy is already running', 'Wait for it to finish.' -Level Warning -Id $id
                return
            }
        }

        $progress = if ($Action -eq 'Capture') { @('Capturing…', 'Distilling the clipboard.') } else { @('Tidying…', 'Filing your inbox.') }
        Send-TidyNotesToast -Text $progress -Id $id -Silent

        $result  = if ($Action -eq 'Capture') { Invoke-TidyNotesCapture } else { Invoke-TidyNotesTidy }
        $topic = ''
        if ($Action -eq 'Capture' -and $result.Entry -and (Get-TidyNotesConfig).AskTopic -eq 'on') {
            # The text is already safe in the inbox; a problem with the window must not look like a failed capture.
            try { $topic = Request-TidyNotesTopic -Capture $result }
            catch {
                Send-TidyNotesToast -Text 'Captured, without a topic', (Limit-TidyNotesToastText $_.Exception.Message) -Level Warning -Id $id
                return
            }
        }

        $message = ConvertTo-TidyNotesToastMessage -Kind $Action -Result $result
        if ($topic) { $message.Lines = @($message.Lines[0], (Limit-TidyNotesToastText "Topic: $topic")) }
        Send-TidyNotesToast -Text $message.Lines -Level $message.Level -Id $id
    }
    catch {
        $first = ([string]$_.Exception.Message -split '(?<=\.)\s')[0]
        Send-TidyNotesToast -Text "$Action failed", (Limit-TidyNotesToastText $first) -Level Error -Id $id
    }
    finally {
        if ($mutex) {
            if ($held) { $mutex.ReleaseMutex() }
            $mutex.Dispose()
        }
    }
}
