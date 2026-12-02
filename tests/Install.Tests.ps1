#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
    $script:manifest = (Resolve-Path (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1')).Path

    function Set-Block {
        param($Path, $Module = 'C:\Repo\src\TidyNotes\TidyNotes.psd1')
        InModuleScope TidyNotes -Parameters @{ p = $Path; m = $Module } { Set-TidyNotesProfileBlock -ProfilePath $p -ModulePath $m }
    }

    function Invoke-Install {
        param([hashtable]$Extra = @{})
        $installArgs = @{ NotesDir = $script:notes; ProfilePath = $script:prof; StartupDir = $script:startup; Yes = $true }
        foreach ($key in $Extra.Keys) { $installArgs[$key] = $Extra[$key] }   # overrides win
        Install-TidyNotes @installArgs 6>$null
    }
}

Describe 'Profile block' {

    BeforeEach {
        $script:dir = Join-Path ([IO.Path]::GetTempPath()) "tn-profile-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:dir | Out-Null
        $script:profilePath = Join-Path $script:dir 'profile.ps1'
    }
    AfterEach { Remove-Item $script:dir -Recurse -Force -ErrorAction SilentlyContinue }


    It 'creates the profile with the block when there is none' {
        Set-Block $script:profilePath | Should -Be 'Added'
        $t = Get-Content $script:profilePath -Raw
        $t | Should -Match '# >>> TidyNotes >>>'
        $t | Should -Match "Import-Module 'C:\\Repo\\src\\TidyNotes\\TidyNotes.psd1'"
    }

    It 'keeps the existing profile content and makes a one-time backup' {
        Set-Content $script:profilePath "Set-Alias vi nvim`nfunction hello { 'hi' }`n" -NoNewline
        Set-Block $script:profilePath | Should -Be 'Added'
        $t = Get-Content $script:profilePath -Raw
        $t | Should -Match 'Set-Alias vi nvim'
        $t | Should -Match "function hello"
        Test-Path "$($script:profilePath).bak-tidynotes" | Should -BeTrue
        (Get-Content "$($script:profilePath).bak-tidynotes" -Raw) | Should -Not -Match 'TidyNotes'
    }

    It 'is idempotent: a second run changes nothing and adds no second block' {
        $null = Set-Block $script:profilePath
        Set-Block $script:profilePath | Should -Be 'Unchanged'
        ([regex]::Matches((Get-Content $script:profilePath -Raw), '# >>> TidyNotes >>>')).Count | Should -Be 1
    }

    It 'corrects the path when the repository has moved' {
        $null = Set-Block $script:profilePath 'C:\Old\TidyNotes.psd1'
        Set-Block $script:profilePath 'D:\New\TidyNotes.psd1' | Should -Be 'Updated'
        $t = Get-Content $script:profilePath -Raw
        $t | Should -Match 'D:\\New'
        $t | Should -Not -Match 'C:\\Old'
    }

    It 'leaves a profile alone that already imports TidyNotes by hand' {
        Set-Content $script:profilePath "Import-Module D:\IT\TidyNotes\src\TidyNotes\TidyNotes.psd1`n" -NoNewline
        $before = Get-Content $script:profilePath -Raw
        Set-Block $script:profilePath | Should -Be 'ExternalImport'
        (Get-Content $script:profilePath -Raw) | Should -Be $before
    }

    It 'keeps Windows line endings' {
        [IO.File]::WriteAllText($script:profilePath, "a`r`nb`r`n")
        $null = Set-Block $script:profilePath
        $t = [IO.File]::ReadAllText($script:profilePath)
        ([regex]::Matches($t, "(?<!`r)`n")).Count | Should -Be 0
    }

    It 'removes only its own block' {
        Set-Content $script:profilePath "Set-Alias vi nvim`nfunction hello { 'hi' }`n" -NoNewline
        $null = Set-Block $script:profilePath
        InModuleScope TidyNotes -Parameters @{ p = $script:profilePath } { Remove-TidyNotesProfileBlock -ProfilePath $p } | Should -BeTrue
        $t = Get-Content $script:profilePath -Raw
        $t | Should -Not -Match 'TidyNotes'
        $t | Should -Match 'Set-Alias vi nvim'
        $t | Should -Match 'function hello'
    }

    It 'reports false when there is no block to remove' {
        InModuleScope TidyNotes -Parameters @{ p = $script:profilePath } { Remove-TidyNotesProfileBlock -ProfilePath $p } | Should -BeFalse
    }
}

Describe 'Startup shortcut' {
    It 'creates a real shortcut with its target and arguments' {
        $lnk = Join-Path ([IO.Path]::GetTempPath()) "tn-$([guid]::NewGuid()).lnk"
        try {
            InModuleScope TidyNotes -Parameters @{ p = $lnk } {
                New-TidyNotesShortcut -Path $p -Target "$env:windir\System32\notepad.exe" -Arguments '"C:\x y\a.ahk"' -Description 'test'
            }
            Test-Path $lnk | Should -BeTrue
            $link = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
            $link.TargetPath | Should -Match 'notepad.exe'
            $link.Arguments  | Should -Be '"C:\x y\a.ahk"'
        }
        finally { Remove-Item $lnk -Force -ErrorAction SilentlyContinue }
    }
}

Describe 'Install-TidyNotes' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-install-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        Remove-Item Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
        $script:notes   = Join-Path $script:tmp 'MyNotes'
        $script:prof    = Join-Path $script:tmp 'profile.ps1'
        $script:startup = Join-Path $script:tmp 'Startup'
        New-Item -ItemType Directory $script:startup | Out-Null

        # Fake "machine state", shared with the mocks through globals (mock bodies run in another scope).
        $global:TnDeps    = @()            # names of dependencies that are installed
        $global:TnInstall = @()            # winget ids that were installed
        $global:TnPulled  = @()            # models that were pulled
        $global:TnMissing = @('gemma3:4b') # models Ollama does not have yet
        $global:TnStarted = 0              # times the hotkeys were started
        $global:TnHave    = @()            # models Ollama already has (besides the missing ones above)

        Mock Test-TidyNotesDependency -ModuleName TidyNotes { if ($global:TnDeps -contains $Name) { "C:\fake\$Name.exe" } }
        Mock Install-TidyNotesDependency -ModuleName TidyNotes {
            $map = @{ 'Ollama.Ollama' = 'Ollama'; 'AutoHotkey.AutoHotkey' = 'AutoHotkey'; 'charmbracelet.glow' = 'glow'; 'Neovim.Neovim' = 'Neovim' }
            $global:TnInstall += $Id; $global:TnDeps += $map[$Id]
        }
        Mock Install-TidyNotesBurntToast -ModuleName TidyNotes { $global:TnDeps += 'BurntToast'; $global:TnInstall += 'BurntToast' }
        Mock Update-TidyNotesSessionPath -ModuleName TidyNotes {}
        Mock Wait-TidyNotesOllama -ModuleName TidyNotes { $true }
        Mock Start-TidyNotesOllamaServer -ModuleName TidyNotes {}
        Mock Test-TidyNotesOllama -ModuleName TidyNotes {
            $missing = @($global:TnMissing | Where-Object { $_ -notin $global:TnPulled })
            [pscustomobject]@{ Ready = ($missing.Count -eq 0); Reachable = $true; Missing = $missing; Message = 'x' }
        }
        Mock Invoke-OllamaCli -ModuleName TidyNotes { $global:TnPulled += $Arguments[1]; $global:TnHave += $Arguments[1]; 0 }
        Mock Get-TidyNotesInstalledModel -ModuleName TidyNotes { @($global:TnHave | ForEach-Object { [pscustomobject]@{ Name = $_; SizeGB = 0.3 } }) }
        Mock Start-TidyNotesHotkeys -ModuleName TidyNotes { $global:TnStarted++ }
        Mock New-TidyNotesShortcut -ModuleName TidyNotes { Set-Content $Path 'fake shortcut' }
        Mock Get-TidyNotesGpuMemoryMB -ModuleName TidyNotes { $null }
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG -ErrorAction SilentlyContinue
        Remove-Variable TnDeps, TnInstall, TnPulled, TnMissing, TnStarted, TnHave -Scope Global -ErrorAction SilentlyContinue
    }


    It 'sets up a clean machine from nothing' {
        $r = Invoke-Install

        $r.Status | Should -Not -Contain 'Failed'
        $global:TnInstall | Should -Contain 'Ollama.Ollama'
        $global:TnInstall | Should -Contain 'AutoHotkey.AutoHotkey'
        $global:TnInstall | Should -Contain 'charmbracelet.glow'
        $global:TnInstall | Should -Contain 'BurntToast'
        $global:TnPulled  | Should -Be @('gemma3:4b', 'nomic-embed-text')     # the chat model and the embedding model

        Test-Path (Join-Path $script:notes 'inbox.md') | Should -BeTrue
        (Get-Content (Join-Path $script:notes '.gitignore') -Raw) | Should -Match '(?s)\.backup/.*inbox\.md'
        (Get-Content (Join-Path $script:notes '.gitattributes') -Raw) | Should -Match 'eol=lf'
        (Get-TidyNotesConfig).NotesDir | Should -Be $script:notes

        (Get-Content $script:prof -Raw) | Should -Match "Import-Module '.*TidyNotes\.psd1'"
        Test-Path (Join-Path $script:startup 'TidyNotes.lnk') | Should -BeTrue
        $global:TnStarted | Should -Be 1
    }

    It 'is idempotent: a second run installs and pulls nothing and adds no duplicate profile block' {
        $null = Invoke-Install
        $global:TnInstall = @(); $global:TnPulled = @()
        $global:TnMissing = @()      # the model is installed now, as it would be on a real machine
        $before = Get-Content $script:prof -Raw

        $r = Invoke-Install
        $r.Status | Should -Not -Contain 'Failed'
        $global:TnInstall | Should -BeNullOrEmpty
        $global:TnPulled  | Should -BeNullOrEmpty
        (Get-Content $script:prof -Raw) | Should -Be $before
    }

    It 'does not install what is already there' {
        $global:TnDeps = @('Ollama', 'AutoHotkey', 'glow', 'BurntToast')
        $null = Invoke-Install
        $global:TnInstall | Should -BeNullOrEmpty
    }

    It 'changes nothing with -WhatIf' {
        $null = Invoke-Install @{ WhatIf = $true }
        Test-Path $script:notes | Should -BeFalse
        Test-Path $script:prof  | Should -BeFalse
        @(Get-ChildItem $script:startup).Count | Should -Be 0
        Test-Path $env:TIDYNOTES_CONFIG | Should -BeFalse
        $global:TnInstall | Should -BeNullOrEmpty
        $global:TnPulled  | Should -BeNullOrEmpty
    }

    It 'keeps the current notes folder when run with -Yes and no -NotesDir' {
        Set-TidyNotesConfig -Name NotesDir -Value $script:notes
        $r = Install-TidyNotes -Yes -ProfilePath $script:prof -StartupDir $script:startup -SkipDependencies -SkipModels -SkipHotkeys 6>$null
        ($r | Where-Object Step -eq 'Notes folder').Detail | Should -Be $script:notes
    }

    It 'never overwrites an existing .gitignore in the notes folder' {
        New-Item -ItemType Directory $script:notes | Out-Null
        Set-Content (Join-Path $script:notes '.gitignore') 'my own rules' -NoNewline
        $null = Invoke-Install
        (Get-Content (Join-Path $script:notes '.gitignore') -Raw) | Should -Be 'my own rules'
    }

    It 'honors the skip switches' {
        $null = Invoke-Install @{ SkipDependencies = $true; SkipModels = $true; SkipHotkeys = $true; SkipProfile = $true }
        $global:TnInstall | Should -BeNullOrEmpty
        $global:TnPulled  | Should -BeNullOrEmpty
        Test-Path $script:prof | Should -BeFalse
        @(Get-ChildItem $script:startup).Count | Should -Be 0
        Test-Path (Join-Path $script:notes 'inbox.md') | Should -BeTrue
    }

    It 'saves the model choices' {
        $null = Invoke-Install @{ CaptureModel = 'small:1b'; TidyModel = 'big:27b'; SkipModels = $true }
        $c = Get-TidyNotesConfig
        $c.CaptureModel | Should -Be 'small:1b'
        $c.TidyModel    | Should -Be 'big:27b'
    }

    It 'only installs Neovim when asked' {
        $null = Invoke-Install
        $global:TnInstall | Should -Not -Contain 'Neovim.Neovim'
        $null = Invoke-Install @{ InstallNeovim = $true }
        $global:TnInstall | Should -Contain 'Neovim.Neovim'
    }

    It 'does not look for AutoHotkey when hotkeys are skipped' {
        $null = Invoke-Install @{ SkipHotkeys = $true }
        $global:TnInstall | Should -Not -Contain 'AutoHotkey.AutoHotkey'
    }

    It 'reports a drive that does not exist instead of failing halfway' {
        $letter = [char[]]'ZYXWVUTSRQPONM' | Where-Object { -not (Test-Path "${_}:\") } | Select-Object -First 1
        $r = Invoke-Install @{ NotesDir = "${letter}:\Notes" }
        ($r | Where-Object Step -eq 'Notes folder').Status | Should -Be 'Failed'
        Test-Path $script:prof | Should -BeFalse
    }

    It 'reports a failed install and carries on with the other steps' {
        Mock Install-TidyNotesDependency -ModuleName TidyNotes {
            if ($Id -eq 'Ollama.Ollama') { throw 'winget exploded' }
            $global:TnInstall += $Id
        }
        $r = Invoke-Install
        ($r | Where-Object Step -eq 'Ollama').Status | Should -Be 'Failed'
        ($r | Where-Object Step -eq 'Ollama').Detail | Should -Match 'winget exploded'
        ($r | Where-Object Step -eq 'Models').Status | Should -Be 'Failed'
        Test-Path (Join-Path $script:notes 'inbox.md') | Should -BeTrue
        Test-Path $script:prof | Should -BeTrue
    }

    It 'does not pull the embedding model again when Ollama already has it' {
        $global:TnHave = @('nomic-embed-text:latest')
        $r = Invoke-Install
        $global:TnPulled | Should -Be @('gemma3:4b')
        ($r | Where-Object Step -eq 'Model nomic-embed-text').Detail | Should -Match 'found'
    }

    It 'treats a failed embedding pull as a warning, not a failure, because search by meaning is optional' {
        Mock Invoke-OllamaCli -ModuleName TidyNotes { if ($Arguments[1] -eq 'nomic-embed-text') { 1 } else { $global:TnPulled += $Arguments[1]; 0 } }
        $r = Invoke-Install
        $row = $r | Where-Object Step -eq 'Model nomic-embed-text'
        $row.Status | Should -Be 'Warning'
        $row.Detail | Should -Match 'notes -s'
        ($r | Where-Object Step -eq 'Models').Status | Should -Be 'OK'          # the essential models are fine
        Test-Path $script:prof | Should -BeTrue                                  # and the install carried on
    }

    It 'saves and pulls a chosen embedding model' {
        $null = Invoke-Install @{ EmbeddingModel = 'embeddinggemma' }
        (Get-TidyNotesConfig).EmbeddingModel | Should -Be 'embeddinggemma'
        $global:TnPulled | Should -Contain 'embeddinggemma'
    }

    It 'does not pull the embedding model when models are skipped' {
        $null = Invoke-Install @{ SkipModels = $true }
        $global:TnPulled | Should -BeNullOrEmpty
    }

    It 'reports a failed model pull' {
        Mock Invoke-OllamaCli -ModuleName TidyNotes { 1 }
        $r = Invoke-Install
        ($r | Where-Object Step -eq 'Model gemma3:4b').Status | Should -Be 'Failed'
    }

    It 'starts the Ollama server itself when it is not running' {
        $script:calls = 0
        Mock Wait-TidyNotesOllama -ModuleName TidyNotes { $global:TnWaits++; ($global:TnWaits -gt 1) }
        $global:TnWaits = 0
        $null = Invoke-Install
        Should -Invoke Start-TidyNotesOllamaServer -ModuleName TidyNotes -Times 1 -Exactly
        Remove-Variable TnWaits -Scope Global -ErrorAction SilentlyContinue
    }
}

Describe 'Uninstall-TidyNotes' {

    BeforeEach {
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-uninstall-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $script:prof = Join-Path $script:tmp 'profile.ps1'
        $script:startup = Join-Path $script:tmp 'Startup'
        New-Item -ItemType Directory $script:startup | Out-Null
        Set-Content $script:prof "Set-Alias vi nvim`n" -NoNewline
        InModuleScope TidyNotes -Parameters @{ p = $script:prof; m = $script:manifest } { Set-TidyNotesProfileBlock -ProfilePath $p -ModulePath $m } | Out-Null
        Set-Content (Join-Path $script:startup 'TidyNotes.lnk') 'x'
    }
    AfterEach { Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue }

    It 'removes the block and the shortcut but keeps the rest of the profile' {
        Uninstall-TidyNotes -ProfilePath $script:prof -StartupDir $script:startup 6>$null
        $t = Get-Content $script:prof -Raw
        $t | Should -Not -Match 'TidyNotes'
        $t | Should -Match 'Set-Alias vi nvim'
        Test-Path (Join-Path $script:startup 'TidyNotes.lnk') | Should -BeFalse
    }

    It 'changes nothing with -WhatIf' {
        Uninstall-TidyNotes -ProfilePath $script:prof -StartupDir $script:startup -WhatIf 6>$null
        (Get-Content $script:prof -Raw) | Should -Match '# >>> TidyNotes >>>'
        Test-Path (Join-Path $script:startup 'TidyNotes.lnk') | Should -BeTrue
    }
}
