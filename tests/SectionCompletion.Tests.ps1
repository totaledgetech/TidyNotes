#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force

    function Complete { param([string]$Line)
        @([System.Management.Automation.CommandCompletion]::CompleteInput($Line, $Line.Length, $null).CompletionMatches.CompletionText)
    }
}

Describe 'Tab completion of section names' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $n = $env:TIDYNOTES_DIR
        [IO.File]::WriteAllText("$n\Git.md", "# Git`n`n## Branches`n`n``````bash`n## not a heading`n```````n`n## Undo a commit`n`n### It's (very) `$odd`n`n## Remotes`n`n## Remotes`n")
        [IO.File]::WriteAllText("$n\WSL 2.md", "# WSL 2`n`n## Export`n")
    }

    AfterEach {
        Remove-Item -LiteralPath $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        $env:TIDYNOTES_CONFIG = $null; $env:TIDYNOTES_DIR = $null
    }

    It 'lists the sections in note order, once each, without the title or code' {
        Complete 'editnote git -s ' | Should -Be 'Branches', "'Undo a commit'", "'It''s (very) `$odd'", 'Remotes'
    }

    It 'matches the start of a name, ignoring case' {
        Complete 'editnote git -s bra' | Should -Be 'Branches'
    }

    It 'matches inside a name when none start with the word' {
        Complete 'editnote git -s commit' | Should -Be "'Undo a commit'"
    }

    It 'works after an opening quote' {
        Complete "editnote git -s 'Undo" | Should -Be "'Undo a commit'"
    }

    It 'quotes so that the name arrives unchanged' {
        $text = @(Complete 'editnote git -s it')[0]
        Invoke-Expression $text | Should -BeExactly "It's (very) `$odd"
    }

    It 'works with -Section and with Edit-TidyNotesNote' {
        Complete 'editnote git -Section rem' | Should -Be 'Remotes'
        Complete 'Edit-TidyNotesNote git -s rem' | Should -Be 'Remotes'
    }

    It 'works with a note name of several words, quoted or not' {
        Complete "editnote 'WSL 2' -s " | Should -Be 'Export'
        Complete 'editnote wsl 2 -s ' | Should -Be 'Export'
    }

    It 'offers no section for an unknown note' {
        Complete 'editnote nope -s zzz' | Should -BeNullOrEmpty
    }
}
