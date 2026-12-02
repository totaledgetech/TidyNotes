#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeDiscovery {
    $script:hasBurntToast = [bool](Get-Module -ListAvailable BurntToast)
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
    if (Get-Module -ListAvailable BurntToast) { Import-Module BurntToast }

    function Get-Toast {
        param($Kind, $Result)
        InModuleScope TidyNotes -Parameters @{ k = $Kind; r = $Result } { ConvertTo-TidyNotesToastMessage -Kind $k -Result $r }
    }
}

Describe 'Toast messages' {

    Context 'Capture' {
        It 'shows the heading when the capture was distilled' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Distilled'; Heading = 'Ollama Installation on Windows' })
            $t.Level | Should -Be 'Info'
            $t.Lines | Should -Be @('Captured', 'Ollama Installation on Windows')
        }

        It 'warns about an empty clipboard' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Empty' })
            $t.Level | Should -Be 'Warning'
            $t.Lines[1] | Should -Match 'clipboard is empty'
        }

        It 'explains in plain words when Ollama is not running' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Raw'; ErrorId = 'OllamaUnreachable,Invoke-OllamaRequest'; Reason = 'Cannot reach Ollama at http://localhost:11434. Is it running?' })
            $t.Level | Should -Be 'Warning'
            $t.Lines[0] | Should -Be 'Saved as raw text'
            $t.Lines[1] | Should -Match "Ollama isn't running"
        }

        It 'explains an empty or unusable model answer in plain words' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Raw'; ErrorId = 'OllamaBadOutput,Invoke-TidyNotesLlm'; Reason = 'The model returned no answer after 7756 tokens of thinking.' })
            $t.Level    | Should -Be 'Warning'
            $t.Lines[1] | Should -Match 'no usable answer'
        }

        It 'tells you the pull command when the model is missing' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Raw'; ErrorId = 'OllamaModelNotFound'; Reason = 'Install it with: ollama pull gemma3:4b' })
            $t.Lines[1] | Should -Match 'ollama pull gemma3:4b'
        }

        It 'shortens an unknown reason instead of flooding the toast' {
            $t = Get-Toast Capture ([pscustomobject]@{ Status = 'Raw'; ErrorId = 'Other'; Reason = ('long ' * 80) })
            $t.Lines[1].Length | Should -BeLessOrEqual 110
        }
    }

    Context 'Tidy' {
        It 'reports an empty inbox quietly' {
            $t = Get-Toast Tidy ([pscustomobject]@{ Status = 'Empty' })
            $t.Level | Should -Be 'Info'
            $t.Lines[0] | Should -Be 'Inbox is empty'
        }

        It 'reports new and updated notes separately' {
            $t = Get-Toast Tidy ([pscustomobject]@{
                    Status = 'Done'; Processed = 3; Created = @('Windows Taskbar'); Updated = @('Git', 'Ollama'); Duplicates = 0; Failed = @() })
            $t.Level | Should -Be 'Info'
            $t.Lines[0] | Should -Be '3 processed, 1 new, 2 updated'
            $t.Lines[1] | Should -Be 'New: Windows Taskbar  |  Updated: Git, Ollama'
        }

        It 'mentions content that was already filed' {
            $t = Get-Toast Tidy ([pscustomobject]@{ Status = 'Done'; Processed = 1; Created = @(); Updated = @(); Duplicates = 1; Failed = @() })
            $t.Lines[0] | Should -Match '1 already filed'
            $t.Lines[1] | Should -Match 'already filed'
        }

        It 'warns, with the reason, when entries failed and stayed in the inbox' {
            $t = Get-Toast Tidy ([pscustomobject]@{
                    Status = 'Done'; Processed = 2; Created = @(); Updated = @('Git'); Duplicates = 0
                    Failed = @([pscustomobject]@{ Stamp = 'x'; Reason = 'model exploded' }) })
            $t.Level | Should -Be 'Warning'
            $t.Lines[0] | Should -Match '2 processed.*1 failed'
            $t.Lines[1] | Should -Match '1 entry stayed in the inbox: model exploded'
        }

        It 'is an error when tidy could not run, using the first sentence of the reason' {
            $t = Get-Toast Tidy ([pscustomobject]@{ Status = 'Aborted'; Message = "Cannot reach Ollama at http://localhost:11434. Is it running? Start the Ollama app." })
            $t.Level | Should -Be 'Error'
            $t.Lines[0] | Should -Be 'Tidy could not run'
            $t.Lines[1] | Should -Be 'Cannot reach Ollama at http://localhost:11434.'
        }

        It 'keeps long note lists short with a +N more' {
            $names = 1..30 | ForEach-Object { "Note number $_" }
            $t = Get-Toast Tidy ([pscustomobject]@{ Status = 'Done'; Processed = 30; Created = $names; Updated = @(); Duplicates = 0; Failed = @() })
            $t.Lines[1] | Should -Match '\+\d+ more'
            $t.Lines[1].Length | Should -BeLessThan 80
        }
    }
}

