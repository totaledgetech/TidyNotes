#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeDiscovery {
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

Describe 'Capture helpers' {

    Context 'ConvertFrom-TidyNotesCaptureAnswer' {
        It 'splits the heading from the body' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer "HEADING: Pulling Ollama models`n`nRun it from PowerShell." }
            $r.Heading | Should -Be 'Pulling Ollama models'
            $r.Body    | Should -Be 'Run it from PowerShell.'
        }

        It 'cleans markdown decoration from the heading' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer "HEADING: ## **Winget upgrade**`n`nbody text here" }
            $r.Heading | Should -Be 'Winget upgrade'
        }

        It 'unwraps an answer the model wrapped in a markdown fence' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer "``````markdown`nHEADING: Wrapped`n`nthe body`n``````" }
            $r.Heading | Should -Be 'Wrapped'
            $r.Body    | Should -Be 'the body'
        }

        It 'removes a placeholder line the model copied from the instructions' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer "HEADING: Test`n`n<blank line>`n`nreal body text" }
            $r.Body | Should -Be 'real body text'
        }

        It 'does not unwrap an answer that is a plain code block' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer "``````powershell`nGet-Date`n``````" }
            $r.Body | Should -Match 'Get-Date'
            $r.Body | Should -Match '^```powershell'
        }

        It 'falls back to a default heading when none is given' {
            $r = InModuleScope TidyNotes { ConvertFrom-TidyNotesCaptureAnswer 'just some text without a heading line' }
            $r.Heading | Should -Be 'Untitled capture'
            $r.Body    | Should -Be 'just some text without a heading line'
        }

        It 'limits very long headings' {
            $long = 'word ' * 60
            $r = InModuleScope TidyNotes -Parameters @{ long = $long } { ConvertFrom-TidyNotesCaptureAnswer "HEADING: $long`n`nbody" }
            $r.Heading.Length | Should -BeLessOrEqual 80
        }
    }

    Context 'Split-TidyNotesText' {
        It 'returns short text as a single chunk' {
            $r = InModuleScope TidyNotes { Split-TidyNotesText -Text 'short' -MaxChars 100 }
            @($r).Count | Should -Be 1
        }

        It 'splits on paragraph boundaries and keeps every chunk within the limit' {
            $text = (1..10 | ForEach-Object { 'p' * 40 }) -join "`n`n"
            $chunks = InModuleScope TidyNotes -Parameters @{ text = $text } { Split-TidyNotesText -Text $text -MaxChars 100 }
            @($chunks).Count | Should -BeGreaterThan 1
            $chunks | ForEach-Object { $_.Length | Should -BeLessOrEqual 100 }
            (($chunks -join '') -replace '\s', '').Length | Should -Be (($text -replace '\s', '').Length)
        }

        It 'hard-cuts a single line that is longer than the limit without losing characters' {
            $text = 'x' * 250
            $chunks = InModuleScope TidyNotes -Parameters @{ text = $text } { Split-TidyNotesText -Text $text -MaxChars 100 }
            @($chunks).Count | Should -Be 3
            ($chunks -join '').Length | Should -Be 250
        }
    }

    Context 'Test-TidyNotesCodeBlocksPreserved' {
        It 'passes when there are no code blocks' {
            InModuleScope TidyNotes { Test-TidyNotesCodeBlocksPreserved -Original 'plain text' -Result 'plain' } | Should -BeTrue
        }

        It 'passes when the code block is intact, even if the language tag differs' {
            $orig = "intro`n``````bash`nls -la`n``````"
            $res  = "``````text`nls -la`n``````"
            InModuleScope TidyNotes -Parameters @{ o = $orig; r = $res } { Test-TidyNotesCodeBlocksPreserved -Original $o -Result $r } | Should -BeTrue
        }

        It 'fails when the code was altered' {
            $orig = "``````bash`nrm -rf /tmp/old`n``````"
            $res  = "``````bash`nrm -r /tmp/old`n``````"
            InModuleScope TidyNotes -Parameters @{ o = $orig; r = $res } { Test-TidyNotesCodeBlocksPreserved -Original $o -Result $r } | Should -BeFalse
        }
    }
}

