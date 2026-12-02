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

        Treat small differences as noise. Borderline samples can flip between sessions even at temperature 0,
        and in one session a model usually gives the same answer every time, so -Repeat mostly confirms
        timings rather than adding confidence (each repeat uses a different, fixed sample order, and the
        report lists any sample that was not always right). What builds confidence is the number of
        different samples: a recommendation based on fewer than 20 tidy samples or 5 capture samples
        (which includes -Quick) is marked provisional. Compare models in the same run.

        Thinking models (qwen3, gemma4 and others) reason before answering, which is slower. Use
        -Thinking Auto, Off to test both ways in one run and see whether thinking is worth its time.

        Your settings are not changed. Models run one after another; the first request to each model is
        timed as its load time and is not part of the averages.
    .PARAMETER Model
        Models to test. Default: the models in your config. Tab completion lists the installed ones.
    .PARAMETER Stage
        Capture, Tidy or Both (default).
    .PARAMETER Quick
        A smaller sample set for a fast check.
    .PARAMETER Repeat
        Run every sample this many times, each time in a different order. Mainly useful for steadier
        timings and for spotting samples that are not always right.
    .PARAMETER Thinking
        Auto and/or Off. With both, every model is tested both ways. Omit it to test with the
        CaptureThinking / TidyThinking settings you have configured.
    .PARAMETER PassThru
        Return the result objects instead of printing a report.
    .EXAMPLE
        Test-TidyNotesModel -Model gemma3:4b, qwen3.8:27b -Repeat 3
    .EXAMPLE
        Test-TidyNotesModel -Model gemma4:12b-it-q4_K_M -Thinking Auto, Off -Repeat 3
    #>
    [CmdletBinding()]
    param(
        [string[]]$Model,
        [ValidateSet('Capture', 'Tidy', 'Both')][string]$Stage = 'Both',
        [ValidateRange(1, 10)][int]$Repeat = 1,
        [switch]$Quick,
        [ValidateSet('Auto', 'Off')][string[]]$Thinking,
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
    $modes = if ($Thinking) { @($Thinking | Select-Object -Unique) } else { @('Config') }

    $health = Test-TidyNotesOllama -Stage Capture
    if (-not $health.Reachable) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($health.Message), 'OllamaUnreachable', 'ConnectionError', $null))
        return
    }

    $installed    = @(Get-TidyNotesInstalledModel)
    $captureCases = @(Get-TidyNotesBenchmarkCaptureCase | Where-Object { -not $Quick -or $_.Quick })
    $tidyCases    = @(Get-TidyNotesBenchmarkTidyCase | Where-Object { -not $Quick -or $_.Quick })
    $index        = @(Get-TidyNotesBenchmarkIndex)
    $stages       = @(if ($Stage -eq 'Both') { 'Capture', 'Tidy' } else { $Stage })

    $say = { param($Text, $Color = 'Gray') if (-not $PassThru) { Write-Host $Text -ForegroundColor $Color } }
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($name in $Model) {
        $entry = $installed | Where-Object { $_.Name -eq $name -or $_.Name -eq "${name}:latest" } | Select-Object -First 1

        if (-not $entry) {
            foreach ($s in $stages) {
                $results.Add([pscustomobject]@{
                        Model = $name; Thinking = $null; Stage = $s; Status = 'NotInstalled'; Score = 0.0; Passed = 0; Total = 0; Runs = 0
                        AvgSeconds = $null; TotalSeconds = $null; LoadSeconds = $null; SizeGB = $null
                        Failures = @("Not installed. Run: ollama pull $name"); CaseReliability = @()
                    })
            }
            & $say "$name  not installed (ollama pull $name)" Yellow
            continue
        }

        & $say "`n$name ($($entry.SizeGB) GB)" Cyan

        # The first request loads the model into memory: time it on its own.
        $load = [System.Diagnostics.Stopwatch]::StartNew()
        try { $null = Invoke-TidyNotesLlm -Stage Capture -Model $name -Thinking Off -Prompt 'Reply with the single word: ready' -TimeoutSec 600 }
        catch {
            foreach ($s in $stages) {
                $results.Add([pscustomobject]@{
                        Model = $name; Thinking = $null; Stage = $s; Status = 'Error'; Score = 0.0; Passed = 0; Total = 0; Runs = 0
                        AvgSeconds = $null; TotalSeconds = $null; LoadSeconds = $null; SizeGB = $entry.SizeGB
                        Failures = @($_.Exception.Message); CaseReliability = @()
                    })
            }
            & $say "  could not run: $($_.Exception.Message)" Red
            continue
        }
        $loadSeconds = [math]::Round($load.Elapsed.TotalSeconds, 1)
        & $say "  loaded in $loadSeconds s" DarkGray

        foreach ($mode in $modes) {
            if ($mode -ne 'Config') { & $say "  thinking: $($mode.ToLower())" DarkGray }
            foreach ($s in $stages) {
                $cases = if ($s -eq 'Capture') { $captureCases } else { $tidyCases }
                $row = Measure-TidyNotesModelStage -Model $name -Stage $s -Cases $cases -Index $index `
                    -Repeat $Repeat -Thinking $mode -Say $say
                $row.LoadSeconds = $loadSeconds
                $row.SizeGB = $entry.SizeGB
                $results.Add($row)
            }
        }
    }

    if ($PassThru) { return $results.ToArray() }
    if ($results.Count -eq 0) { return }

    Write-Host "`nResults" -ForegroundColor Cyan
    ($results | Format-Table Model,
        @{ Label = 'Think'; Expression = { $_.Thinking } },
        Stage,
        @{ Label = 'Score'; Expression = { if ($_.Status -eq 'Ok') { '{0:P0}' -f $_.Score } else { $_.Status } }; Align = 'Right' },
        @{ Label = 'Passed'; Expression = { if ($_.Status -eq 'Ok') { "$($_.Passed)/$($_.Total)" } }; Align = 'Right' },
        @{ Label = 'Avg s'; Expression = { $_.AvgSeconds }; Align = 'Right' },
        @{ Label = 'Load s'; Expression = { $_.LoadSeconds }; Align = 'Right' },
        @{ Label = 'GB'; Expression = { $_.SizeGB }; Align = 'Right' } -AutoSize | Out-String -Width 200).TrimEnd() | Write-Host

    # Which samples were not always right: this is the variation a single score hides.
    $shaky = @($results | Where-Object { $_.Status -eq 'Ok' -and @($_.CaseReliability | Where-Object { $_.Right -lt $_.Runs }).Count -gt 0 })
    if ($shaky.Count -gt 0) {
        Write-Host "`nSamples that were not always right (right / runs):" -ForegroundColor Yellow
        foreach ($row in $shaky) {
            $parts = $row.CaseReliability | Where-Object { $_.Right -lt $_.Runs } | ForEach-Object { "$($_.Case) $($_.Right)/$($_.Runs)" }
            Write-Host ("  {0} ({1}), {2}: {3}" -f $row.Model, $row.Thinking, $row.Stage.ToLower(), ($parts -join ', ')) -ForegroundColor Yellow
        }
    }

    Write-Host ''
    foreach ($pick in @(Get-TidyNotesModelRecommendation -Results $results.ToArray())) {
        $line = "{0,-8} {1} (thinking {2})  {3:P0}, {4} s each" -f $pick.Stage, $pick.Model, $pick.Thinking, $pick.Score, $pick.AvgSeconds
        if (-not $pick.MetBar) { Write-Host "Best so far  $line  (below the quality bar, so try another model)" -ForegroundColor Yellow }
        elseif ($pick.Provisional) { Write-Host "Provisional  $line  (only $($pick.Samples) samples, so one sample moves the score about $([math]::Round(100 / $pick.Samples)) points)" -ForegroundColor Yellow }
        else { Write-Host "Recommended  $line" -ForegroundColor Green }
    }
    Write-Host "`nTo use a model:  Set-TidyNotesConfig -Name CaptureModel -Value <model>   (or TidyModel)" -ForegroundColor DarkGray
    Write-Host 'To turn thinking off:  Set-TidyNotesConfig -Name CaptureThinking -Value off   (or TidyThinking)' -ForegroundColor DarkGray
    Write-Host 'Why a check failed: run again with -PassThru and look at the Failures property.' -ForegroundColor DarkGray
}
