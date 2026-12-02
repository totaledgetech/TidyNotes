#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeDiscovery {
    # The live tests only run when a real Ollama with the default model is reachable.
    $script:liveOllama = $false
    try {
        $tags = Invoke-RestMethod -Uri 'http://localhost:11434/api/tags' -TimeoutSec 2 -ErrorAction Stop
        $script:liveOllama = [bool]($tags.models.name -contains 'gemma3:4b')
    }
    catch { }
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
}

Describe 'Ollama client' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        # Isolated config so the user's real settings never affect the tests.
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        Remove-Item Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG -ErrorAction SilentlyContinue
    }

    Context 'Invoke-TidyNotesLlm' {

        It 'returns the text of the model answer' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'hello' } } }
            Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi' | Should -Be 'hello'
        }

        It 'uses the capture model for Capture and the tidy model for Tidy' {
            Set-TidyNotesConfig -Name CaptureModel -Value 'small:1b'
            Set-TidyNotesConfig -Name TidyModel -Value 'big:27b'
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }

            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly `
                -ParameterFilter { ($Body | ConvertFrom-Json).model -eq 'small:1b' }

            $null = Invoke-TidyNotesLlm -Stage Tidy -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly `
                -ParameterFilter { ($Body | ConvertFrom-Json).model -eq 'big:27b' }
        }

        It 'sends the system prompt, a fixed temperature and the context size' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'user text' -System 'be brief'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
                $b = $Body | ConvertFrom-Json
                $b.messages[0].role -eq 'system' -and $b.messages[0].content -eq 'be brief' -and
                $b.messages[1].content -eq 'user text' -and
                $b.options.temperature -eq 0 -and $b.options.num_ctx -eq 8192 -and
                $b.stream -eq $false
            }
        }

        It 'turns thinking off by default, so a small thinking model cannot run out of room' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi'
            $null = Invoke-TidyNotesLlm -Stage Tidy -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 2 -Exactly -ParameterFilter { ($Body | ConvertFrom-Json).think -eq $false }
        }

        It 'does not send think when the setting is auto' {
            Set-TidyNotesConfig -Name CaptureThinking -Value auto
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { -not ($Body | ConvertFrom-Json).PSObject.Properties['think'] }
        }

        It 'sends think=false when the stage setting is off, and only for that stage' {
            Set-TidyNotesConfig -Name CaptureThinking -Value off
            Set-TidyNotesConfig -Name TidyThinking -Value auto
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { ($Body | ConvertFrom-Json).think -eq $false }
            $null = Invoke-TidyNotesLlm -Stage Tidy -Prompt 'hi'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { -not ($Body | ConvertFrom-Json).PSObject.Properties['think'] }
        }

        It 'lets -Thinking override the setting in either direction, and keeps -NoThink working' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'x' } } }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi' -Thinking Off
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { ($Body | ConvertFrom-Json).think -eq $false }

            Set-TidyNotesConfig -Name TidyThinking -Value off
            $null = Invoke-TidyNotesLlm -Stage Tidy -Prompt 'hi' -Thinking Auto
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { -not ($Body | ConvertFrom-Json).PSObject.Properties['think'] }

            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'hi' -NoThink
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 2 -Exactly -ParameterFilter { ($Body | ConvertFrom-Json).think -eq $false }
        }

        It 'explains an empty answer from a thinking model that ran out of room, and says how to fix it' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                @{ message = @{ content = ''; thinking = ('x' * 500) }; done_reason = 'length'; eval_count = 7756 }
            }
            $schema = @{ type = 'object' }
            $err = { Invoke-TidyNotesLlm -Stage Tidy -Prompt 'x' -Schema $schema } | Should -Throw -ErrorId '*OllamaBadOutput*' -PassThru
            $err.Exception.Message | Should -Match '7756 tokens of thinking'
            $err.Exception.Message | Should -Match 'Set-TidyNotesConfig -Name TidyThinking -Value off'
        }

        It 'reports a plain empty answer without blaming thinking' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = '' }; done_reason = 'stop' } }
            $err = { Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' } | Should -Throw -ErrorId '*OllamaBadOutput*' -PassThru
            $err.Exception.Message | Should -Match 'returned no answer'
            $err.Exception.Message | Should -Not -Match 'thinking'
        }

        It 'sends the schema as the format and returns a parsed result' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = '{"note":"Ollama"}' } } }
            $schema = @{ type = 'object'; properties = @{ note = @{ type = 'string' } }; required = @('note') }

            $r = Invoke-TidyNotesLlm -Stage Tidy -Prompt 'x' -Schema $schema
            $r.note | Should -Be 'Ollama'
            Should -Invoke Invoke-RestMethod -ModuleName TidyNotes -Times 1 -Exactly `
                -ParameterFilter { ($Body | ConvertFrom-Json).format.type -eq 'object' }
        }

        It 'fails with OllamaBadOutput when the model returns invalid JSON' {
            Mock Invoke-RestMethod -ModuleName TidyNotes { @{ message = @{ content = 'not json' } } }
            { Invoke-TidyNotesLlm -Stage Tidy -Prompt 'x' -Schema @{ type = 'object' } } |
                Should -Throw -ErrorId '*OllamaBadOutput*'
        }

        It 'warns when the input filled the whole context window' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                @{ message = @{ content = 'x' }; prompt_eval_count = 8192 }
            }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' -WarningVariable w -WarningAction SilentlyContinue
            "$w" | Should -Match 'truncated'
        }

        It 'does not warn for normal-sized input' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                @{ message = @{ content = 'x' }; prompt_eval_count = 500 }
            }
            $null = Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' -WarningVariable w -WarningAction SilentlyContinue
            $w | Should -BeNullOrEmpty
        }

        It 'reports OllamaUnreachable when the server cannot be reached' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                throw [System.Net.Http.HttpRequestException]::new('No connection could be made')
            }
            { Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' } | Should -Throw -ErrorId '*OllamaUnreachable*'
        }

        It 'reports OllamaTimeout when the request times out' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                throw [System.Threading.Tasks.TaskCanceledException]::new('The request was canceled due to the configured HttpClient.Timeout')
            }
            { Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' } | Should -Throw -ErrorId '*OllamaTimeout*'
        }

        It 'reports OllamaModelNotFound with the pull command' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                $record = [System.Management.Automation.ErrorRecord]::new(
                    [Exception]::new('404'), 'x', 'NotSpecified', $null)
                $record.ErrorDetails = '{"error":"model \"gemma3:4b\" not found, try pulling it first"}'
                throw $record
            }
            { Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' } |
                Should -Throw -ErrorId '*OllamaModelNotFound*' -ExpectedMessage '*ollama pull gemma3:4b*'
        }
    }

    Context 'Test-TidyNotesOllama' {

        It 'is ready when the server is up and the models are installed' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                if ($Uri -like '*/api/version') { @{ version = '0.99' } }
                else { @{ models = @(@{ name = 'gemma3:4b' }) } }
            }
            $r = Test-TidyNotesOllama
            $r.Ready     | Should -BeTrue
            $r.Reachable | Should -BeTrue
            $r.Version   | Should -Be '0.99'
        }

        It 'lists missing models and how to install them' {
            Set-TidyNotesConfig -Name TidyModel -Value 'big:27b'
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                if ($Uri -like '*/api/version') { @{ version = '0.99' } }
                else { @{ models = @(@{ name = 'gemma3:4b' }) } }
            }
            $r = Test-TidyNotesOllama
            $r.Ready   | Should -BeFalse
            $r.Missing | Should -Contain 'big:27b'
            $r.Message | Should -Match 'ollama pull big:27b'
        }

        It 'treats a bare model name as :latest' {
            Set-TidyNotesConfig -Name CaptureModel -Value 'tiny'
            Set-TidyNotesConfig -Name TidyModel -Value 'tiny'
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                if ($Uri -like '*/api/version') { @{ version = '0.99' } }
                else { @{ models = @(@{ name = 'tiny:latest' }) } }
            }
            (Test-TidyNotesOllama).Ready | Should -BeTrue
        }

        It 'does not throw when the server is down, and says so' {
            Mock Invoke-RestMethod -ModuleName TidyNotes {
                throw [System.Net.Http.HttpRequestException]::new('No connection could be made')
            }
            $r = Test-TidyNotesOllama
            $r.Ready     | Should -BeFalse
            $r.Reachable | Should -BeFalse
            $r.Message   | Should -Match 'Cannot reach Ollama'
        }
    }

    Context 'Live Ollama (runs only when gemma3:4b is available)' {

        It 'answers a simple prompt' -Skip:(-not $script:liveOllama) {
            $r = Invoke-TidyNotesLlm -Stage Capture -Prompt 'Reply with exactly the single word: pong'
            $r | Should -Match 'pong'
        }

        It 'returns schema-shaped JSON' -Skip:(-not $script:liveOllama) {
            $schema = @{
                type       = 'object'
                properties = @{ topic = @{ type = 'string' } }
                required   = @('topic')
            }
            $r = Invoke-TidyNotesLlm -Stage Capture -Schema $schema `
                -Prompt 'What is the main topic of this text? Text: Ollama runs language models locally.'
            $r.Keys | Should -Contain 'topic'
            $r.topic | Should -Not -BeNullOrEmpty
        }

        It 'reports a missing model with the pull command' -Skip:(-not $script:liveOllama) {
            { Invoke-TidyNotesLlm -Stage Capture -Prompt 'x' -Model 'no-such-model:1b' } |
                Should -Throw -ErrorId '*OllamaModelNotFound*'
        }

        It 'sees the real server as ready' -Skip:(-not $script:liveOllama) {
            (Test-TidyNotesOllama).Reachable | Should -BeTrue
        }
    }
}