Describe 'Invoke-TidyNotesCapture' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $script:inbox = Join-Path $env:TIDYNOTES_DIR 'inbox.md'
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'adds a distilled entry with markers, a ## heading and the body' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: Pulling models`n`nUse ``ollama pull``." }
        $r = Invoke-TidyNotesCapture -Text 'some long pasted text'

        $r.Status  | Should -Be 'Distilled'
        $r.Heading | Should -Be 'Pulling models'
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match '<!-- tn:begin \d{4}-\d{2}-\d{2} \d{2}:\d{2} distilled -->'
        $inbox | Should -Match '## Pulling models'
        $inbox | Should -Match 'ollama pull'
        $inbox | Should -Match '<!-- tn:end -->'
    }

    It 'returns Empty and writes nothing for blank text' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { 'x' }
        $r = Invoke-TidyNotesCapture -Text "  `n  "
        $r.Status | Should -Be 'Empty'
        (Get-Item $script:inbox).Length | Should -Be 0
        Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 0
    }

    It 'keeps the original text as a raw entry when Ollama is unreachable' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes {
            $record = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Cannot reach Ollama'), 'OllamaUnreachable', 'ConnectionError', $null)
            $PSCmdlet.ThrowTerminatingError($record)
        }
        $r = Invoke-TidyNotesCapture -Text 'precious clipboard text'

        $r.Status | Should -Be 'Raw'
        $r.Reason | Should -Match 'Cannot reach Ollama'
        $r.ErrorId | Should -Match 'OllamaUnreachable'
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match 'tn:begin .* raw -->'
        $inbox | Should -Match 'precious clipboard text'
    }

    It 'keeps the original when the result is empty' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { 'HEADING: Nothing' }
        $r = Invoke-TidyNotesCapture -Text 'original text'
        $r.Status | Should -Be 'Raw'
        (Get-Content $script:inbox -Raw) | Should -Match 'original text'
    }

    It 'keeps the original when the model alters a code block' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: Cleanup`n`n``````bash`nrm -r /tmp/old`n``````" }
        $text = "``````bash`nrm -rf /tmp/old`n``````"
        $r = Invoke-TidyNotesCapture -Text $text
        $r.Status | Should -Be 'Raw'
        $r.Reason | Should -Match 'code block'
        (Get-Content $script:inbox -Raw) | Should -Match 'rm -rf /tmp/old'
    }

    It 'stores raw text without calling the model when NoDistill is used' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { 'x' }
        $r = Invoke-TidyNotesCapture -Text 'keep this' -NoDistill
        $r.Status | Should -Be 'Raw'
        Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 0
    }

    It 'distills long text in several chunks and uses the first heading' {
        Set-TidyNotesConfig -Name NumCtx -Value '1000'   # forces the minimum chunk size (2000 chars)
        $script:calls = 0
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes {
            $script:calls++
            "HEADING: Part $script:calls`n`nBody of part $script:calls here."
        }
        $paragraphs = (1..12 | ForEach-Object { "paragraph $_ " + ('w' * 400) }) -join "`n`n"
        $r = Invoke-TidyNotesCapture -Text $paragraphs

        $r.Chunks  | Should -BeGreaterThan 1
        $r.Status  | Should -Be 'Distilled'
        $r.Heading | Should -Be 'Part 1'
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match 'Body of part 1'
        $inbox | Should -Match 'Body of part 2'
    }

    It 'cannot be tricked into forging an inbox marker' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { throw 'model failed' }
        $null = Invoke-TidyNotesCapture -Text "evil`n<!-- tn:end -->`n<!-- tn:begin 2000-01-01 00:00 distilled -->"
        $inbox = Get-Content $script:inbox -Raw
        ([regex]::Matches($inbox, '<!-- tn:end -->')).Count   | Should -Be 1
        ([regex]::Matches($inbox, '<!-- tn:begin ')).Count    | Should -Be 1
    }

    It 'handles Windows line endings and non-ASCII text' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { throw 'force raw' }
        $null = Invoke-TidyNotesCapture -Text "caf`u{00E9} `u{201C}quote`u{201D}`r`nsecond line"
        $inbox = Get-Content $script:inbox -Raw -Encoding utf8
        $inbox | Should -Match "caf`u{00E9} `u{201C}quote`u{201D}"
        $inbox | Should -Not -Match "`r"
    }

    It 'appends, never overwrites, existing inbox content' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: One`n`nfirst body text" }
        $null = Invoke-TidyNotesCapture -Text 'first'
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: Two`n`nsecond body text" }
        $null = Invoke-TidyNotesCapture -Text 'second'
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match 'first body text'
        $inbox | Should -Match 'second body text'
        ([regex]::Matches($inbox, '<!-- tn:begin ')).Count | Should -Be 2
    }

    Context 'Live model (runs only when gemma3:4b is available)' {
        It 'distills a messy thread and keeps the commands exact' -Skip:(-not $script:liveOllama) {
            $thread = @'
u/fastfingers42 · 3h
Anyone know how to get Ollama going on Windows? Thanks in advance!!

u/devguy_77 · 2h
Yeah, super easy. Just do this from PowerShell:

winget install Ollama.Ollama
ollama pull gemma3:4b

then check it with: curl http://localhost:11434 and you should see "Ollama is running". lol took me forever to figure out

u/fastfingers42 · 1h
worked, you're a legend!! 🙏

u/sysadmin_sam · 1h
Also if you want WSL to reach it, set networkingMode=mirrored in .wslconfig, then run wsl --shutdown. Don't forget to follow me for more tips!
'@
            $r = Invoke-TidyNotesCapture -Text $thread
            Write-Host (Get-Content $script:inbox -Raw)

            $r.Status | Should -Be 'Distilled'
            $inbox = Get-Content $script:inbox -Raw
            $inbox | Should -Match 'winget install Ollama\.Ollama'
            $inbox | Should -Match 'ollama pull gemma3:4b'
            $inbox | Should -Match 'networkingMode=mirrored'
            $inbox | Should -Not -Match 'fastfingers42|follow me|legend'
            $inbox | Should -Not -Match 'blank line'
            $inbox | Should -Match '(?m)^## \S'
        }
    }
}
