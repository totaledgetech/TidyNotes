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

    function Add-TestEntry {
        param([string]$Content, [string]$Status = 'distilled')
        InModuleScope TidyNotes -Parameters @{ c = $Content; s = $Status; p = $script:inbox } {
            Add-TidyNotesInboxEntry -Path $p -Status $s -Content $c
        }
    }

    function New-IndexFile {
        # Pretends search by meaning has been used before: an index file exists.
        New-Item -ItemType Directory (Split-Path $script:store) -Force | Out-Null
        Set-Content $script:store '{}'
    }

    function Set-TestDecision {
        # Mock bodies run in a different scope from the tests, so they share data through a global.
        param($Decision)
        $global:TnTestDecision = $Decision
    }
}

Describe 'Note store helpers' {

    Context 'ConvertTo-TidyNotesSafeName' {
        It 'removes characters Windows forbids' {
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName 'Ollama/Setup: v2?' } | Should -Be 'Ollama Setup v2'
        }
        It 'uses only the first line' {
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName "Ollama`nThis is an explanation" } | Should -Be 'Ollama'
        }
        It 'removes an .md extension and markdown decoration' {
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName '## **BitLocker**.md' } | Should -Be 'BitLocker'
        }
        It 'limits the length' {
            $r = InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName ('word ' * 40) }
            $r.Length | Should -BeLessOrEqual 50
        }
        It 'rejects reserved and empty names' {
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName 'inbox' } | Should -BeNullOrEmpty
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName 'CON' } | Should -BeNullOrEmpty
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName '???' } | Should -BeNullOrEmpty
            InModuleScope TidyNotes { ConvertTo-TidyNotesSafeName '' } | Should -BeNullOrEmpty
        }
    }

    Context 'Format-TidyNotesDescription' {
        BeforeAll { function Format-Desc { param($Text, $Fallback = 'The heading') InModuleScope TidyNotes -Parameters @{ t = $Text; f = $Fallback } { Format-TidyNotesDescription -Text $t -Fallback $f } } }

        It 'drops the "This note covers" preamble, quotes and markdown, and ends with a period' {
            Format-Desc '"This note covers hiding the search box"' | Should -Be 'Hiding the search box.'
            Format-Desc '> **The note describes** git branches.' | Should -Not -Match '^\*|^>'
            Format-Desc 'the note explains espresso timing'      | Should -Be 'Espresso timing.'
        }
        It 'keeps only the first line' {
            Format-Desc "A short description.`nAnd some chatter after it." | Should -Be 'A short description.'
        }
        It 'uses the fallback when the answer is empty' {
            Format-Desc '' 'Hiding the search box' | Should -Be 'Hiding the search box.'
        }
        It 'limits the length' {
            (Format-Desc ('word ' * 100)).Length | Should -BeLessOrEqual 201
        }
    }

    Context 'ConvertTo-TidyNotesTagList' {
        It 'lowercases, hyphenates, removes punctuation and duplicates, and caps the count' {
            $r = InModuleScope TidyNotes { ConvertTo-TidyNotesTagList @('AI', 'Local LLM!', 'ai', 'wsl', 'extra') }
            $r | Should -Be @('ai', 'local-llm', 'wsl')
        }
        It 'handles null' {
            @(InModuleScope TidyNotes { ConvertTo-TidyNotesTagList $null }).Count | Should -Be 0
        }
    }

    Context 'Format-TidyNotesSectionBody' {
        It 'demotes # and ## headings but leaves ### alone' {
            $r = InModuleScope TidyNotes { Format-TidyNotesSectionBody "# Title`n## Sub`n### Keep`ntext" }
            $r | Should -Be "### Title`n### Sub`n### Keep`ntext"
        }
        It 'does not touch comment lines inside fenced code' {
            $body = "text`n``````bash`n# a comment`n## another`n``````"
            $r = InModuleScope TidyNotes -Parameters @{ b = $body } { Format-TidyNotesSectionBody $b }
            $r | Should -Be $body
        }
    }

    Context 'New-TidyNotesNoteText' {
        It 'builds frontmatter, exactly one title, a description and the first section' {
            $t = InModuleScope TidyNotes {
                New-TidyNotesNoteText -Title 'Ollama' -Description 'Local LLMs.' -Tags @('ai', 'ollama') -Heading 'Pulling models' -Body 'Use ollama pull.'
            }
            $t | Should -Match '(?s)\A---\ntags: \[ai, ollama\]\n---\n# Ollama\n\n> Local LLMs\.\n\n---\n\n## Pulling models\n\nUse ollama pull\.\n\z'
            ([regex]::Matches($t, '(?m)^# ')).Count | Should -Be 1
        }
    }

    Context 'Add-TidyNotesSection' {
        BeforeEach {
            $script:note = Join-Path ([IO.Path]::GetTempPath()) "tn-note-$([guid]::NewGuid()).md"
        }
        AfterEach { Remove-Item $script:note -Force -ErrorAction SilentlyContinue }

        It 'appends a section and never adds a second title' {
            Set-Content $script:note "---`ntags: [ai]`n---`n# Ollama`n`n> Local LLMs.`n`n---`n`n## First`n`nfirst body text`n" -NoNewline
            $r = InModuleScope TidyNotes -Parameters @{ p = $script:note } {
                Add-TidyNotesSection -Path $p -Heading 'Second' -Body "# Rogue Title`nsecond body text"
            }
            $r | Should -Be 'Appended'
            $t = Get-Content $script:note -Raw
            ([regex]::Matches($t, '(?m)^# ')).Count | Should -Be 1
            $t | Should -Match '## Second'
            $t | Should -Match '### Rogue Title'
            $t | Should -Match 'first body text'
        }

        It 'skips content that is already in the note' {
            Set-Content $script:note "# Note`n`n---`n`n## First`n`nthe same body`n" -NoNewline
            $r = InModuleScope TidyNotes -Parameters @{ p = $script:note } {
                Add-TidyNotesSection -Path $p -Heading 'Again' -Body "the   same`nbody"
            }
            $r | Should -Be 'Duplicate'
            (Get-Content $script:note -Raw) | Should -Not -Match 'Again'
        }

        It 'adds new tags to existing frontmatter' {
            Set-Content $script:note "---`ntags: [ai]`n---`n# Note`n" -NoNewline
            $null = InModuleScope TidyNotes -Parameters @{ p = $script:note } {
                Add-TidyNotesSection -Path $p -Heading 'H' -Body 'some new content' -Tags @('ai', 'wsl')
            }
            (Get-Content $script:note -Raw) | Should -Match 'tags: \[ai, wsl\]'
        }

        It 'does not invent frontmatter or a title for a hand-written note without them' {
            Set-Content $script:note "just my own notes`n" -NoNewline
            $null = InModuleScope TidyNotes -Parameters @{ p = $script:note } {
                Add-TidyNotesSection -Path $p -Heading 'H' -Body 'some new content' -Tags @('ai')
            }
            $t = Get-Content $script:note -Raw
            $t | Should -Match '\Ajust my own notes'
            $t | Should -Not -Match '(?m)^# '
            $t | Should -Not -Match 'tags:'
        }
    }

    Context 'Find-TidyNotesNoteNamedIn' {
        BeforeAll {
            $script:idx = @('Git', 'Ollama', 'WSL', 'WSL Export', 'PowerShell') | ForEach-Object { [pscustomobject]@{ Name = $_ } }
            function Find-Named { param($Text) (InModuleScope TidyNotes -Parameters @{ i = $script:idx; t = $Text } { Find-TidyNotesNoteNamedIn -Index $i -Text $t }).Name }
        }
        It 'finds a note named as whole words, ignoring case and punctuation' {
            Find-Named 'powershell execution policy' | Should -Be 'PowerShell'
            Find-Named 'Git: feature branches'       | Should -Be 'Git'
        }
        It 'prefers the longest matching name' {
            Find-Named 'WSL Export tips' | Should -Be 'WSL Export'
            Find-Named 'WSL networking'  | Should -Be 'WSL'
        }
        It 'does not match inside another word, and returns nothing when there is no match' {
            Find-Named 'Digital library' | Should -BeNullOrEmpty
            Find-Named 'Windows Taskbar' | Should -BeNullOrEmpty
            Find-Named ''                | Should -BeNullOrEmpty
        }
    }

    Context 'Select-TidyNotesCandidates' {
        It 'returns every note when the collection is small' {
            $idx = 1..5 | ForEach-Object { [pscustomobject]@{ Name = "N$_"; Tags = @(); Description = '' } }
            @(InModuleScope TidyNotes -Parameters @{ i = $idx } { Select-TidyNotesCandidates -Index $i -Text 'anything' -Max 30 }).Count | Should -Be 5
        }
        It 'ranks relevant notes first when there are many' {
            $idx = @(1..40 | ForEach-Object { [pscustomobject]@{ Name = "Filler$_"; Tags = @(); Description = '' } }) +
                   [pscustomobject]@{ Name = 'Ollama'; Tags = @('ai'); Description = 'Local models' }
            $r = InModuleScope TidyNotes -Parameters @{ i = $idx } { Select-TidyNotesCandidates -Index $i -Text 'Pull an Ollama model' -Max 5 }
            @($r).Count | Should -Be 5
            @($r)[0].Name | Should -Be 'Ollama'
        }
    }
}

