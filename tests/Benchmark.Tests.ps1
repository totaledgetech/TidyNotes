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
}

Describe 'Benchmark fixtures' {

    It 'every "keep" and "drop" phrase really is in its sample, so the case can be failed and passed' {
        $bad = InModuleScope TidyNotes {
            foreach ($case in Get-TidyNotesBenchmarkCaptureCase) {
                foreach ($text in @($case.Keep) + @($case.Drop)) {
                    if ($case.Text.IndexOf($text, [StringComparison]::OrdinalIgnoreCase) -lt 0) { "$($case.Name): '$text'" }
                }
            }
        }
        $bad | Should -BeNullOrEmpty
    }

    It 'every tidy case expects a note that exists in the fake collection, or NEW' {
        $bad = InModuleScope TidyNotes {
            $names = (Get-TidyNotesBenchmarkIndex).Name + 'NEW'
            Get-TidyNotesBenchmarkTidyCase | Where-Object { $_.Expect -notin $names } | ForEach-Object { $_.Name }
        }
        $bad | Should -BeNullOrEmpty
    }

    It 'has a mix of existing-note and new-note tidy cases, and a quick subset of both kinds' {
        $cases = InModuleScope TidyNotes { Get-TidyNotesBenchmarkTidyCase }
        @($cases | Where-Object Expect -eq 'NEW').Count | Should -BeGreaterOrEqual 2
        @($cases | Where-Object Expect -ne 'NEW').Count | Should -BeGreaterOrEqual 5
        $quick = @($cases | Where-Object Quick)
        @($quick | Where-Object Expect -eq 'NEW').Count | Should -BeGreaterOrEqual 1
        @($quick | Where-Object Expect -ne 'NEW').Count | Should -BeGreaterOrEqual 3
    }
}

Describe 'Scoring' {

    BeforeAll {
        $script:case = [pscustomobject]@{ Name = 'c'; Keep = @('ollama pull x'); Drop = @('follow me') }
    }

    It 'passes every check for a good result' {
        $frag = [pscustomobject]@{ Heading = 'Pulling a model'; Body = 'Run ollama pull x to download it.' }
        $s = InModuleScope TidyNotes -Parameters @{ c = $script:case; f = $frag } { Measure-TidyNotesCaptureCase -Case $c -Fragment $f }
        $s.Passed | Should -Be $s.Total
        $s.Total  | Should -Be 5      # usable, heading, no leaks, 1 keep, 1 drop
    }

    It 'fails the keep check when a command is missing' {
        $frag = [pscustomobject]@{ Heading = 'Pulling a model'; Body = 'Download the model somehow.' }
        $s = InModuleScope TidyNotes -Parameters @{ c = $script:case; f = $frag } { Measure-TidyNotesCaptureCase -Case $c -Fragment $f }
        ($s.Checks | Where-Object Passed -eq $false).Name | Should -Be "keeps 'ollama pull x'"
    }

    It 'fails the drop check when noise survives' {
        $frag = [pscustomobject]@{ Heading = 'Pulling a model'; Body = 'Run ollama pull x. Follow me for more!' }
        $s = InModuleScope TidyNotes -Parameters @{ c = $script:case; f = $frag } { Measure-TidyNotesCaptureCase -Case $c -Fragment $f }
        ($s.Checks | Where-Object Passed -eq $false).Name | Should -Be "drops 'follow me'"
    }

    It 'catches a placeholder that leaked from the instructions' {
        $frag = [pscustomobject]@{ Heading = 'Pulling a model'; Body = "<blank line>`nRun ollama pull x." }
        $s = InModuleScope TidyNotes -Parameters @{ c = $script:case; f = $frag } { Measure-TidyNotesCaptureCase -Case $c -Fragment $f }
        ($s.Checks | Where-Object Passed -eq $false).Name | Should -Be 'no format leaks'
    }

    It 'catches a one-word or sentence-long heading' {
        foreach ($heading in 'Models', ('word ' * 15)) {
            $frag = [pscustomobject]@{ Heading = $heading; Body = 'Run ollama pull x to download it.' }
            $s = InModuleScope TidyNotes -Parameters @{ c = $script:case; f = $frag } { Measure-TidyNotesCaptureCase -Case $c -Fragment $f }
            ($s.Checks | Where-Object Passed -eq $false).Name | Should -Be 'sensible heading (2 to 10 words)'
        }
    }

    It 'scores zero for the whole case when the model failed' {
        $s = InModuleScope TidyNotes -Parameters @{ c = $script:case } { Measure-TidyNotesCaptureCase -Case $c -Fragment $null -Failure 'boom' }
        $s.Passed | Should -Be 0
        $s.Total  | Should -Be 5
    }

    It 'classifies tidy decisions as Correct, Duplicate or Misfiled' {
        $existing = [pscustomobject]@{ Name = 'Git'; Expect = 'Git' }
        $new      = [pscustomobject]@{ Name = 'x';   Expect = 'NEW' }
        $t = {
            param($case, $decision) InModuleScope TidyNotes -Parameters @{ c = $case; d = $decision } { (Measure-TidyNotesTidyCase -Case $c -Decision $d).Outcome }
        }
        & $t $existing ([pscustomobject]@{ IsNew = $false; Name = 'Git' }) | Should -Be 'Correct'
        & $t $existing ([pscustomobject]@{ IsNew = $true;  Name = 'Git Stuff' }) | Should -Be 'Duplicate'
        & $t $existing ([pscustomobject]@{ IsNew = $false; Name = 'Ollama' }) | Should -Be 'Misfiled'
        & $t $new ([pscustomobject]@{ IsNew = $true;  Name = 'Anything' }) | Should -Be 'Correct'
        & $t $new ([pscustomobject]@{ IsNew = $false; Name = 'Git' }) | Should -Be 'Misfiled'
        & $t $existing $null | Should -Be 'Failed'
    }
}

