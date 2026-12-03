#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeDiscovery {
    $script:liveEmbed = $false
    try {
        $tags = Invoke-RestMethod -Uri 'http://localhost:11434/api/tags' -TimeoutSec 2 -ErrorAction Stop
        $script:liveEmbed = [bool]($tags.models.name -match '^nomic-embed-text')
    }
    catch { }
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
    function Remove-Ansi { param([string]$Text) $Text -replace "\e\[[0-9;]*m", '' }
    function Get-Chunks { InModuleScope TidyNotes -Parameters @{ p = $script:file } { Get-TidyNotesNoteChunk -Path $p } }
}

Describe 'Vectors' {

    It 'round-trips a vector through its compact text form' {
        $v = [single[]](0.5, -0.25, 1.0, 0.0)
        $back = InModuleScope TidyNotes -Parameters @{ v = $v } { ConvertFrom-TidyNotesVectorString -Text (ConvertTo-TidyNotesVectorString -Vector $v) }
        $back | Should -Be $v
    }

    It 'makes unit vectors, so a dot product is a cosine similarity' {
        $u = InModuleScope TidyNotes { ConvertTo-TidyNotesUnitVector -Vector ([double[]](3, 4)) }
        $u[0] | Should -BeGreaterThan 0.5999; $u[0] | Should -BeLessThan 0.6001
        $u[1] | Should -BeGreaterThan 0.7999; $u[1] | Should -BeLessThan 0.8001
    }

    It 'handles a zero vector without dividing by zero' {
        { InModuleScope TidyNotes { ConvertTo-TidyNotesUnitVector -Vector ([double[]](0, 0, 0)) } } | Should -Not -Throw
    }

    It 'computes a dot product with the compiled helper' {
        $d = InModuleScope TidyNotes { Initialize-TidyNotesVectorMath; [TidyNotes.VectorMath]::Dot([single[]](1, 2, 3), [single[]](4, 5, 6)) }
        $d | Should -Be 32
    }
}

Describe 'Embedding prefixes' {
    It 'uses the query and document prefixes known for a model, and none for others' {
        $nomic = InModuleScope TidyNotes { Get-TidyNotesEmbeddingPrefix -Model 'nomic-embed-text:latest' }
        $nomic.Query    | Should -Be 'search_query: '
        $nomic.Document | Should -Be 'search_document: '
        $other = InModuleScope TidyNotes { Get-TidyNotesEmbeddingPrefix -Model 'some-new-model' }
        $other.Query    | Should -Be ''
        $other.Document | Should -Be ''
    }
}

Describe 'Chunking a note into sections' {

    BeforeEach {
        $script:file = Join-Path ([IO.Path]::GetTempPath()) "tn-chunk-$([guid]::NewGuid()).md"
    }
    AfterEach { Remove-Item $script:file -Force -ErrorAction SilentlyContinue }

    It 'makes one chunk per heading and carries the tags on the first' {
        Set-Content $script:file "---`ntags: [git, github]`n---`n# Git`n`n> Git how-to.`n`n---`n`n## Undoing the last commit`n`nRun git reset.`n`n---`n`n## Cloning`n`nRun git clone.`n" -NoNewline
        $c = @(Get-Chunks)
        $c.Heading | Should -Be @('Git', 'Undoing the last commit', 'Cloning')
        $c[0].Text | Should -Match 'Tags: git, github'
        $c[0].Text | Should -Match 'Git how-to'
        $c[1].Text | Should -Be 'Run git reset.'
        $c[1].Line | Should -Be 10   # the "## Undoing the last commit" heading is on line 10
    }

    It 'does not treat a comment line inside a code fence as a heading' {
        Set-Content $script:file "# Note`n`n## Script`n`n``````bash`n# just a comment`necho hi`n```````n" -NoNewline
        $c = @(Get-Chunks)
        $c.Heading | Should -Be @('Note', 'Script')
        $c[1].Text | Should -Match 'just a comment'
    }

    It 'cuts a very long section into pieces' {
        Set-Content $script:file ("## Big`n`n" + ('word ' * 1000)) -NoNewline
        $c = @(Get-Chunks)
        $c.Count | Should -BeGreaterThan 1
        ($c | ForEach-Object { $_.Text.Length } | Measure-Object -Maximum).Maximum | Should -BeLessOrEqual 1500
    }

    It 'keeps text before the first heading, for hand-written notes without headings' {
        Set-Content $script:file "just some loose notes`nabout nothing in particular`n" -NoNewline
        $c = @(Get-Chunks)
        $c.Count | Should -Be 1
        $c[0].Heading | Should -Be '(top)'
        $c[0].Text | Should -Match 'loose notes'
    }
}