Describe 'Inbox helpers' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $script:inbox = Join-Path $env:TIDYNOTES_DIR 'inbox.md'
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'parses entries with status and content' {
        Add-TestEntry "## One`n`nfirst"
        Add-TestEntry 'raw text here' -Status raw
        $e = InModuleScope TidyNotes -Parameters @{ p = $script:inbox } { Read-TidyNotesInbox -Path $p }
        @($e).Count | Should -Be 2
        $e[0].Status  | Should -Be 'distilled'
        $e[0].Content | Should -Be "## One`n`nfirst"
        $e[1].Status  | Should -Be 'raw'
    }

    It 'removes only the requested entry and keeps one captured in the meantime' {
        Add-TestEntry "## One`n`nfirst"
        Add-TestEntry "## Two`n`nsecond"
        $entries = InModuleScope TidyNotes -Parameters @{ p = $script:inbox } { Read-TidyNotesInbox -Path $p }
        Add-TestEntry "## Three`n`nthird, captured while tidy was running"

        $ok = InModuleScope TidyNotes -Parameters @{ p = $script:inbox; b = $entries[0].Block } { Remove-TidyNotesInboxEntry -Path $p -Block $b }
        $ok | Should -BeTrue
        $t = Get-Content $script:inbox -Raw
        $t | Should -Not -Match 'first'
        $t | Should -Match 'second'
        $t | Should -Match 'third'
    }

    It 'reports false when the entry is no longer in the inbox' {
        $ok = InModuleScope TidyNotes -Parameters @{ p = $script:inbox } { Remove-TidyNotesInboxEntry -Path $p -Block 'not there' }
        $ok | Should -BeFalse
    }
}