Describe 'Recommendation' {

    BeforeAll {
        function New-Result { param($Model, $Stage, $Score, $Avg, $Status = 'Ok', $Runs = 1, $Thinking = 'auto', $Samples = 24)
            [pscustomobject]@{ Model = $Model; Stage = $Stage; Score = $Score; AvgSeconds = $Avg; Status = $Status; Runs = $Runs; Thinking = $Thinking; Samples = $Samples } }
        function Get-Pick { param($Results) InModuleScope TidyNotes -Parameters @{ r = $Results } { Get-TidyNotesModelRecommendation -Results $r } }
    }

    It 'picks the fastest model that reaches the quality bar' {
        $pick = Get-Pick @(
            (New-Result 'slow-good' Capture 0.98 9.0), (New-Result 'fast-good' Capture 0.92 2.0), (New-Result 'fast-bad' Capture 0.60 0.5))
        $pick.Model  | Should -Be 'fast-good'
        $pick.MetBar | Should -BeTrue
    }

    It 'uses a stricter bar for tidy (95%) than for capture (90%)' {
        $pick = Get-Pick @((New-Result 'm' Tidy 0.93 3.0), (New-Result 'm' Capture 0.93 3.0))
        ($pick | Where-Object Stage -eq 'Tidy').MetBar    | Should -BeFalse
        ($pick | Where-Object Stage -eq 'Capture').MetBar | Should -BeTrue
    }

    It 'prefers an accurate-enough slower model over a fast one below the tidy bar' {
        $pick = Get-Pick @((New-Result 'fast-small' Tidy 0.88 0.4), (New-Result 'big' Tidy 0.96 0.8 -Thinking 'off'))
        $pick.Model    | Should -Be 'big'
        $pick.Thinking | Should -Be 'off'
        $pick.MetBar   | Should -BeTrue
    }

    It 'falls back to the most accurate model, and says the bar was missed, when none reaches it' {
        $pick = Get-Pick @((New-Result 'a' Capture 0.5 1.0), (New-Result 'b' Capture 0.7 5.0))
        $pick.Model  | Should -Be 'b'
        $pick.MetBar | Should -BeFalse
    }

    It 'ignores models that could not run' {
        $pick = Get-Pick @((New-Result 'missing' Capture 0.0 $null 'NotInstalled'), (New-Result 'ok' Capture 0.95 2.0))
        $pick.Model | Should -Be 'ok'
    }

    It 'recommends nothing when no model ran' {
        @(Get-Pick @((New-Result 'missing' Capture 0.0 $null 'NotInstalled'))).Count | Should -Be 0
    }
}