Describe 'Search by meaning' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-sem-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
        $script:notes = $env:TIDYNOTES_DIR
        $global:TnEmbedded = @()

        Set-Content "$script:notes\Git.md" "---`ntags: [git]`n---`n# Git`n`n> Git how-to.`n`n---`n`n## Undoing the last commit`n`nRun git reset soft to undo a commit but keep the changes.`n`n---`n`n## Cloning a repository`n`nRun git clone to download a repository.`n" -NoNewline
        Set-Content "$script:notes\WSL.md" "---`ntags: [wsl]`n---`n# WSL`n`n---`n`n## Stopping everything`n`nRun wsl shutdown to stop every running distro.`n" -NoNewline
        Set-Content "$script:notes\inbox.md" 'inbox text that must never be indexed' -NoNewline

        # A fake embedder: each word is hashed into one of 64 slots. Texts that share words point the same way,
        # which is enough to test everything except the quality of a real model.
        Mock Invoke-OllamaRequest -ModuleName TidyNotes -ParameterFilter { $Path -eq '/api/embed' } {
            $global:TnEmbedded += @($Body.input)
            $global:TnEmbedModel = $Body.model
            $vectors = [System.Collections.Generic.List[object]]::new()
            foreach ($text in $Body.input) {
                $v = New-Object double[] 64
                foreach ($m in [regex]::Matches($text.ToLowerInvariant(), '[a-z0-9]{3,}')) {
                    $h = 0; foreach ($c in $m.Value.ToCharArray()) { $h = ($h * 31 + [int]$c) % 64 }
                    $v[$h] += 1
                }
                $vectors.Add($v)
            }
            @{ embeddings = $vectors.ToArray() }     # always a list of vectors, even for a single text
        }
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
        Remove-Variable TnEmbedded, TnEmbedModel -Scope Global -ErrorAction SilentlyContinue
    }

    Context 'the index' {
        It 'embeds every section of every note, but not the inbox' {
            $s = Update-TidyNotesIndex -Quiet -PassThru
            $s.Notes    | Should -Be 2
            $s.Embedded | Should -Be 2
            $s.Sections | Should -Be 5            # Git: title + 2 sections = 3, WSL: title + 1 section = 2
            ($global:TnEmbedded -join ' ') | Should -Not -Match 'must never be indexed'
        }

        It 'sends documents with the model prefix, and uses the configured model' {
            Set-TidyNotesConfig -Name EmbeddingModel -Value 'nomic-embed-text'
            $null = Update-TidyNotesIndex -Quiet
            @($global:TnEmbedded | Where-Object { $_ -notlike 'search_document: *' }).Count | Should -Be 0
            $global:TnEmbedModel | Should -Be 'nomic-embed-text'
        }

        It 'only re-embeds notes that changed' {
            $null = Update-TidyNotesIndex -Quiet
            $global:TnEmbedded = @()

            $again = Update-TidyNotesIndex -Quiet -PassThru
            $again.Embedded  | Should -Be 0
            $again.Unchanged | Should -Be 2
            $global:TnEmbedded.Count | Should -Be 0

            Add-Content "$script:notes\WSL.md" "`n---`n`n## Listing distros`n`nRun wsl list to see them.`n"
            $third = Update-TidyNotesIndex -Quiet -PassThru
            $third.Embedded  | Should -Be 1
            $third.Unchanged | Should -Be 1
            ($global:TnEmbedded -join ' ') | Should -Not -Match 'undo a commit'     # Git was not touched
        }

        It 'forgets notes that were deleted' {
            $null = Update-TidyNotesIndex -Quiet
            Remove-Item "$script:notes\WSL.md"
            $s = Update-TidyNotesIndex -Quiet -PassThru
            $s.Removed | Should -Be 1
            $s.Notes   | Should -Be 1
        }

        It 'rebuilds everything when the embedding model changes, and with -Force' {
            $null = Update-TidyNotesIndex -Quiet
            Set-TidyNotesConfig -Name EmbeddingModel -Value 'another-model'
            (Update-TidyNotesIndex -Quiet -PassThru).Embedded | Should -Be 2
            (Update-TidyNotesIndex -Quiet -PassThru).Embedded | Should -Be 0
            (Update-TidyNotesIndex -Quiet -Force -PassThru).Embedded | Should -Be 2
        }

        It 'keeps the index out of the notes folder' {
            $null = Update-TidyNotesIndex -Quiet
            @(Get-ChildItem $script:notes -Recurse -Force | Where-Object Name -like 'embeddings*').Count | Should -Be 0
            @(Get-ChildItem (Split-Path $env:TIDYNOTES_CONFIG) -Filter 'embeddings-*.json').Count | Should -Be 1
        }

        It 'prints a one-line summary unless -Quiet is given' {
            $out = Update-TidyNotesIndex 6>&1 | Out-String
            $out | Should -Match 'Index: 2 notes'
        }
    }

    Context 'searching' {
        It 'returns the best section of each note, best first, with a score' {
            $r = @(Search-TidyNotesNote -Semantic 'undo a commit and keep the changes')
            $r[0].Note    | Should -Be 'Git'
            $r[0].Heading | Should -Be 'Undoing the last commit'
            $r[0].Score   | Should -BeGreaterThan $r[1].Score
            $r[0].Kind    | Should -Be 'Semantic'
            $r[0].LineNumber | Should -BeGreaterThan 0
            $r[0].Text    | Should -Match 'git reset'
        }

        It 'finds a different note for a different question' {
            (Search-TidyNotesNote -Semantic 'stop every running distro')[0].Note | Should -Be 'WSL'
        }

        It 'returns one result per note and honors -Top' {
            @(Search-TidyNotesNote -Semantic 'git' ).Count | Should -Be 2
            @(Search-TidyNotesNote -Semantic 'git' -Top 1).Count | Should -Be 1
        }

        It 'embeds the question as a query, with the query prefix' {
            Set-TidyNotesConfig -Name EmbeddingModel -Value 'nomic-embed-text'
            $null = Update-TidyNotesIndex -Quiet
            $global:TnEmbedded = @()
            $null = Search-TidyNotesNote -Semantic 'undo a commit'
            $global:TnEmbedded | Should -Be @('search_query: undo a commit')
        }

        It 'picks up a note changed since the last search, without being asked' {
            $null = Search-TidyNotesNote -Semantic 'anything'
            Set-Content "$script:notes\Ollama.md" "# Ollama`n`n## Models in memory`n`nRun ollama ps to see which models are loaded.`n" -NoNewline
            (Search-TidyNotesNote -Semantic 'which models are loaded in memory')[0].Note | Should -Be 'Ollama'
        }

        It 'returns nothing when there are no notes' {
            Remove-Item "$script:notes\*.md" -Exclude inbox.md
            @(Search-TidyNotesNote -Semantic 'anything').Count | Should -Be 0
        }

        It 'still does the ordinary word search when -Semantic is not used' {
            (Search-TidyNotesNote 'git clone' | Where-Object Kind -eq 'Line').Note | Should -Be 'Git'
        }
    }

    Context 'the notes command' {
        It 'shows scores, notes and sections' {
            $out = Remove-Ansi ((notes -Semantic undo a commit 6>&1 | Out-String))
            $out | Should -Match 'Git › Undoing the last commit'
            $out | Should -Match '\d\.\d\d'
            $out | Should -Match 'line \d+'
        }

        It 'accepts -s as a short form of -Semantic' {
            $out = Remove-Ansi ((notes -s undo a commit 6>&1 | Out-String))
            $out | Should -Match 'Git › Undoing the last commit'
            (Get-Command notes).Parameters['Semantic'].Aliases | Should -Contain 's'
            (Search-TidyNotesNote -s 'stop every running distro')[0].Note | Should -Be 'WSL'
            (Get-Command Search-TidyNotesNote).Parameters['Semantic'].Aliases | Should -Contain 's'
        }

        It 'explains what to type when nothing was asked' {
            (Remove-Ansi ((notes -Semantic 6>&1 | Out-String))) | Should -Match 'Say what you are looking for'
        }

        It 'says so when there is nothing to search' {
            Remove-Item "$script:notes\*.md" -Exclude inbox.md
            (Remove-Ansi ((notes -Semantic anything 6>&1 | Out-String))) | Should -Match 'no notes to search'
        }
    }

    Context 'problems with the embedding model' {
        It 'tells you the pull command when the embedding model is not installed' {
            Mock Invoke-OllamaRequest -ModuleName TidyNotes -ParameterFilter { $Path -eq '/api/embed' } {
                $record = [System.Management.Automation.ErrorRecord]::new([System.InvalidOperationException]::new('x'), 'OllamaModelNotFound', 'ObjectNotFound', $null)
                $PSCmdlet.ThrowTerminatingError($record)
            }
            { Search-TidyNotesNote -Semantic 'anything' } | Should -Throw -ErrorId '*OllamaModelNotFound*'
        }

        It 'does not leave a half-built index behind when embedding fails part-way' {
            Mock Invoke-OllamaRequest -ModuleName TidyNotes -ParameterFilter { $Path -eq '/api/embed' } { throw 'embedding exploded' }
            { Update-TidyNotesIndex -Quiet } | Should -Throw
            @(Get-ChildItem (Split-Path $env:TIDYNOTES_CONFIG) -Filter 'embeddings-*.json' -ErrorAction SilentlyContinue).Count | Should -Be 0
        }
    }
}