Describe 'Invoke-TidyNotesTidy' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $script:inbox = Join-Path $env:TIDYNOTES_DIR 'inbox.md'

        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $true; Message = 'ok' } }
        # Filing decisions (calls with a schema) come from $global:TnTestDecision inside the module.
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $Schema } { $global:TnTestDecision }
        # Distilling (calls without a schema), used for raw entries.
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { "HEADING: Distilled later`n`nA cleaned up body for the raw entry." }
        # The description of a new note is its own request.
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'You write a one-sentence description*' } { 'Running local models.' }

        Set-TestDecision @{ target = 'NEW'; newName = 'Ollama'; description = 'Running local models.'; tags = @('ai', 'ollama') }
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
        Remove-Variable TnTestDecision -Scope Global -ErrorAction SilentlyContinue
    }

    It 'creates a new note with tags, one title, a description and the section, and empties the inbox' {
        Add-TestEntry "## Pulling models`n`nUse ``ollama pull``."
        $r = Invoke-TidyNotesTidy

        $r.Status | Should -Be 'Done'
        $r.Processed | Should -Be 1
        $r.Created | Should -Contain 'Ollama'
        $note = Join-Path $env:TIDYNOTES_DIR 'Ollama.md'
        $t = Get-Content $note -Raw
        $t | Should -Match '(?s)\A---\ntags: \[ai, ollama\]\n---\n# Ollama\n'
        $t | Should -Match '> Running local models\.'
        $t | Should -Match '## Pulling models'
        ([regex]::Matches($t, '(?m)^# ')).Count | Should -Be 1
        (Get-Content $script:inbox -Raw) | Should -Not -Match 'tn:begin'
    }

    It 'appends to an existing note without adding another title' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "---`ntags: [git]`n---`n# Git`n`n> Git help.`n" -NoNewline
        Set-TestDecision @{ target = 'Git'; newName = ''; description = ''; tags = @('git') }
        Add-TestEntry "## Feature branches`n`nUse git switch -c."

        $r = Invoke-TidyNotesTidy
        $r.Updated | Should -Contain 'Git'
        $t = Get-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') -Raw
        ([regex]::Matches($t, '(?m)^# ')).Count | Should -Be 1
        $t | Should -Match '## Feature branches'
        Test-Path (Join-Path $env:TIDYNOTES_DIR 'Git.md.tmp*') | Should -BeFalse
    }

    It 'distills raw entries first, then files them' {
        Add-TestEntry 'some raw clipboard text that capture could not distill' -Status raw
        $r = Invoke-TidyNotesTidy
        $r.Processed | Should -Be 1
        (Get-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') -Raw) | Should -Match '## Distilled later'
    }

    It 'leaves a failing entry in the inbox and still files the others' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $Schema } {
            if ($Prompt -match 'POISON') { throw 'model exploded' }
            $global:TnTestDecision
        }
        Add-TestEntry "## Bad`n`nPOISON text that will fail"
        Add-TestEntry "## Good`n`nwell behaved text here"

        $r = Invoke-TidyNotesTidy
        $r.Processed    | Should -Be 1
        $r.Failed.Count | Should -Be 1
        $r.Failed[0].Reason | Should -Match 'model exploded'
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match 'POISON'
        $inbox | Should -Not -Match 'well behaved'
    }

    It 'aborts without touching the inbox when Ollama is not ready' {
        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $false; Message = 'Cannot reach Ollama' } }
        Add-TestEntry "## One`n`nkeep me"
        $r = Invoke-TidyNotesTidy
        $r.Status  | Should -Be 'Aborted'
        $r.Message | Should -Match 'Cannot reach Ollama'
        (Get-Content $script:inbox -Raw) | Should -Match 'keep me'
    }

    It 'reports Empty for an empty inbox' {
        (Invoke-TidyNotesTidy).Status | Should -Be 'Empty'
    }

    It 'changes nothing with -WhatIf' {
        Add-TestEntry "## One`n`nstay put"
        $before = Get-Content $script:inbox -Raw
        $null = Invoke-TidyNotesTidy -WhatIf
        (Get-Content $script:inbox -Raw) | Should -Be $before
        Test-Path (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') | Should -BeFalse
        Test-Path (Join-Path $env:TIDYNOTES_DIR '.backup') | Should -BeFalse
    }

    It 'backs up the inbox before changing it' {
        Add-TestEntry "## One`n`nback me up"
        $null = Invoke-TidyNotesTidy
        $backups = Get-ChildItem (Join-Path $env:TIDYNOTES_DIR '.backup') -Filter 'inbox-*.md'
        @($backups).Count | Should -Be 1
        (Get-Content $backups[0].FullName -Raw) | Should -Match 'back me up'
    }

    It 'counts and removes content that is already in the note' {
        Add-TestEntry "## One`n`nthe very same text"
        $null = Invoke-TidyNotesTidy
        Add-TestEntry "## One again`n`nthe very same text"
        Set-TestDecision @{ target = 'Ollama'; newName = ''; description = ''; tags = @() }
        $r = Invoke-TidyNotesTidy
        $r.Duplicates | Should -Be 1
        (Get-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') -Raw) | Should -Not -Match 'One again'
        (Get-Content $script:inbox -Raw) | Should -Not -Match 'tn:begin'
    }

    It 'files a second entry into the note the first one just created' {
        Add-TestEntry "## First`n`nfirst body of text"
        Add-TestEntry "## Second`n`nsecond body of text"
        $r = Invoke-TidyNotesTidy
        $r.Processed | Should -Be 2
        @($r.Created).Count | Should -Be 1
        $t = Get-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') -Raw
        $t | Should -Match '## First'
        $t | Should -Match '## Second'
        @(Get-ChildItem $env:TIDYNOTES_DIR -Filter '*.md' | Where-Object Name -ne 'inbox.md').Count | Should -Be 1
    }

    It 'matches a suggested new name to an existing note case-insensitively' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') "# Ollama`n" -NoNewline
        Set-TestDecision @{ target = 'NEW'; newName = 'ollama'; description = 'x'; tags = @() }
        Add-TestEntry "## One`n`nbody that is new here"
        $r = Invoke-TidyNotesTidy
        $r.Updated | Should -Contain 'Ollama'
        $r.Created.Count | Should -Be 0
    }

    It 'sanitizes a messy suggested name into a safe file name' {
        Set-TestDecision @{ target = 'NEW'; newName = 'Ollama/Setup: v2?'; description = 'x'; tags = @() }
        Add-TestEntry "## One`n`nbody that is new here"
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Ollama Setup v2'
        Test-Path (Join-Path $env:TIDYNOTES_DIR 'Ollama Setup v2.md') | Should -BeTrue
    }

    It 'falls back to the heading when the suggested name is unusable' {
        Set-TestDecision @{ target = 'NEW'; newName = '???'; description = 'x'; tags = @() }
        Add-TestEntry "## Winget upgrade`n`nbody that is new here"
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Winget upgrade'
    }

    It 'accepts a weakly rated existing note when the note is actually mentioned in the text' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "---`ntags: [git]`n---`n# Git`n" -NoNewline
        Set-TestDecision @{ fit = 'no'; target = 'Git'; newName = 'Feature Branching'; description = 'x'; tags = @() }
        Add-TestEntry "## Feature branch workflow`n`nRun git switch -c feature/x to start a branch."
        $r = Invoke-TidyNotesTidy
        $r.Updated | Should -Contain 'Git'
        @($r.Created).Count | Should -Be 0
    }

    It 'turns a weak pick with no evidence into a new note and leaves the existing note alone' {
        $ollama = Join-Path $env:TIDYNOTES_DIR 'Ollama.md'
        Set-Content $ollama "---`ntags: [ai, ollama]`n---`n# Ollama`n" -NoNewline
        $before = Get-Content $ollama -Raw
        Set-TestDecision @{ fit = 'partly'; target = 'Ollama'; newName = 'Windows Taskbar'; description = 'x'; tags = @('windows') }
        Add-TestEntry "## Hiding the search box`n`nSettings > Personalization > Taskbar > Search > Hidden."
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Windows Taskbar'
        (Get-Content $ollama -Raw) | Should -Be $before
    }

    It 'rejects a clearly rated note when the snippet shares nothing with it' {
        # A small model once rated a Windows taskbar tip as a clear fit for the Git note.
        $git = Join-Path $env:TIDYNOTES_DIR 'Git.md'
        Set-Content $git "---`ntags: [git]`n---`n# Git`n`n> Git and GitHub how-to: setup, branches, pull requests.`n" -NoNewline
        $before = Get-Content $git -Raw
        Set-TestDecision @{ fit = 'clearly'; target = 'Git'; newName = 'Windows Taskbar'; description = 'x'; tags = @() }
        Add-TestEntry "## Hiding the search box`n`nSettings > Personalization > Taskbar > Search > Hidden."
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Windows Taskbar'
        (Get-Content $git -Raw) | Should -Be $before
    }

    It 'accepts a clearly rated existing note when the snippet shares vocabulary with its description' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') "---`ntags: [ai]`n---`n# Ollama`n`n> Running local language models.`n" -NoNewline
        Set-TestDecision @{ fit = 'clearly'; target = 'Ollama'; newName = ''; description = ''; tags = @() }
        Add-TestEntry "## Quantization`n`nSmaller quantized models use less VRAM at some quality cost."
        (Invoke-TidyNotesTidy).Updated | Should -Contain 'Ollama'
    }

    It 'does not add brand-new tags to an existing note' {
        $git = Join-Path $env:TIDYNOTES_DIR 'Git.md'
        Set-Content $git "---`ntags: [git, github]`n---`n# Git`n" -NoNewline
        Set-TestDecision @{ fit = 'clearly'; target = 'Git'; newName = ''; description = ''; tags = @('git', 'brandnew') }
        Add-TestEntry "## Rebase`n`nUse git rebase -i to tidy history."
        $null = Invoke-TidyNotesTidy
        $t = Get-Content $git -Raw
        $t | Should -Match 'tags: \[git, github\]'
        $t | Should -Not -Match 'brandnew'
    }
    It 'files into the existing note when the name the model suggests contains its name' {
        $ps = Join-Path $env:TIDYNOTES_DIR 'PowerShell.md'
        Set-Content $ps "---`ntags: [powershell]`n---`n# PowerShell`n`n> Scripting tips.`n" -NoNewline
        # A small model said "no fit" but named the topic after the note it means.
        Set-TestDecision @{ fit = 'no'; target = 'NEW'; newName = 'PowerShell execution policy'; description = 'x'; tags = @() }
        Add-TestEntry "## Allowing local scripts`n`nRun Set-ExecutionPolicy RemoteSigned for your own scripts."
        $r = Invoke-TidyNotesTidy
        $r.Updated | Should -Contain 'PowerShell'
        @($r.Created).Count | Should -Be 0
        (Get-Content $ps -Raw) | Should -Match 'Allowing local scripts'
    }

    It 'files into the existing note when the model tags it with the note name and the snippet fits its description' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') "---`ntags: [ai]`n---`n# Ollama`n`n> Running local language models.`n" -NoNewline
        Set-TestDecision @{ fit = 'partly'; target = 'NEW'; newName = 'Quantized Models'; description = 'x'; tags = @('ai', 'ollama') }
        Add-TestEntry "## Quantization and VRAM`n`nSmaller quantized models use less VRAM."
        (Invoke-TidyNotesTidy).Updated | Should -Contain 'Ollama'
    }

    It 'does not file into a note only because the model tagged it that way' {
        $ps = Join-Path $env:TIDYNOTES_DIR 'PowerShell.md'
        Set-Content $ps "---`ntags: [powershell]`n---`n# PowerShell`n`n> PowerShell scripting tips, profile and execution policy.`n" -NoNewline
        $before = Get-Content $ps -Raw
        # A small model tagged a registry tip "powershell" for no good reason.
        Set-TestDecision @{ fit = 'partly'; target = 'NEW'; newName = 'Windows Context Menu'; description = 'x'; tags = @('powershell', 'windows') }
        Add-TestEntry "## Restoring the classic context menu`n`nAdd the registry key that disables the Windows 11 compact menu."
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Windows Context Menu'
        (Get-Content $ps -Raw) | Should -Be $before
    }

    It 'still creates a new note when nothing the model said names an existing note' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "---`ntags: [git]`n---`n# Git`n" -NoNewline
        Set-TestDecision @{ fit = 'clearly'; target = 'Git'; newName = 'Windows Taskbar'; description = 'x'; tags = @('windows', 'taskbar') }
        Add-TestEntry "## Hiding the search box`n`nSettings > Personalization > Taskbar > Search > Hidden."
        $r = Invoke-TidyNotesTidy
        $r.Created | Should -Contain 'Windows Taskbar'
    }

    It 'matches whole words only, so Git does not capture Digital' {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "---`ntags: [git]`n---`n# Git`n" -NoNewline
        Set-TestDecision @{ fit = 'no'; target = 'NEW'; newName = 'Digital Library'; description = 'x'; tags = @('library') }
        Add-TestEntry "## Borrowing ebooks`n`nUse the library app to borrow ebooks."
        (Invoke-TidyNotesTidy).Created | Should -Contain 'Digital Library'
    }

    Context 'keeping the search index current' {
        BeforeEach {
            Mock Update-TidyNotesIndex -ModuleName TidyNotes {}
            $script:store = InModuleScope TidyNotes { Get-TidyNotesEmbeddingStorePath }
        }
        AfterEach { Remove-Item $script:store -Force -ErrorAction SilentlyContinue }


        It 'updates the index after filing when an index already exists' {
            New-IndexFile
            Add-TestEntry "## One`n`nsomething worth keeping"
            $r = Invoke-TidyNotesTidy
            Should -Invoke Update-TidyNotesIndex -ModuleName TidyNotes -Times 1 -Exactly
            $r.IndexUpdated | Should -BeTrue
        }

        It 'leaves the index alone when search by meaning has never been used' {
            Add-TestEntry "## One`n`nsomething worth keeping"
            $r = Invoke-TidyNotesTidy
            Should -Invoke Update-TidyNotesIndex -ModuleName TidyNotes -Times 0
            $r.IndexUpdated | Should -BeNullOrEmpty
        }

        It 'does not update the index when no note changed' {
            New-IndexFile
            (Invoke-TidyNotesTidy).Status | Should -Be 'Empty'
            Add-TestEntry "## One`n`nthe very same text"
            $null = Invoke-TidyNotesTidy
            Should -Invoke Update-TidyNotesIndex -ModuleName TidyNotes -Times 1 -Exactly       # the first real filing only
            Add-TestEntry "## Again`n`nthe very same text"
            Set-TestDecision @{ target = 'Ollama'; newName = ''; description = ''; tags = @() }
            $r = Invoke-TidyNotesTidy
            $r.Duplicates | Should -Be 1
            Should -Invoke Update-TidyNotesIndex -ModuleName TidyNotes -Times 1 -Exactly       # a duplicate changed nothing
        }

        It 'does not touch the index with -WhatIf' {
            New-IndexFile
            Add-TestEntry "## One`n`nsomething worth keeping"
            $null = Invoke-TidyNotesTidy -WhatIf
            Should -Invoke Update-TidyNotesIndex -ModuleName TidyNotes -Times 0
        }

        It 'never fails the tidy because the index could not be updated' {
            New-IndexFile
            Mock Update-TidyNotesIndex -ModuleName TidyNotes { throw 'embedding model is not installed' }
            Add-TestEntry "## One`n`nsomething worth keeping"
            $r = Invoke-TidyNotesTidy
            $r.Status    | Should -Be 'Done'
            $r.Processed | Should -Be 1
            $r.Failed.Count | Should -Be 0
            $r.IndexUpdated | Should -BeFalse
            (Get-Content $script:inbox -Raw) | Should -Not -Match 'tn:begin'      # the entry was filed and removed as usual
        }
    }

    Context 'the description of a new note' {

        It 'is written from the new entry alone, never seeing the other notes' {
            Set-Content (Join-Path $env:TIDYNOTES_DIR 'WSL.md') "---`ntags: [wsl]`n---`n# WSL`n`n> Windows Subsystem for Linux: distros and networking.`n" -NoNewline
            Set-TestDecision @{ fit = 'no'; target = 'NEW'; newName = 'Windows Taskbar'; description = 'Hiding the search box within the Windows Subsystem for Linux.'; tags = @() }
            Add-TestEntry "## Hiding the search box`n`nSettings > Personalization > Taskbar > Search > Hidden."
            $null = Invoke-TidyNotesTidy

            Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
                $System -like 'You write a one-sentence description*' -and $Prompt -like '*Windows Taskbar*' -and
                "$System $Prompt" -notmatch 'WSL|Subsystem' }
            $t = Get-Content (Join-Path $env:TIDYNOTES_DIR 'Windows Taskbar.md') -Raw
            $t | Should -Match '> Running local models\.'
            $t | Should -Not -Match 'Subsystem'       # the contaminated one from the filing answer is not used
        }

        It 'falls back to the heading when the model cannot write one, and still creates the note' {
            Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $System -like 'You write a one-sentence description*' } { throw 'no answer' }
            Add-TestEntry "## Hiding the search box`n`nSettings > Personalization > Taskbar > Search > Hidden."
            $r = Invoke-TidyNotesTidy
            $r.Processed | Should -Be 1
            (Get-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') -Raw) | Should -Match '> Hiding the search box\.'
        }

        It 'is not requested when appending to an existing note, or with -WhatIf' {
            Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "# Git`n" -NoNewline
            Set-TestDecision @{ fit = 'clearly'; target = 'Git'; newName = ''; description = ''; tags = @() }
            Add-TestEntry "## Rebase`n`nUse git rebase to tidy history."
            $null = Invoke-TidyNotesTidy
            Set-TestDecision @{ target = 'NEW'; newName = 'Something'; description = ''; tags = @() }
            Add-TestEntry "## Another`n`nsome other text entirely"
            $null = Invoke-TidyNotesTidy -WhatIf
            Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 0 -ParameterFilter { $System -like 'You write a one-sentence description*' }
        }
    }

    It 'keeps an entry captured while tidy was running' {
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes -ParameterFilter { $Schema } {
            # Simulates the hotkey firing in the middle of a tidy run.
            InModuleScope TidyNotes { Add-TidyNotesInboxEntry -Path (Join-Path $env:TIDYNOTES_DIR 'inbox.md') -Status distilled -Content "## Late`n`ncaptured during tidy" }
            $global:TnTestDecision
        }
        Add-TestEntry "## Early`n`nfiled by this run"
        $r = Invoke-TidyNotesTidy
        $r.Failed.Count | Should -Be 0 -Because "failures: $($r.Failed.Reason -join '; ')"
        $inbox = Get-Content $script:inbox -Raw
        $inbox | Should -Match 'captured during tidy'
        $inbox | Should -Not -Match 'filed by this run'
    }

}

