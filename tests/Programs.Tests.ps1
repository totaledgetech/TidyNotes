#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
}

Describe 'Finding a program installed after the window opened' {

    BeforeEach {
        $script:oldPath = $env:Path
        $global:TnDir = Join-Path ([IO.Path]::GetTempPath()) "tn-path-$([guid]::NewGuid())"
        New-Item -ItemType Directory $global:TnDir | Out-Null
        Set-Content (Join-Path $global:TnDir 'tnfakeprog.cmd') '@echo off'
        Mock Get-TidyNotesRegisteredPath -ModuleName TidyNotes { $global:TnDir }
    }
    AfterEach {
        $env:Path = $script:oldPath
        Remove-Item $global:TnDir -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Variable TnDir -Scope Global -ErrorAction SilentlyContinue
    }

    It 'finds it from the registered PATH and keeps what was already there' {
        $found = InModuleScope TidyNotes { Find-TidyNotesProgram -Name tnfakeprog }
        $found.Source | Should -Be (Join-Path $global:TnDir 'tnfakeprog.cmd')
        $env:Path | Should -BeLike "$($script:oldPath.TrimEnd(';'));*"
    }

    It 'returns nothing for a program that really is not installed' {
        InModuleScope TidyNotes { Find-TidyNotesProgram -Name tn-no-such-program } | Should -BeNullOrEmpty
    }
}

Describe 'Choosing an editor' {

    It 'uses edit when there is no configured editor and no notepad' {
        Mock Get-TidyNotesConfig -ModuleName TidyNotes { [pscustomobject]@{ Editor = 'nvim' } }
        Mock Find-TidyNotesProgram -ModuleName TidyNotes { if ($Name -eq 'edit') { [pscustomobject]@{ Source = 'C:\Windows\system32\edit.exe' } } }
        $old = $env:EDITOR; $env:EDITOR = $null
        try { InModuleScope TidyNotes { Resolve-TidyNotesEditor } | Should -Be 'C:\Windows\system32\edit.exe' }
        finally { $env:EDITOR = $old }
    }

    It 'opens edit at a line' {
        InModuleScope TidyNotes { Get-TidyNotesEditorArgument -Editor 'C:\Windows\system32\edit.exe' -Path 'C:\n\a.md' -Line 12 } | Should -Be 'C:\n\a.md:12'
    }
}
