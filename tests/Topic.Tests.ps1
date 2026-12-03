#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
}

Describe 'Capture topics' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-topic-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $script:inbox = Join-Path $env:TIDYNOTES_DIR 'inbox.md'
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Windows.md') "---`ntags: [windows]`n---`n# Windows`n`n> Windows tips.`n" -NoNewline

        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $true; Message = 'ok' } }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: Docker commands`n`nRun docker ps to list containers." }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $Schema } { @{ fit = 'clearly'; target = 'Windows'; newName = ''; description = ''; tags = @() } }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'You write a one-sentence description*' } { 'Docker commands.' }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'Name the main subject*' } { 'Docker' }
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    Context 'inbox and tidy' {
        It 'records the topic on the entry' {
            $r = Invoke-TidyNotesCapture -Text 'docker ps lists containers' -Topic 'Docker'
            $r.Entry | Should -Match 'distilled topic="Docker" -->'
            (InModuleScope TidyNotes -Parameters @{ p = $script:inbox } { Read-TidyNotesInbox -Path $p }).Topic | Should -Be 'Docker'
        }

        It 'cannot be used to break the entry marker' {
            $null = Invoke-TidyNotesCapture -Text 'something' -Topic 'a" --> <!-- tn:end -->'
            $e = @(InModuleScope TidyNotes -Parameters @{ p = $script:inbox } { Read-TidyNotesInbox -Path $p })
            $e.Count | Should -Be 1
            $e[0].Topic | Should -Not -Match '["<>]'
        }

        It 'creates the note named by the topic without asking the model where it goes' {
            $null = Invoke-TidyNotesCapture -Text 'docker ps lists containers' -Topic 'Docker'
            $r = Invoke-TidyNotesTidy
            $r.Created | Should -Contain 'Docker'
            $t = Get-Content (Join-Path $env:TIDYNOTES_DIR 'Docker.md') -Raw
            $t | Should -Match 'tags: \[docker\]'
            $t | Should -Match '## Docker commands'
            Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 0 -ParameterFilter { $Schema }
        }

        It 'adds to an existing note, whatever the capitals' {
            $null = Invoke-TidyNotesCapture -Text 'some text here' -Topic 'windows'
            (Invoke-TidyNotesTidy).Updated | Should -Contain 'Windows'
        }

        It 'lets the model decide when the topic is not a usable name' {
            $null = Invoke-TidyNotesCapture -Text 'some text here' -Topic 'inbox'
            $null = Invoke-TidyNotesTidy
            Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Schema }
        }
    }

    Context 'suggesting' {
        BeforeAll { function Get-Suggestion { InModuleScope TidyNotes { Get-TidyNotesTopicSuggestion -Text 'x' -Index @(Get-TidyNotesIndex -NotesDir (Get-TidyNotesConfig).NotesDir) } } }

        It 'suggests a new subject' { Get-Suggestion | Should -Be 'Docker' }
        It 'maps a longer answer onto an existing note' {
            Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'Name the main subject*' } { 'Topic: windows settings' }
            Get-Suggestion | Should -Be 'Windows'
        }
        It 'suggests nothing when the model fails' {
            Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'Name the main subject*' } { throw 'down' }
            Get-Suggestion | Should -BeNullOrEmpty
        }
    }

    Context 'the hotkey' {
        BeforeEach {
            Mock Send-TidyNotesToast -ModuleName TidyNotes {}
            Mock Get-Clipboard -ModuleName TidyNotes { 'docker ps lists containers' }
            Mock Show-TidyNotesTopicDialog -ModuleName TidyNotes { 'Docker' }
        }

        It 'offers the suggestion and the existing notes, and records the answer' {
            Invoke-TidyNotesHotkey -Action Capture
            Should -Invoke Show-TidyNotesTopicDialog -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Suggestion -eq 'Docker' -and $NoteNames -contains 'Windows' }
            Get-Content $script:inbox -Raw | Should -Match 'topic="Docker"'
            Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -ParameterFilter { $Text -contains 'Topic: Docker' }
        }

        It 'leaves the choice to the AI when nothing is entered' {
            Mock Show-TidyNotesTopicDialog -ModuleName TidyNotes { '' }
            Invoke-TidyNotesHotkey -Action Capture
            Get-Content $script:inbox -Raw | Should -Not -Match 'topic='
            Get-Content $script:inbox -Raw | Should -Match 'tn:begin'
        }

        It 'does not ask when AskTopic is off' {
            Set-TidyNotesConfig -Name AskTopic -Value off
            Invoke-TidyNotesHotkey -Action Capture
            Should -Invoke Show-TidyNotesTopicDialog -ModuleName TidyNotes -Times 0
        }

        It 'keeps the capture and warns if the window fails' {
            Mock Show-TidyNotesTopicDialog -ModuleName TidyNotes { throw 'no display' }
            Invoke-TidyNotesHotkey -Action Capture
            Get-Content $script:inbox -Raw | Should -Match 'tn:begin'
            Should -Invoke Send-TidyNotesToast -ModuleName TidyNotes -ParameterFilter { $Level -eq 'Warning' -and $Text[0] -eq 'Captured, without a topic' }
        }

        It 'only accepts on or off for AskTopic' {
            { Set-TidyNotesConfig -Name AskTopic -Value maybe } | Should -Throw "*'on' or 'off'*"
        }
    }

    Context 'the window' {
        It 'shows the suggestion, lists the notes and says what will happen' {
            InModuleScope TidyNotes {
                $f = New-TidyNotesTopicForm -Heading 'Docker commands' -Suggestion 'Docker' -NoteNames @('Windows', 'Git') -IconPath (Get-TidyNotesConfig).IconPath
                try {
                    $f.Controls['Topic'].Text | Should -Be 'Docker'
                    $f.Controls['Topic'].Items.Count | Should -Be 2
                    $f.Controls['Status'].Text | Should -Match "new note 'Docker'"
                    $f.Controls['Topic'].Text = 'git'
                    $f.Controls['Status'].Text | Should -Match "your note 'Git'"
                    $f.Controls['Topic'].Text = ''
                    $f.Controls['Status'].Text | Should -Match 'AI will decide'
                }
                finally { $f.Dispose() }
            }
        }
    }
}