Describe 'Send-TidyNotesToast' -Skip:(-not $script:hasBurntToast) {

    BeforeEach {
        Mock New-BurntToastNotification -ModuleName TidyNotes {}
    }

    It 'shows a title line plus two lines of text and the icon' {
        Send-TidyNotesToast -Text 'Captured', 'Some heading', 'ignored third line'
        Should -Invoke New-BurntToastNotification -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
            $Text.Count -eq 3 -and $Text[0] -eq 'TidyNotes' -and $Text[1] -eq 'Captured' -and $Text[2] -eq 'Some heading' -and $AppLogo -like '*TidyNotes.png'
        }
    }

    It 'marks warnings and makes errors urgent' {
        Send-TidyNotesToast -Text 'a', 'b' -Level Warning
        Should -Invoke New-BurntToastNotification -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Text[0] -eq 'TidyNotes ⚠' -and -not $Urgent }
        Send-TidyNotesToast -Text 'a', 'b' -Level Error
        Should -Invoke New-BurntToastNotification -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Text[0] -eq 'TidyNotes ✖' -and $Urgent }
    }

    It 'passes the id (so a toast can replace the previous one) and the silent flag' {
        Send-TidyNotesToast -Text 'a', 'b' -Id 'TidyNotes-Capture' -Silent
        Should -Invoke New-BurntToastNotification -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
            $UniqueIdentifier -eq 'TidyNotes-Capture' -and $Silent
        }
    }
}

Describe 'Invoke-TidyNotesHotkey' {

    BeforeEach {
        Mock Send-TidyNotesToast -ModuleName TidyNotes {}
        Mock Invoke-TidyNotesCapture -ModuleName TidyNotes { [pscustomobject]@{ Status = 'Distilled'; Heading = 'My Heading' } }
        Mock Invoke-TidyNotesTidy -ModuleName TidyNotes {
            [pscustomobject]@{ Status = 'Done'; Processed = 1; Created = @('New One'); Updated = @(); Duplicates = 0; Failed = @() }
        }
    }

    It 'captures, showing a silent progress toast and then the result under the same id' {
        Invoke-TidyNotesHotkey -Action Capture
        Should -Invoke Invoke-TidyNotesCapture -ModuleName TidyNotes -Times 1 -Exactly
        Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Silent -and $Id -eq 'TidyNotes-Capture' }
        Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
            -not $Silent -and $Id -eq 'TidyNotes-Capture' -and $Text[1] -eq 'My Heading' -and $Level -eq 'Info'
        }
    }

    It 'tidies and reports the result' {
        Invoke-TidyNotesHotkey -Action Tidy
        Should -Invoke Invoke-TidyNotesTidy -ModuleName TidyNotes -Times 1 -Exactly
        Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
            -not $Silent -and $Id -eq 'TidyNotes-Tidy' -and $Text[0] -eq '1 processed, 1 new'
        }
    }

    It 'turns an unexpected error into an error toast instead of throwing' {
        Mock Invoke-TidyNotesCapture -ModuleName TidyNotes { throw 'something unexpected happened. More detail.' }
        { Invoke-TidyNotesHotkey -Action Capture } | Should -Not -Throw
        Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
            $Level -eq 'Error' -and $Text[0] -eq 'Capture failed' -and $Text[1] -eq 'something unexpected happened.'
        }
    }

    It 'refuses to start a second tidy while one is running' {
        # Another process holds the lock (a mutex can be re-entered by the thread that owns it).
        $job = Start-Job {
            $m = [System.Threading.Mutex]::new($false, 'Local\TidyNotesTidyRun')
            $null = $m.WaitOne()
            'held'
            Start-Sleep -Seconds 8
            $m.ReleaseMutex()
        }
        try {
            $deadline = (Get-Date).AddSeconds(10)
            $out = @()
            while (-not ($out -contains 'held') -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200; $out += Receive-Job $job }
            $out | Should -Contain 'held'

            Invoke-TidyNotesHotkey -Action Tidy

            Should -Invoke Invoke-TidyNotesTidy -ModuleName TidyNotes -Times 0
            Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
                $Text[0] -eq 'Tidy is already running' -and $Level -eq 'Warning'
            }
        }
        finally { Stop-Job $job -ErrorAction SilentlyContinue; Remove-Job $job -Force -ErrorAction SilentlyContinue }
    }

    It 'releases the tidy lock so the next tidy can run' {
        Invoke-TidyNotesHotkey -Action Tidy
        Invoke-TidyNotesHotkey -Action Tidy
        Should -Invoke Invoke-TidyNotesTidy -ModuleName TidyNotes -Times 2 -Exactly
    }
}