Describe 'Test-TidyNotesModel' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-bench-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'

        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $true; Reachable = $true; Message = 'ok' } }
        Mock Get-TidyNotesInstalledModel -ModuleName TidyNotes {
            @('good:1b', 'bad:1b', 'dup:1b', 'gemma3:4b', 'qwen3.8:27b') | ForEach-Object { [pscustomobject]@{ Name = $_; SizeGB = 1.5 } }
        }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { 'ready' }

        # A model that behaves: keeps what it should. "bad" always fails the way a real model can.
        Mock Get-TidyNotesFragment -ModuleName TidyNotes {
            if ($Model -eq 'bad:1b') { throw 'The model altered a code block, so the original text was kept.' }
            $body = InModuleScope TidyNotes -Parameters @{ t = $Text } {
                $c = Get-TidyNotesBenchmarkCaptureCase | Where-Object { $_.Text -eq $t }
                'Notes: ' + ($c.Keep -join ' ; ')
            }
            [pscustomobject]@{ Heading = 'Useful captured notes'; Body = $body; Chunks = 1 }
        }

        # good: always right. dup: never reuses a note. bad: not reached for tidy in these tests.
        Mock Get-TidyNotesFilingDecision -ModuleName TidyNotes {
            $expect = InModuleScope TidyNotes -Parameters @{ h = $Fragment.Heading } { (Get-TidyNotesBenchmarkTidyCase | Where-Object Heading -eq $h).Expect }
            if ($Model -eq 'dup:1b') { return [pscustomobject]@{ Name = 'Something New'; IsNew = $true } }
            if ($expect -eq 'NEW')   { return [pscustomobject]@{ Name = 'Something New'; IsNew = $true } }
            [pscustomobject]@{ Name = $expect; IsNew = $false }
        }
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
    }

    It 'gives a model that behaves a perfect score on both stages' {
        $r = Test-TidyNotesModel -Model good:1b -PassThru
        $r.Count | Should -Be 2
        ($r | Where-Object Stage -eq 'Capture').Score | Should -Be 1
        ($r | Where-Object Stage -eq 'Tidy').Score    | Should -Be 1
        $r.Status | Should -Not -Contain 'Error'
        ($r | Where-Object Stage -eq 'Capture').LoadSeconds | Should -Not -BeNullOrEmpty
        ($r | Where-Object Stage -eq 'Capture').Failures.Count | Should -Be 0
    }

    It 'scores a model whose capture keeps failing at zero and says why' {
        $r = Test-TidyNotesModel -Model bad:1b -Stage Capture -PassThru
        $r.Score | Should -Be 0
        $r.Failures | Should -Contain 'Reddit thread: The model altered a code block, so the original text was kept.'
    }

    It 'counts a model that never reuses an existing note as making duplicates' {
        $cases = InModuleScope TidyNotes { Get-TidyNotesBenchmarkTidyCase }
        $new      = @($cases | Where-Object Expect -eq 'NEW').Count          # the only ones it gets right
        $existing = @($cases | Where-Object Expect -ne 'NEW').Count
        $r = Test-TidyNotesModel -Model dup:1b -Stage Tidy -PassThru
        $r.Passed | Should -Be $new
        $r.Score  | Should -Be ([math]::Round($new / $cases.Count, 3))
        ($r.Failures | Where-Object { $_ -match 'Duplicate' }).Count | Should -Be $existing
    }

    It 'reports a model that is not installed, with the pull command, without running anything' {
        $r = Test-TidyNotesModel -Model nope:9b -PassThru
        $r.Status | Should -Not -Contain 'Ok'
        $r[0].Status | Should -Be 'NotInstalled'
        $r[0].Failures[0] | Should -Match 'ollama pull nope:9b'
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 0
    }

    It 'stops with an error when Ollama is not reachable' {
        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $false; Reachable = $false; Message = 'Cannot reach Ollama' } }
        { Test-TidyNotesModel -Model good:1b -PassThru -ErrorAction Stop } | Should -Throw '*Cannot reach Ollama*'
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 0
    }

    It 'passes the model under test down instead of using the configured one' {
        $null = Test-TidyNotesModel -Model good:1b -Stage Capture -Quick -PassThru
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 3 -Exactly -ParameterFilter { $Model -eq 'good:1b' }
    }

    It 'repeats every sample -Repeat times' {
        $null = Test-TidyNotesModel -Model good:1b -Stage Capture -Quick -Repeat 2 -PassThru
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 6 -Exactly
    }

    It 'uses a smaller sample set with -Quick' {
        $null = Test-TidyNotesModel -Model good:1b -Quick -PassThru
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 3 -Exactly
        Should -Invoke Get-TidyNotesFilingDecision -ModuleName TidyNotes -Times 5 -Exactly
    }

    It 'runs only the requested stage' {
        $r = Test-TidyNotesModel -Model good:1b -Stage Tidy -PassThru
        $r.Stage | Should -Be 'Tidy'
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 0
    }

    It 'tests the configured models when none are named' {
        Set-TidyNotesConfig -Name CaptureModel -Value good:1b
        Set-TidyNotesConfig -Name TidyModel -Value dup:1b
        $r = Test-TidyNotesModel -PassThru
        ($r.Model | Select-Object -Unique) | Should -Be @('good:1b', 'dup:1b')
    }

    It 'does not change your settings' {
        Set-TidyNotesConfig -Name CaptureModel -Value gemma3:4b
        $before = Get-Content $env:TIDYNOTES_CONFIG -Raw
        $null = Test-TidyNotesModel -Model good:1b, bad:1b -PassThru
        (Get-Content $env:TIDYNOTES_CONFIG -Raw) | Should -Be $before
    }

    It 'compares several models and prints a recommendation' {
        $out = Test-TidyNotesModel -Model good:1b, dup:1b 6>&1 | Out-String
        $out | Should -Match 'good:1b'
        $out | Should -Match 'Recommended'      # the full sample set is big enough to recommend from
        $out | Should -Match 'Set-TidyNotesConfig'
    }

    It 'completes model names from what Ollama has installed' {
        $m = [System.Management.Automation.CommandCompletion]::CompleteInput('Test-TidyNotesModel -Model qw', 29, $null).CompletionMatches
        $m.CompletionText | Should -Contain 'qwen3.8:27b'
    }
}

Describe 'Test-TidyNotesModel with the live model (runs only when gemma3:4b is available)' {

    BeforeEach {
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-bench-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
    }
    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG -ErrorAction SilentlyContinue
    }

    It 'measures the real small model' -Skip:(-not $script:liveOllama) {
        $r = Test-TidyNotesModel -Model gemma3:4b -Quick -PassThru 6>$null
        Write-Host ($r | Select-Object Model, Stage, Score, Passed, Total, AvgSeconds, LoadSeconds | Format-Table -AutoSize | Out-String)
        $r.Status | Should -Not -Contain 'Error'
        $r.Status | Should -Not -Contain 'NotInstalled'
        ($r | Where-Object Stage -eq 'Capture').Score | Should -BeGreaterThan 0.5
        ($r | Where-Object Stage -eq 'Tidy').Score    | Should -BeGreaterThan 0.4
    }
}
