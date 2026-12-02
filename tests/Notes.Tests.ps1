#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force

    function Remove-Ansi { param([string]$Text) $Text -replace "\e\[[0-9;]*m", '' }
}

Describe 'Finding, searching and showing notes' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tidynotes-test-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $n = $env:TIDYNOTES_DIR

        Set-Content "$n\Git.md" "---`ntags: [git, github]`n---`n# Git`n`n> Git and GitHub how-to.`n`n---`n`n## Branches`n`nUse git switch -c to start a branch.`nIt's easy to (accidentally) push to main.`n" -NoNewline
        Set-Content "$n\Ollama.md" "---`ntags: [ai, ollama]`n---`n# Ollama`n`n> Local models.`n`n---`n`n## Pulling`n`nRun ollama pull gemma3:4b to download.`n" -NoNewline
        Set-Content "$n\WSL 2.md" "# WSL 2`n`nwsl --shutdown stops everything.`n" -NoNewline
        Set-Content "$n\WSL Export.md" "# WSL Export`n`nwsl --export saves a distro.`n" -NoNewline
        Set-Content "$n\inbox.md" "ollama inbox text that must never be searched" -NoNewline

        (Get-Item "$n\Git.md").LastWriteTime    = (Get-Date).AddDays(-1)
        (Get-Item "$n\Ollama.md").LastWriteTime = (Get-Date).AddDays(-3)
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    Context 'Get-TidyNotesNote' {
        It 'lists notes newest first and never lists the inbox' {
            $names = (Get-TidyNotesNote).Name
            $names | Should -Not -Contain 'inbox'
            $names | Should -Contain 'Git'
            @($names)[-1] | Should -Be 'Ollama'
        }
        It 'reads tags and description' {
            $git = Get-TidyNotesNote -Name Git
            $git.Tags | Should -Be @('git', 'github')
            $git.Description | Should -Be 'Git and GitHub how-to.'
        }
        It 'filters by name wildcard' {
            @(Get-TidyNotesNote -Name 'WSL*').Count | Should -Be 2
        }
        It 'filters by tag' {
            (Get-TidyNotesNote -Tag ai).Name | Should -Be 'Ollama'
        }
    }

    Context 'Resolve-TidyNotesNote' {
        It 'matches exactly, ignoring case and an .md extension' {
            (InModuleScope TidyNotes { Resolve-TidyNotesNote 'git' }).Name    | Should -Be 'Git'
            (InModuleScope TidyNotes { Resolve-TidyNotesNote 'Git.md' }).Name | Should -Be 'Git'
        }
        It 'matches an unambiguous prefix' {
            (InModuleScope TidyNotes { Resolve-TidyNotesNote 'oll' }).Name | Should -Be 'Ollama'
        }
        It 'returns null for an ambiguous prefix and for no match' {
            InModuleScope TidyNotes { Resolve-TidyNotesNote 'wsl' } | Should -BeNullOrEmpty
            InModuleScope TidyNotes { Resolve-TidyNotesNote 'zzz' } | Should -BeNullOrEmpty
        }
        It 'finds a note whose name contains a space' {
            (InModuleScope TidyNotes { Resolve-TidyNotesNote 'wsl 2' }).Name | Should -Be 'WSL 2'
        }
    }

    Context 'Search-TidyNotesNote' {
        It 'finds lines case-insensitively with line numbers' {
            $r = Search-TidyNotesNote 'OLLAMA PULL'
            $line = $r | Where-Object Kind -eq 'Line'
            @($line).Count | Should -Be 1
            $line.Note | Should -Be 'Ollama'
            $line.Text | Should -Match 'ollama pull gemma3:4b'
            $line.LineNumber | Should -BeGreaterThan 0
        }

        It 'treats an apostrophe literally' {
            $r = Search-TidyNotesNote "It's easy"
            ($r | Where-Object Kind -eq 'Line').Note | Should -Be 'Git'
        }

        It 'treats regex symbols literally unless -Regex is used' {
            @(Search-TidyNotesNote '(accidentally)').Count | Should -Be 1
            @(Search-TidyNotesNote 'wsl.*distro').Count | Should -Be 0
            @(Search-TidyNotesNote 'wsl.*distro' -Regex | Where-Object Kind -eq 'Line').Count | Should -Be 1
        }

        It 'does not search the inbox' {
            Search-TidyNotesNote 'must never be searched' | Should -BeNullOrEmpty
        }

        It 'does not search frontmatter, but reports tag matches' {
            $r = Search-TidyNotesNote 'github'
            ($r | Where-Object Kind -eq 'Line' | Where-Object Text -match 'tags:') | Should -BeNullOrEmpty
            ($r | Where-Object Kind -eq 'Tag').Note | Should -Be 'Git'
        }

        It 'reports notes whose name matches' {
            ($r = Search-TidyNotesNote 'ollama' | Where-Object Kind -eq 'Name').Note | Should -Be 'Ollama'
        }

        It 'limits lines per note and says how many were left out' {
            Set-Content (Join-Path $env:TIDYNOTES_DIR 'Many.md') ((1..20 | ForEach-Object { "needle $_" }) -join "`n")
            $r = Search-TidyNotesNote 'needle' -MaxPerNote 5
            @($r | Where-Object Kind -eq 'Line').Count | Should -Be 5
            ($r | Where-Object Kind -eq 'More').Text | Should -Match '\+15 more'
        }

        It 'shows a window around a match in a very long line' {
            Set-Content (Join-Path $env:TIDYNOTES_DIR 'Long.md') (('x' * 400) + ' FINDME ' + ('y' * 400))
            $line = Search-TidyNotesNote 'findme' | Where-Object Kind -eq 'Line'
            $line.Text.Length | Should -BeLessThan 260
            $line.Text | Should -Match 'FINDME'
        }

        It 'explains an invalid regular expression instead of crashing' {
            { Search-TidyNotesNote '(unclosed' -Regex } | Should -Throw '*Invalid regular expression*'
        }
    }

    Context 'notes command' {
        It 'lists all notes when called without arguments' {
            $out = Remove-Ansi ((notes 6>&1 | Out-String))
            $out | Should -Match 'Git'
            $out | Should -Match 'Ollama'
            $out | Should -Not -Match 'inbox'
        }

        It 'shows the note when the words are a note name' {
            Mock Show-TidyNotesNote -ModuleName TidyNotes {}
            notes git
            Should -Invoke Show-TidyNotesNote -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Name -eq 'Git' }
        }

        It 'treats unquoted multi-word names as one name' {
            Mock Show-TidyNotesNote -ModuleName TidyNotes {}
            notes wsl 2
            Should -Invoke Show-TidyNotesNote -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Name -eq 'WSL 2' }
        }

        It 'searches when the words are not a note name, and highlights the match' {
            Mock Show-TidyNotesNote -ModuleName TidyNotes {}
            $raw = notes pull gemma3 6>&1 | Out-String
            Should -Invoke Show-TidyNotesNote -ModuleName TidyNotes -Times 0
            $out = Remove-Ansi $raw
            $out | Should -Match '=== Ollama ==='
            $out | Should -Match 'ollama pull gemma3:4b'
        }

        It 'does not break on an apostrophe or other symbols in the search' {
            $out = Remove-Ansi ((notes "it's easy" 6>&1 | Out-String))
            $out | Should -Match '=== Git ==='
            { notes "a ' b `" c ; d | e & f" 6>&1 | Out-Null } | Should -Not -Throw
        }

        It 'says so when nothing matches' {
            $out = Remove-Ansi ((notes 'zzzqqq' 6>&1 | Out-String))
            $out | Should -Match "No notes match 'zzzqqq'"
        }

        It 'lists notes by tag' {
            $out = Remove-Ansi ((notes -Tag ai 6>&1 | Out-String))
            $out | Should -Match 'Ollama'
            $out | Should -Not -Match 'Git'
        }
    }

    Context 'Format-TidyNotesSearchResult' {
        It 'colors the matched text and groups results under the note name' {
            $lines = InModuleScope TidyNotes {
                $r = Search-TidyNotesNote 'ollama pull'
                Format-TidyNotesSearchResult -Results $r -Pattern 'ollama pull'
            }
            $text = $lines -join "`n"
            $text | Should -Match "\e\[[0-9;]*mollama pull\e\["     # the matched text is wrapped in color codes
            (Remove-Ansi $text) | Should -Match '=== Ollama ==='
        }
    }
    Context 'Show-TidyNotesNote' {
        It 'reports an error for an unknown note' {
            { Show-TidyNotesNote 'nope' -ErrorAction Stop } | Should -Throw '*No single note matches*'
        }
    }

    Context 'Edit-TidyNotesNote and editnote' {
        It 'opens the resolved note in the resolved editor' {
            Mock Start-TidyNotesEditor -ModuleName TidyNotes {}
            Set-TidyNotesConfig -Name Editor -Value 'pwsh'
            editnote git
            Should -Invoke Start-TidyNotesEditor -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter {
                $Path -like '*\Git.md' -and $Editor -like '*pwsh*'
            }
        }

        It 'falls back when the configured editor is not installed' {
            Mock Start-TidyNotesEditor -ModuleName TidyNotes {}
            Set-TidyNotesConfig -Name Editor -Value 'no-such-editor-xyz'
            $saved = $env:EDITOR; $env:EDITOR = $null
            try { Edit-TidyNotesNote git } finally { $env:EDITOR = $saved }
            Should -Invoke Start-TidyNotesEditor -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Editor -like '*notepad*' }
        }

        It 'reports an error for an unknown note and opens nothing' {
            Mock Start-TidyNotesEditor -ModuleName TidyNotes {}
            { Edit-TidyNotesNote 'nope' -ErrorAction Stop } | Should -Throw '*No single note matches*'
            Should -Invoke Start-TidyNotesEditor -ModuleName TidyNotes -Times 0
        }
    }

    Context 'Tab completion' {
        It 'completes note names for notes and editnote' {
            $m = [System.Management.Automation.CommandCompletion]::CompleteInput('notes Gi', 8, $null).CompletionMatches
            $m.CompletionText | Should -Contain 'Git'
            $m = [System.Management.Automation.CommandCompletion]::CompleteInput('editnote oll', 12, $null).CompletionMatches
            $m.CompletionText | Should -Contain 'Ollama'
        }

        It 'quotes names that contain spaces' {
            $m = [System.Management.Automation.CommandCompletion]::CompleteInput('notes WSL', 9, $null).CompletionMatches
            $m.CompletionText | Should -Contain "'WSL 2'"
            $m.CompletionText | Should -Contain "'WSL Export'"
        }

        It 'completes setting names for Set-TidyNotesConfig' {
            $m = [System.Management.Automation.CommandCompletion]::CompleteInput('Set-TidyNotesConfig -Name Tidy', 30, $null).CompletionMatches
            $m.CompletionText | Should -Contain 'TidyModel'
        }
    }
}