Describe 'Tidy with the live model (runs only when gemma3:4b is available)' {

    BeforeEach {
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $script:inbox = Join-Path $env:TIDYNOTES_DIR 'inbox.md'
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'files snippets into the right existing notes and creates a sensible new one' -Skip:(-not $script:liveOllama) {
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') "---`ntags: [git, github]`n---`n# Git`n`n> Git and GitHub how-to: setup, branches, pull requests.`n" -NoNewline
        Set-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') "---`ntags: [ai, ollama]`n---`n# Ollama`n`n> Running local language models with Ollama.`n" -NoNewline

        Add-TestEntry "## Feature branch workflow`n`n- ``git switch -c feature/x```n- ``git push -u origin feature/x```n- ``gh pr create --fill``"
        Add-TestEntry "## Pulling a model`n`nRun ``ollama pull gemma3:4b`` from Windows PowerShell, then ``ollama list`` to verify."
        Add-TestEntry "## Disabling the Windows taskbar search box`n`nSettings > Personalization > Taskbar > Search > Hidden."

        $r = Invoke-TidyNotesTidy
        Write-Host ($r | Format-List | Out-String)
        Get-ChildItem $env:TIDYNOTES_DIR -Filter '*.md' | ForEach-Object { Write-Host "=== $($_.Name)"; Write-Host (Get-Content $_.FullName -Raw) }

        $r.Failed.Count | Should -Be 0
        $r.Processed    | Should -Be 3
        (Get-Content (Join-Path $env:TIDYNOTES_DIR 'Git.md') -Raw)    | Should -Match 'Feature branch workflow'
        (Get-Content (Join-Path $env:TIDYNOTES_DIR 'Ollama.md') -Raw) | Should -Match 'Pulling a model'
        @($r.Created).Count | Should -Be 1       # the taskbar snippet fits neither existing note
        (Get-Content $script:inbox -Raw) | Should -Not -Match 'tn:begin'
    }
}