Describe 'Search by meaning with the real embedding model (runs only when nomic-embed-text is installed)' {

    BeforeEach {
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-sem-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $null = Initialize-TidyNotes
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'finds the right note for questions that share no words with it' -Skip:(-not $script:liveEmbed) {
        $n = $env:TIDYNOTES_DIR
        Set-Content "$n\Git.md" "---`ntags: [git]`n---`n# Git`n`n> Git and GitHub how-to.`n`n---`n`n## Fixing the last commit`n`nRun ``git reset --soft HEAD~1`` to take the commit back but keep the changes staged.`n" -NoNewline
        Set-Content "$n\WSL.md" "---`ntags: [wsl]`n---`n# WSL`n`n> Windows Subsystem for Linux.`n`n---`n`n## Stopping all distros`n`nRun ``wsl --shutdown`` to stop every running distro.`n" -NoNewline
        Set-Content "$n\Ollama.md" "---`ntags: [ollama]`n---`n# Ollama`n`n> Local language models.`n`n---`n`n## Checking what is loaded`n`nRun ``ollama ps`` to see the models in memory and how much memory each one uses.`n" -NoNewline
        Set-Content "$n\PowerShell.md" "---`ntags: [powershell]`n---`n# PowerShell`n`n> Scripting tips.`n`n---`n`n## Allowing local scripts`n`nRun ``Set-ExecutionPolicy RemoteSigned`` once so your own scripts can run.`n" -NoNewline
        Set-Content "$n\Windows.md" "---`ntags: [windows]`n---`n# Windows`n`n> Windows tips.`n`n---`n`n## Hiding the search box`n`nSettings, Personalization, Taskbar, Search, Hidden.`n" -NoNewline

        $questions = [ordered]@{
            'how do I take back my last save point'       = 'Git'
            'turn off every linux environment'            = 'WSL'
            'which AI models are currently running'       = 'Ollama'
            'let me run my own automation files'          = 'PowerShell'
            'remove the magnifying glass from the bar'    = 'Windows'
        }
        $correct = 0
        foreach ($q in $questions.Keys) {
            $top = (Search-TidyNotesNote -Semantic $q)[0]
            Write-Host ("  {0,-45} -> {1,-11} {2}   (expected {3})" -f $q, $top.Note, $top.Score, $questions[$q])
            if ($top.Note -eq $questions[$q]) { $correct++ }
        }
        $correct | Should -BeGreaterOrEqual 4
    }
}

Describe 'Reading the section behind a search result' {

    BeforeAll {
        function Get-Section { param($Heading, $Line) InModuleScope TidyNotes -Parameters @{ p = $script:file; h = $Heading; l = $Line } { Get-TidyNotesSection -Path $p -LineNumber $l -Heading $h } }
    }

    BeforeEach {
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-section-$([guid]::NewGuid())"
        New-Item -ItemType Directory "$script:tmp\Notes" | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $script:file = "$script:tmp\Notes\Blender.md"
        @('---', 'tags: [blender]', '---', '# Blender', '', 'Intro text.', '', '## Keyboard', '', 'Emulate Numpad: use number keys.', '',
          '### Advanced', '', '```bash', '# not a heading', '## also not', '```', '', '---', '', '## Animation', '', 'Keyframes.') |
            Set-Content $script:file
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'runs to the next heading of the same or higher level, including subsections and fenced code' {
        $s = Get-Section 'Keyboard' 8
        $s.StartLine | Should -Be 8
        $s.Text | Should -Match 'Emulate Numpad'
        $s.Text | Should -Match '### Advanced'
        $s.Text | Should -Match '## also not'
        $s.Text | Should -Not -Match 'Animation|Keyframes'
        $s.Text | Should -Not -Match '---\z'
    }

    It 'reads a subsection only to the next heading above it' {
        (Get-Section 'Advanced' 12).Text | Should -Not -Match 'Emulate|Keyframes'
    }

    It 'finds the heading again when lines have moved, and returns nothing when it is gone' {
        (Get-Section 'Animation' 3).StartLine | Should -Be 21
        Get-Section 'Removed' 8 | Should -BeNullOrEmpty
    }

    It 'returns a small title section whole, but only the introduction of a very large one' {
        (Get-Section 'Blender' 4).Text | Should -Match 'Keyframes'
        Add-Content $script:file (1..300 | ForEach-Object { "filler $_" })
        $s = Get-Section 'Blender' 4
        $s.Truncated | Should -BeTrue
        $s.Text | Should -Match 'Intro text'
        $s.Text | Should -Not -Match 'Emulate'
    }

    It 'reads the text before the first heading' {
        Set-Content $script:file "loose text`n`n## Later`n`nmore"
        (Get-Section '(top)' 1).Text | Should -Be 'loose text'
    }

    Context 'from the notes command' {
        BeforeEach {
            Mock Invoke-OllamaRequest -ModuleName TidyNotes -ParameterFilter { $Path -eq '/api/embed' } {
                $vectors = [System.Collections.Generic.List[object]]::new()
                foreach ($text in $Body.input) {
                    $v = New-Object double[] 64
                    foreach ($m in [regex]::Matches($text.ToLowerInvariant(), '[a-z0-9]{3,}')) { $h = 0; foreach ($c in $m.Value.ToCharArray()) { $h = ($h * 31 + [int]$c) % 64 }; $v[$h] += 1 }
                    $vectors.Add($v)
                }
                @{ embeddings = $vectors.ToArray() }
            }
        }

        It 'numbers the results and reads one by its number' {
            $list = (notes -s emulate numpad use number keys 6>&1 | Out-String)
            $list | Should -Match '\[1\]'
            $list | Should -Match 'notes -r 1'
            $out = notes -r 1 6>&1 | Out-String
            $out | Should -Match 'Emulate Numpad'
            $out | Should -Match 'Blender\s+\(lines \d+-\d+\)'
        }

        It 'can search and read in one command' {
            (notes -s emulate numpad use number keys -r 1 6>&1 | Out-String) | Should -Match 'Emulate Numpad'
        }

        It 'explains a number that does not exist' {
            $null = notes -s numpad 6>&1
            (notes -r 99 6>&1 | Out-String) | Should -Match 'There is no result 99'
        }

        It 'accepts a piped search result' {
            $s = Search-TidyNotesNote -s 'emulate numpad use number keys' | Select-Object -First 1 | Show-TidyNotesSection -PassThru
            $s.Text | Should -Match 'Emulate Numpad'
        }

        It 'opens the editor at the line of the result' {
            Mock Start-TidyNotesEditor -ModuleName TidyNotes {}
            $null = notes -s emulate numpad use number keys 6>&1
            $line = (Search-TidyNotesNote -s 'emulate numpad use number keys')[0].LineNumber
            notes -e 1
            Should -Invoke Start-TidyNotesEditor -ModuleName TidyNotes -Times 1 -Exactly -ParameterFilter { $Line -eq $line }
        }
    }

    It 'asks each editor for the line in its own way' {
        InModuleScope TidyNotes {
            Get-TidyNotesEditorArgument -Editor 'C:\x\nvim.exe' -Path 'a.md' -Line 5 | Should -Be @('+5', 'a.md')
            Get-TidyNotesEditorArgument -Editor 'code.cmd' -Path 'a.md' -Line 5      | Should -Be @('-g', 'a.md:5')
            Get-TidyNotesEditorArgument -Editor 'notepad.exe' -Path 'a.md' -Line 5   | Should -Be 'a.md'
            Get-TidyNotesEditorArgument -Editor 'nvim' -Path 'a.md'                  | Should -Be 'a.md'
        }
    }
}
