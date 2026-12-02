#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1'
    Import-Module $modulePath -Force
}

Describe 'TidyNotes config' {

    BeforeEach {
        # Treat any error (even a non-terminating one) as a test failure.
        $ErrorActionPreference = 'Stop'

        # Isolate every test: temp config file, no env overrides.
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        Remove-Item Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'returns defaults when there is no config file' {
        $c = Get-TidyNotesConfig
        $c.CaptureModel | Should -Be 'gemma3:4b'
        $c.OllamaUrl    | Should -Be 'http://localhost:11434'
    }

    It 'does not hardcode a drive letter in the default notes folder' {
        (Get-TidyNotesConfig).NotesDir | Should -Not -Match '^D:\\IT'
    }

    It 'saves a setting and reads it back' {
        Set-TidyNotesConfig -Name NotesDir -Value 'X:\MyNotes'
        (Get-TidyNotesConfig).NotesDir | Should -Be 'X:\MyNotes'
    }

    It 'keeps other settings when saving one' {
        Set-TidyNotesConfig -Name NotesDir -Value 'X:\MyNotes'
        Set-TidyNotesConfig -Name TidyModel -Value 'big:model'
        $c = Get-TidyNotesConfig
        $c.NotesDir  | Should -Be 'X:\MyNotes'
        $c.TidyModel | Should -Be 'big:model'
    }

    It 'lets TIDYNOTES_DIR override the saved NotesDir' {
        Set-TidyNotesConfig -Name NotesDir -Value 'X:\MyNotes'
        $env:TIDYNOTES_DIR = 'Y:\Other'
        (Get-TidyNotesConfig).NotesDir | Should -Be 'Y:\Other'
    }

    It 'derives the inbox path from the notes folder' {
        Set-TidyNotesConfig -Name NotesDir -Value 'X:\MyNotes'
        (Get-TidyNotesConfig).InboxPath | Should -Be 'X:\MyNotes\inbox.md'
    }

    It 'defaults thinking to auto for both stages and only accepts auto or off' {
        $c = Get-TidyNotesConfig
        $c.CaptureThinking | Should -Be 'auto'
        $c.TidyThinking    | Should -Be 'auto'
        Set-TidyNotesConfig -Name CaptureThinking -Value off
        (Get-TidyNotesConfig).CaptureThinking | Should -Be 'off'
        { Set-TidyNotesConfig -Name TidyThinking -Value maybe } | Should -Throw "*must be 'auto' or 'off'*"
    }

    It 'rejects unknown setting names' {
        { Set-TidyNotesConfig -Name Bogus -Value 'x' } | Should -Throw '*Unknown setting*'
    }

    It 'creates the notes folder and inbox, and leaves existing ones alone' {
        $notes = Join-Path $script:tmp 'Notes'
        Set-TidyNotesConfig -Name NotesDir -Value $notes
        $null = Initialize-TidyNotes
        Test-Path (Join-Path $notes 'inbox.md') | Should -BeTrue

        Set-Content (Join-Path $notes 'inbox.md') 'keep me'
        $null = Initialize-TidyNotes
        Get-Content (Join-Path $notes 'inbox.md') -Raw | Should -Match 'keep me'
    }
}
