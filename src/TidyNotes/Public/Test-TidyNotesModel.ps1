function Test-TidyNotesModel {
    <#
    .SYNOPSIS
        Measures how well, and how fast, local models do TidyNotes' two jobs, so you can choose one with data.
    .DESCRIPTION
        Runs the same fixed samples through each model:
          Capture  messy pasted text: does it keep the commands and facts, drop the noise, stay well formed?
          Tidy     does the real filing logic put 10 snippets into the right note (or a new one)?
        Capture is scored by plain checks passed. Tidy is scored by correct decisions. A wrong tidy
        decision is either a Duplicate (a new note although one existed) or Misfiled (the wrong note).
        Your settings are not changed. Models run one after another; the first request to each model
        is timed separately as its load time and is not part of the averages.
        Ends with a recommendation: the fastest model that reaches the quality bar for each stage.
    .PARAMETER Model
        Models to test. Default: the models in your config. Tab completion lists the installed ones.
    .PARAMETER Stage
        Capture, Tidy or Both (default).
    .PARAMETER Quick
        A smaller sample set for a fast check.
    .PARAMETER Repeat
        Run every sample this many times. Small models can answer differently from run to run,
        so 3 gives a truer picture.
    .PARAMETER PassThru
        Return the result objects instead of printing a report.
    .EXAMPLE
        Test-TidyNotesModel -Model gemma3:4b, qwen3.8:27b -Repeat 3
    #>
    [CmdletBinding()]
    param(
        [string[]]$Model,
        [ValidateSet('Capture', 'Tidy', 'Both')][string]$Stage = 'Both',
        [ValidateRange(1, 10)][int]$Repeat = 1,
        [switch]$Quick,
        [switch]$PassThru
    )

    $config = Get-TidyNotesConfig
    if (-not $Model) {
        $Model = @(switch ($Stage) {
                'Capture' { $config.CaptureModel }
                'Tidy'    { $config.TidyModel }
                default   { $config.CaptureModel; $config.TidyModel }
            }) | Select-Object -Unique
    }

    $health = Test-TidyNotesOllama -Stage Capture
    if (-not $health.Reachable) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($health.Message), 'OllamaUnreachable', 'ConnectionError', $null))
        return
    }

    $installed = @(Get-TidyNotesInstalledModel)
    $captureCases = @(Get-TidyNotesBenchmarkCaptureCase | Where-Object { -not $Quick -or $_.Quick })
    $tidyCases    = @(Get-TidyNotesBenchmarkTidyCase | Where-Object { -not $Quick -or $_.Quick })
    $index        = @(Get-TidyNotesBenchmarkIndex)

    $say = { param($Text, $Color = 'Gray') if (-not $PassThru) { Write-Host $Text -ForegroundColor $Color } }
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($name in $Model) {
        $entry = $installed | Where-Object { $_.Name -eq $name -or $_.Name -eq "${name}:latest" } | Select-Object -First 1
        $stages = @(if ($Stage -eq 'Both') { 'Capture', 'Tidy' } else { $Stage })

        if (-not $entry) {
            foreach ($s in $stages) {
                $results.Add([pscustomobject]@{
                        Model = $name; Stage = $s; Status = 'NotInstalled'; Score = 0.0; Passed = 0; Total = 0
                        AvgSeconds = $null; TotalSeconds = $null; LoadSeconds = $null; SizeGB = $null
                        Failures = @("Not installed. Run: ollama pull $name")
                    })
            }
            & $say "$name  not installed (ollama pull $name)" Yellow
            continue
        }

        & $say "`n$name ($($entry.SizeGB) GB)" Cyan

        # The first request loads the model into memory: time it on its own.
        $load = [System.Diagnostics.Stopwatch]::StartNew()
        try { $null = Invoke-TidyNotesLlm -Stage Capture -Model $name -Prompt 'Reply with the single word: ready' -TimeoutSec 600 }
        catch {
            foreach ($s in $stages) {
                $results.Add([pscustomobject]@{
                        Model = $name; Stage = $s; Status = 'Error'; Score = 0.0; Passed = 0; Total = 0
                        AvgSeconds = $null; TotalSeconds = $null; LoadSeconds = $null; SizeGB = $entry.SizeGB
                        Failures = @($_.Exception.Message)
                    })
            }
            & $say "  could not run: $($_.Exception.Message)" Red
            continue
        }
        $loadSeconds = [math]::Round($load.Elapsed.TotalSeconds, 1)
        & $say "  loaded in $loadSeconds s" DarkGray

        if ('Capture' -in $stages) {
            $passed = 0; $total = 0; $seconds = [System.Collections.Generic.List[double]]::new(); $failures = [System.Collections.Generic.List[string]]::new()
            foreach ($run in 1..$Repeat) {
                foreach ($case in $captureCases) {
                    $watch = [System.Diagnostics.Stopwatch]::StartNew()
                    $fragment = $null; $failure = $null
                    try { $fragment = Get-TidyNotesFragment -Text $case.Text -Stage Capture -Model $name }
                    catch { $failure = $_.Exception.Message }
                    $watch.Stop()

                    $score = Measure-TidyNotesCaptureCase -Case $case -Fragment $fragment -Failure $failure
                    $passed += $score.Passed; $total += $score.Total; $seconds.Add($watch.Elapsed.TotalSeconds)
                    foreach ($check in ($score.Checks | Where-Object { -not $_.Passed })) {
                        $failures.Add("$($case.Name): $(if ($failure -and $check.Name -eq 'produced a usable note') { $failure } else { $check.Name })")
                    }
                    $mark = if ($score.Passed -eq $score.Total) { 'ok' } else { 'x ' }
                    & $say ("  capture  {0,-22} {1}  {2}/{3} checks  {4:N1} s" -f $case.Name, $mark, $score.Passed, $score.Total, $watch.Elapsed.TotalSeconds) $(if ($mark -eq 'ok') { 'Gray' } else { 'Yellow' })
                }
            }
            $results.Add([pscustomobject]@{
                    Model = $name; Stage = 'Capture'; Status = 'Ok'
                    Score = [math]::Round($passed / [math]::Max(1, $total), 3); Passed = $passed; Total = $total
                    AvgSeconds = [math]::Round(($seconds | Measure-Object -Average).Average, 1)
                    TotalSeconds = [math]::Round(($seconds | Measure-Object -Sum).Sum, 1)
                    LoadSeconds = $loadSeconds; SizeGB = $entry.SizeGB; Failures = $failures.ToArray()
                })
        }

        if ('Tidy' -in $stages) {
            $correct = 0; $total = 0; $seconds = [System.Collections.Generic.List[double]]::new(); $failures = [System.Collections.Generic.List[string]]::new()
            foreach ($run in 1..$Repeat) {
                foreach ($case in $tidyCases) {
                    $watch = [System.Diagnostics.Stopwatch]::StartNew()
                    $decision = $null; $failure = $null
                    try {
                        $fragment = [pscustomobject]@{ Heading = $case.Heading; Body = $case.Body }
                        $decision = Get-TidyNotesFilingDecision -Fragment $fragment -Index $index -NotesDir 'Bench' -Model $name
                    }
                    catch { $failure = $_.Exception.Message }
                    $watch.Stop()

                    $score = Measure-TidyNotesTidyCase -Case $case -Decision $decision -Failure $failure
                    $total++; $seconds.Add($watch.Elapsed.TotalSeconds)
                    if ($score.Outcome -eq 'Correct') { $correct++ }
                    else { $failures.Add("$($case.Name): $($score.Outcome) (expected $($case.Expect), got $(if ($score.Got) { $score.Got } else { $failure }))") }
                    & $say ("  tidy     {0,-22} {1,-9} expected {2,-10} got {3,-10} {4:N1} s" -f $case.Name, $score.Outcome, $case.Expect, $score.Got, $watch.Elapsed.TotalSeconds) $(if ($score.Outcome -eq 'Correct') { 'Gray' } else { 'Yellow' })
                }
            }
            $results.Add([pscustomobject]@{
                    Model = $name; Stage = 'Tidy'; Status = 'Ok'
                    Score = [math]::Round($correct / [math]::Max(1, $total), 3); Passed = $correct; Total = $total
                    AvgSeconds = [math]::Round(($seconds | Measure-Object -Average).Average, 1)
                    TotalSeconds = [math]::Round(($seconds | Measure-Object -Sum).Sum, 1)
                    LoadSeconds = $loadSeconds; SizeGB = $entry.SizeGB; Failures = $failures.ToArray()
                })
        }
    }

    if ($PassThru) { return $results.ToArray() }
    if ($results.Count -eq 0) { return }

    Write-Host "`nResults" -ForegroundColor Cyan
    ($results | Format-Table Model, Stage,
        @{ Label = 'Score'; Expression = { if ($_.Status -eq 'Ok') { '{0:P0}' -f $_.Score } else { $_.Status } }; Align = 'Right' },
        @{ Label = 'Passed'; Expression = { if ($_.Status -eq 'Ok') { "$($_.Passed)/$($_.Total)" } }; Align = 'Right' },
        @{ Label = 'Avg s'; Expression = { $_.AvgSeconds }; Align = 'Right' },
        @{ Label = 'Load s'; Expression = { $_.LoadSeconds }; Align = 'Right' },
        @{ Label = 'GB'; Expression = { $_.SizeGB }; Align = 'Right' } -AutoSize | Out-String -Width 200).TrimEnd() | Write-Host

    Write-Host ''
    foreach ($pick in @(Get-TidyNotesModelRecommendation -Results $results.ToArray())) {
        $line = "{0,-8} {1}  ({2:P0}, {3} s each)" -f $pick.Stage, $pick.Model, $pick.Score, $pick.AvgSeconds
        if ($pick.MetBar) { Write-Host "Recommended  $line" -ForegroundColor Green }
        else { Write-Host "Best so far  $line  (below the quality bar, so try another model)" -ForegroundColor Yellow }
    }
    Write-Host "`nTo use a model:  Set-TidyNotesConfig -Name CaptureModel -Value <model>   (or TidyModel)" -ForegroundColor DarkGray
    Write-Host 'Why a check failed: run again with -PassThru and look at the Failures property.' -ForegroundColor DarkGray
}
