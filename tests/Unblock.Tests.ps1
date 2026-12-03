#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'A ZIP download' {

    BeforeAll {
        # A copy of the program, marked as downloaded the way Windows marks files from a ZIP.
        $script:copy = Join-Path ([IO.Path]::GetTempPath()) "tn-zip-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:copy | Out-Null
        $repo = Split-Path $PSScriptRoot -Parent
        Copy-Item (Join-Path $repo 'src'), (Join-Path $repo 'hotkeys'), (Join-Path $repo 'install.ps1') -Destination $script:copy -Recurse
        $script:module = Join-Path $script:copy 'src\TidyNotes\TidyNotes.psd1'

        function Set-Mark { Get-ChildItem $script:copy -Recurse -File | ForEach-Object { Set-Content -LiteralPath $_.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" } }
        function Test-Loads { pwsh -NoProfile -ExecutionPolicy RemoteSigned -Command "try { Import-Module '$script:module' -ErrorAction Stop; 'loaded' } catch { 'refused' }" }
        function Invoke-CopyInstaller {
            pwsh -NoProfile -ExecutionPolicy Bypass -Command @"
`$env:TIDYNOTES_CONFIG = '$script:copy\config.json'
Import-Module '$script:module'
`$r = Install-TidyNotes -Yes -NotesDir '$script:copy\Notes' -SkipDependencies -SkipModels -SkipHotkeys -ProfilePath '$script:copy\profile.ps1' 6>`$null
`$r | Where-Object Step -eq 'Downloaded files' | ForEach-Object { `$_.Status }
"@
        }
    }
    AfterAll { Remove-Item $script:copy -Recurse -Force -ErrorAction SilentlyContinue }

    It 'is refused by PowerShell 7 until the installer unblocks it' {
        Set-Mark
        Test-Loads | Should -Be 'refused'
        Invoke-CopyInstaller | Should -Be 'OK'
        Test-Loads | Should -Be 'loaded'
    }

    It 'says nothing when no file is marked' {
        Invoke-CopyInstaller | Should -BeNullOrEmpty
    }
}