Describe 'Filing long text without a topic' {

    BeforeAll {
        $script:index = @(
            [pscustomobject]@{ Name = 'DrawIO'; Path = 'a'; Tags = @('drawio', 'claude-code'); Description = 'Using draw.io locally: creating diagrams and keeping data private.' }
            [pscustomobject]@{ Name = 'Code Harness'; Path = 'b'; Tags = @('opencode'); Description = 'Reference for agent harnesses.' }
        )
        $script:docker = 'Docker builds images. Docker runs containers. Creating data volumes with docker keeps your code. ' * 10
        function Get-Decision { param($Answer, $Body = $script:docker)
            $global:TnAnswer = $Answer
            InModuleScope TidyNotes -Parameters @{ i = $script:index; b = $Body } {
                Get-TidyNotesFilingDecision -Fragment ([pscustomobject]@{ Heading = 'Docker CLI Cheat Sheet'; Body = $b }) -Index $i -NotesDir 'x' } }
    }
    BeforeEach { Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { $global:TnAnswer } }
    AfterAll { Remove-Variable TnAnswer -Scope Global -ErrorAction SilentlyContinue }

    It 'creates the note the model named when the text is clearly about that and never names the pick' {
        $d = Get-Decision @{ fit = 'clearly'; target = 'DrawIO'; newName = 'Docker'; tags = @('drawio') }
        $d.Name  | Should -Be 'Docker'
        $d.IsNew | Should -BeTrue
    }

    It 'does not accept a shared ordinary word as evidence, nor take the same pick back by name' {
        $d = Get-Decision @{ fit = 'clearly'; target = 'DrawIO'; newName = 'DrawIO'; tags = @('drawio') }
        $d.IsNew | Should -BeTrue
        $d.Name  | Should -Be 'Docker CLI Cheat Sheet'
    }

    It 'does not count the single word "code" as a mention of Code Harness' {
        (Get-Decision @{ fit = 'partly'; target = 'Code Harness'; newName = 'Docker'; tags = @() }).Name | Should -Be 'Docker'
    }

    It 'reads a heading the model wrote as a bullet or in bold' -ForEach @('- HEADING: Docker Cheat Sheet', '**HEADING:** Docker Cheat Sheet', '- **HEADING**: Docker Cheat Sheet') {
        $r = InModuleScope TidyNotes -Parameters @{ a = "$_`n`n- `n`n- A guide to Docker." } { ConvertFrom-TidyNotesCaptureAnswer $a }
        $r.Heading | Should -Be 'Docker Cheat Sheet'
        $r.Body    | Should -Be '- A guide to Docker.'
    }
}
