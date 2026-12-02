#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force
}

Describe 'Benchmark sample order' {

    BeforeAll {
        $script:cases = 1..10 | ForEach-Object { [pscustomobject]@{ Name = "case$_" } }
        function Get-Order { param($Run) (InModuleScope TidyNotes -Parameters @{ c = $script:cases; r = $Run } { Get-TidyNotesBenchmarkOrder -Cases $c -Run $r }).Name }
    }

    It 'keeps the natural order for the first run' {
        (Get-Order 1) | Should -Be ($script:cases.Name)
    }

    It 'shuffles later runs, using every sample exactly once' {
        $order = Get-Order 2
        $order | Should -Not -Be ($script:cases.Name)
        ($order | Sort-Object) | Should -Be ($script:cases.Name | Sort-Object)
    }

    It 'gives the same shuffle every time for the same run, so models are compared fairly' {
        (Get-Order 2) | Should -Be (Get-Order 2)
    }

    It 'uses a different order for each repeat' {
        (Get-Order 2) | Should -Not -Be (Get-Order 3)
    }
}

Describe 'Test-TidyNotesModel repeats, thinking and reliability' {

    BeforeEach {
        $ErrorActionPreference = 'Stop'
        $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "tn-bench-$([guid]::NewGuid())"
        New-Item -ItemType Directory $script:tmp | Out-Null
        $env:TIDYNOTES_CONFIG = Join-Path $script:tmp 'config.json'
        $env:TIDYNOTES_DIR    = Join-Path $script:tmp 'Notes'
        $global:TnSeen = @{}

        Mock Test-TidyNotesOllama -ModuleName TidyNotes { [pscustomobject]@{ Ready = $true; Reachable = $true; Message = 'ok' } }
        Mock Get-TidyNotesInstalledModel -ModuleName TidyNotes {
            @('good:1b', 'flaky:1b', 'think:1b') | ForEach-Object { [pscustomobject]@{ Name = $_; SizeGB = 1.5 } }
        }
        Mock Invoke-TidyNotesLlm -ModuleName TidyNotes { 'ready' }
        Mock Get-TidyNotesFragment -ModuleName TidyNotes {
            $body = InModuleScope TidyNotes -Parameters @{ t = $Text } {
                $c = Get-TidyNotesBenchmarkCaptureCase | Where-Object { $_.Text -eq $t }
                'Notes: ' + ($c.Keep -join ' ; ')
            }
            [pscustomobject]@{ Heading = 'Useful captured notes'; Body = $body; Chunks = 1 }
        }
        # flaky:1b gets "exec policy" wrong the first time it sees it, right afterwards.
        Mock Get-TidyNotesFilingDecision -ModuleName TidyNotes {
            $expect = InModuleScope TidyNotes -Parameters @{ h = $Fragment.Heading } { (Get-TidyNotesBenchmarkTidyCase | Where-Object Heading -eq $h).Expect }
            if ($Model -eq 'flaky:1b' -and $Fragment.Heading -eq 'Allowing local scripts to run') {
                $global:TnSeen['exec'] = 1 + [int]$global:TnSeen['exec']
                if ($global:TnSeen['exec'] -eq 1) { return [pscustomobject]@{ Name = 'New Thing'; IsNew = $true } }
            }
            if ($expect -eq 'NEW') { return [pscustomobject]@{ Name = 'New Thing'; IsNew = $true } }
            [pscustomobject]@{ Name = $expect; IsNew = $false }
        }
    }

    AfterEach {
        Remove-Item $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:\TIDYNOTES_CONFIG, Env:\TIDYNOTES_DIR -ErrorAction SilentlyContinue
        Remove-Variable TnSeen -Scope Global -ErrorAction SilentlyContinue
    }

    It 'reports which samples were right only some of the time' {
        $r = Test-TidyNotesModel -Model flaky:1b -Stage Tidy -Repeat 3 -PassThru
        $decisions = 3 * @(InModuleScope TidyNotes { Get-TidyNotesBenchmarkTidyCase }).Count
        $r.Total  | Should -Be $decisions
        $r.Passed | Should -Be ($decisions - 1)          # exactly one decision was wrong
        $row = $r.CaseReliability | Where-Object Case -eq 'exec policy'
        $row.Right | Should -Be 2
        $row.Runs  | Should -Be 3
        @($r.CaseReliability | Where-Object { $_.Right -lt $_.Runs }).Count | Should -Be 1
    }

    It 'prints the unreliable samples in the report' {
        $out = Test-TidyNotesModel -Model flaky:1b -Stage Tidy -Repeat 3 6>&1 | Out-String
        $out | Should -Match 'not always right'
        $out | Should -Match 'exec policy 2/3'
    }

    It 'recommends from the full sample set, but calls a -Quick result provisional because it is a small sample' {
        (Test-TidyNotesModel -Model good:1b 6>&1 | Out-String) | Should -Match 'Recommended'
        $quick = Test-TidyNotesModel -Model good:1b -Quick 6>&1 | Out-String
        $quick | Should -Match 'Provisional'
        $quick | Should -Match 'only \d+ samples'
    }

    It 'does not treat repeating the same samples as more evidence' {
        # 3 repeats of a 3-sample run are still only 3 different samples.
        (Test-TidyNotesModel -Model good:1b -Stage Capture -Quick -Repeat 3 6>&1 | Out-String) | Should -Match 'Provisional'
    }

    It 'marks provisional by the number of different samples in the result data too' {
        $pick = InModuleScope TidyNotes {
            Get-TidyNotesModelRecommendation -Results @(
                [pscustomobject]@{ Model = 'a'; Thinking = 'off'; Stage = 'Tidy'; Score = 0.95; AvgSeconds = 1; Status = 'Ok'; Runs = 9; Samples = 10 },
                [pscustomobject]@{ Model = 'a'; Thinking = 'off'; Stage = 'Capture'; Score = 0.95; AvgSeconds = 1; Status = 'Ok'; Runs = 1; Samples = 5 })
        }
        ($pick | Where-Object Stage -eq 'Tidy').Provisional    | Should -BeTrue      # 10 samples, however many repeats
        ($pick | Where-Object Stage -eq 'Capture').Provisional | Should -BeFalse
        ($pick | Where-Object Stage -eq 'Tidy').Thinking       | Should -Be 'off'
    }

    It 'tests both thinking modes when asked, one row each, and passes the mode to the model call' {
        $r = Test-TidyNotesModel -Model good:1b -Stage Capture -Thinking Auto, Off -Quick -PassThru
        @($r).Count | Should -Be 2
        ($r.Thinking | Sort-Object) | Should -Be @('auto', 'off')
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 3 -Exactly -ParameterFilter { $Thinking -eq 'Off' }
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 3 -Exactly -ParameterFilter { $Thinking -eq 'Auto' }
    }

    It 'loads each model only once even when testing several thinking modes' {
        $null = Test-TidyNotesModel -Model good:1b -Stage Capture -Thinking Auto, Off -Quick -PassThru
        Should -Invoke Invoke-TidyNotesLlm -ModuleName TidyNotes -Times 1 -Exactly
    }

    It 'uses the configured thinking setting for each stage when -Thinking is not given' {
        Set-TidyNotesConfig -Name CaptureThinking -Value off
        Set-TidyNotesConfig -Name TidyThinking -Value auto
        $r = Test-TidyNotesModel -Model good:1b -Quick -PassThru
        ($r | Where-Object Stage -eq 'Capture').Thinking | Should -Be 'off'
        ($r | Where-Object Stage -eq 'Tidy').Thinking    | Should -Be 'auto'
        Should -Invoke Get-TidyNotesFragment -ModuleName TidyNotes -Times 3 -Exactly -ParameterFilter { -not $Thinking }
    }
}
