#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
}

Describe 'Editing one section' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        Set-TidyNotesConfig -Name Editor -Value 'pwsh'

        $script:path = Join-Path $env:TIDYNOTES_DIR 'Git.md'
        $script:original = "---`ntags: [git]`n---`n# Git`n`n> How-to.`n`n---`n`n## Branches`n`nUse git switch.`n`n---`n`n## Undo a commit`n`ngit reset`n`n---`n`n## Remotes`n`ngit remote -v`n"
        [IO.File]::WriteAllText($script:path, $script:original)

        # What the "editor" does to the draft, and what the user answers to each question.
        $script:edit    = { param($draft) }
        $script:answers = [System.Collections.Generic.Queue[string]]::new()
        $script:draft   = $null
        $script:opened  = $null
        Mock Start-TidyNotesEditor -ModuleName TidyNotes {
            $script:draft  = $Path
            $script:opened = [IO.File]::ReadAllText($Path)
            & $script:edit $Path
        }
        Mock Read-TidyNotesAnswer -ModuleName TidyNotes { if ($script:answers.Count) { $script:answers.Dequeue() } else { '' } }

        function Set-Draft { param([string]$Text)
            $script:text = $Text
            $script:edit = { param($draft) [IO.File]::WriteAllText($draft, $script:text) }
        }
        function Get-Note { [IO.File]::ReadAllText($script:path) }
    }

    AfterEach {
        if ($script:draft) { Remove-Item -LiteralPath $script:draft -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        $env:TIDYNOTES_CONFIG = $null; $env:TIDYNOTES_DIR = $null
    }

    It 'opens only that section and puts the edit back' {
        Set-Draft "## Undo a commit`r`n`r`ngit reset --soft HEAD~1`r`n"
        editnote git -s 'undo' 6>$null
        $script:opened.TrimEnd() | Should -Be "## Undo a commit`n`ngit reset"
        Get-Note | Should -BeExactly $script:original.Replace("git reset`n", "git reset --soft HEAD~1`n")
        Test-Path $script:draft | Should -BeFalse
    }

    It 'keeps Windows line endings' {
        [IO.File]::WriteAllText($script:path, $script:original.Replace("`n", "`r`n"))
        Set-Draft "## Remotes`n`ngit fetch`n"
        editnote git -s remotes 6>$null
        Get-Note | Should -BeExactly $script:original.Replace('git remote -v', 'git fetch').Replace("`n", "`r`n")
    }

    It 'changes nothing when the draft is not changed, after asking twice' {
        editnote git -s branches 6>$null
        Get-Note | Should -BeExactly $script:original
        Should -Invoke Read-TidyNotesAnswer -ModuleName TidyNotes -Times 2 -Exactly
        Test-Path $script:draft | Should -BeFalse
    }

    It 'adds a missing section at the end' {
        Set-Draft "## Tags`n`ngit tag v1`n"
        editnote git -s Tags 6>$null
        Get-Note | Should -BeExactly ($script:original + "`n---`n`n## Tags`n`ngit tag v1`n")
    }

    It 'does not add a heading with nothing under it' {
        Set-Draft "## Taggs`n"
        $script:answers.Enqueue(''); 
        editnote git -s Tags 6>$null
        Get-Note | Should -BeExactly $script:original
    }

    It 'deletes a section only after a yes' {
        Set-Draft ''
        $script:answers.Enqueue(''); $script:answers.Enqueue('n')
        editnote git -s undo 6>$null
        Get-Note | Should -BeExactly $script:original

        $script:answers.Enqueue(''); $script:answers.Enqueue('y')
        editnote git -s undo 6>$null
        Get-Note | Should -BeExactly $script:original.Replace("## Undo a commit`n`ngit reset`n`n---`n`n", '')
    }

    It 'removes the separator when the last section is deleted' {
        Set-Draft ''
        $script:answers.Enqueue(''); $script:answers.Enqueue('y')
        editnote git -s remotes 6>$null
        Get-Note | Should -BeExactly $script:original.Replace("`n---`n`n## Remotes`n`ngit remote -v`n", '')
    }

    It 'keeps the rule before the next section when a subsection is deleted' {
        $text = "# A`n`n## One`n`ntext`n`n### Sub`n`nmore`n`n---`n`n## Two`n`nend`n"
        [IO.File]::WriteAllText($script:path, $text)
        Set-Draft ''
        $script:answers.Enqueue(''); $script:answers.Enqueue('y')
        editnote git -s sub 6>$null
        Get-Note | Should -BeExactly "# A`n`n## One`n`ntext`n`n---`n`n## Two`n`nend`n"
    }

    It 'keeps what tidy appended while the draft was open' {
        $script:edit = { param($draft)
            [IO.File]::AppendAllText($script:path, "`n---`n`n## New from tidy`n`nhello`n")
            [IO.File]::WriteAllText($draft, "## Remotes`n`ngit fetch`n")
        }
        editnote git -s remotes 6>$null
        Get-Note | Should -BeExactly ($script:original.Replace('git remote -v', 'git fetch') + "`n---`n`n## New from tidy`n`nhello`n")
    }

    It 'does not overwrite a section that changed, and keeps the draft' {
        $script:edit = { param($draft)
            [IO.File]::WriteAllText($script:path, $script:original.Replace('git reset', 'changed elsewhere'))
            [IO.File]::WriteAllText($draft, "## Undo a commit`n`nmine`n")
        }
        $out = editnote git -s undo 6>&1 | Out-String
        $out | Should -Match 'nothing was overwritten'
        Get-Note | Should -Match 'changed elsewhere'
        Get-Note | Should -Not -Match 'mine'
        [IO.File]::ReadAllText($script:draft) | Should -Match 'mine'
    }

    It 'asks before saving a draft that lost its heading' {
        Set-Draft "just text`n"
        $script:answers.Enqueue(''); $script:answers.Enqueue('n')
        editnote git -s undo 6>$null
        Get-Note | Should -BeExactly $script:original
        Test-Path $script:draft | Should -BeTrue
    }

    It 'asks which section when several match' {
        [IO.File]::WriteAllText($script:path, "# A`n`n## Note one`n`na`n`n## Note two`n`nb`n")
        Set-Draft "## Note two`n`nchanged`n"
        $script:answers.Enqueue('2')
        editnote git -s note 6>$null
        Get-Note | Should -BeExactly "# A`n`n## Note one`n`na`n`n## Note two`n`nchanged`n"
    }
}
