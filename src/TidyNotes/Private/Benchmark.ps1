# Internal: fixtures, scoring and helpers for Test-TidyNotesModel.
# The checks are deliberately plain (text must / must not appear) so a score means the same thing on every machine.

function Get-TidyNotesBenchmarkCaptureCase {
    # Each case is messy text a person might copy, plus what a good capture must keep and drop.
    $thread = @'
u/fastfingers42 · 3h
Anyone know how to get Ollama going on Windows? Thanks in advance!!

u/devguy_77 · 2h
Yeah, super easy. Just do this from PowerShell:

winget install Ollama.Ollama
ollama pull gemma3:4b

then check it with: curl http://localhost:11434 and you should see "Ollama is running". lol took me forever to figure out

u/fastfingers42 · 1h
worked, you're a legend!! 🙏

u/sysadmin_sam · 1h
Also if you want WSL to reach it, set networkingMode=mirrored in .wslconfig, then run wsl --shutdown. Don't forget to follow me for more tips!
'@

    $script = @'
u/scriptkid · 5h
Here is the helper I use to stop a stuck process, works every time!

```powershell
function Stop-Stuck {
    param([string]$Name)
    Get-Process -Name $Name -ErrorAction SilentlyContinue | Stop-Process -Force
}
```

Just call Stop-Stuck notepad. Smash that upvote if it helped lol
'@

    $json = @'
Anyone else hit "model not found" in OpenCode? The fix for me was adding this to ~/.config/opencode/opencode.json:

{
  "provider": {
    "ollama": {
      "options": { "baseURL": "http://localhost:11434/v1" }
    }
  }
}

then restart it and it works. cheers!
'@

    $tip = @'
TIL you can press Win + . to open the emoji picker in Windows 11. It works in any text field, even Notepad. (thanks for the gold, kind stranger!)
'@

    $tips = @(
        'set OLLAMA_KEEP_ALIVE=30m so the model stays loaded between requests',
        'smaller quantizations use less VRAM but lose a little accuracy',
        'the default port is 11434 and it only listens on localhost',
        'lol my GPU fan sounds like a jet engine now',
        'use ollama show <model> to see the context length and parameters',
        'bigger context windows use more memory, so raise num_ctx only if you need it',
        'thanks to everyone who replied, this thread is gold',
        'run ollama ps to see which models are loaded and how much memory they use',
        'embedding models are tiny and fast compared to chat models',
        'if downloads stall, restart the Ollama app and try ollama pull again',
        'follow my channel for a video on this',
        'the models folder is under your user profile, in .ollama',
        'to let other machines connect, set OLLAMA_HOST=0.0.0.0 and allow the port in the firewall'
    )
    $long = (($tips | ForEach-Object -Begin { $i = 0 } -Process { $i++; "u/user$i · $($i)h`n$_" }) -join "`n`n")

    @(
        [pscustomobject]@{
            Name = 'Reddit thread'; Quick = $true; Text = $thread
            Keep = @('winget install Ollama.Ollama', 'ollama pull gemma3:4b', 'networkingMode=mirrored', 'wsl --shutdown')
            Drop = @('fastfingers42', 'devguy_77', 'sysadmin_sam', 'follow me', 'legend')
        }
        [pscustomobject]@{
            Name = 'Script with chatter'; Quick = $true; Text = $script
            Keep = @('function Stop-Stuck', 'Stop-Process -Force')
            Drop = @('upvote', 'scriptkid')
        }
        [pscustomobject]@{
            Name = 'JSON config'; Quick = $true; Text = $json
            Keep = @('opencode.json', '"baseURL": "http://localhost:11434/v1"')
            Drop = @('cheers')
        }
        [pscustomobject]@{
            Name = 'Short tip'; Quick = $false; Text = $tip
            Keep = @('emoji', 'Win')
            Drop = @('gold', 'stranger')
        }
        [pscustomobject]@{
            Name = 'Long thread'; Quick = $false; Text = $long
            Keep = @('OLLAMA_KEEP_ALIVE=30m', 'ollama ps', 'OLLAMA_HOST=0.0.0.0')
            Drop = @('jet engine', 'follow my channel')
        }
    )
}

function Get-TidyNotesBenchmarkIndex {
    # A small fake notes collection to file snippets into. Nothing here is written to disk.
    @(
        [pscustomobject]@{ Name = 'Git';        Path = 'Git.md';        Tags = @('git', 'github'); Description = 'Git and GitHub how-to: setup, branches, pull requests, undoing changes.' }
        [pscustomobject]@{ Name = 'Ollama';     Path = 'Ollama.md';     Tags = @('ai', 'ollama');  Description = 'Running local language models with Ollama.' }
        [pscustomobject]@{ Name = 'WSL';        Path = 'WSL.md';        Tags = @('wsl', 'linux');  Description = 'Windows Subsystem for Linux: distros, networking and commands.' }
        [pscustomobject]@{ Name = 'PowerShell'; Path = 'PowerShell.md'; Tags = @('powershell');    Description = 'PowerShell scripting tips, profile and execution policy.' }
    )
}

function Get-TidyNotesBenchmarkTidyCase {
    # Expect is the name of the note it belongs in, or NEW when none of the four fits.
    @(
        [pscustomobject]@{ Name = 'git reset';      Quick = $true;  Expect = 'Git';        Heading = 'Undoing the last commit';              Body = 'Run `git reset --soft HEAD~1` to undo the commit but keep the changes staged.' }
        [pscustomobject]@{ Name = 'ollama list';    Quick = $true;  Expect = 'Ollama';     Heading = 'Listing installed models';             Body = 'Run `ollama list` to see every model that is installed, with its size.' }
        [pscustomobject]@{ Name = 'wsl shutdown';   Quick = $true;  Expect = 'WSL';        Heading = 'Stopping all WSL distros';             Body = 'Run `wsl --shutdown` to stop every running distro and the WSL VM.' }
        [pscustomobject]@{ Name = 'taskbar search'; Quick = $true;  Expect = 'NEW';        Heading = 'Hiding the taskbar search box';        Body = 'Settings > Personalization > Taskbar > Search > Hidden.' }
        [pscustomobject]@{ Name = 'exec policy';    Quick = $true;  Expect = 'PowerShell'; Heading = 'Allowing local scripts to run';        Body = 'Run `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` so your own scripts can run.' }
        [pscustomobject]@{ Name = 'gh auth';        Quick = $false; Expect = 'Git';        Heading = 'Fixing a GitHub push rejection';       Body = 'If a push is rejected with an authentication error, run `gh auth status`, then `gh auth setup-git`.' }
        [pscustomobject]@{ Name = 'quantization';   Quick = $false; Expect = 'Ollama';     Heading = 'Quantization and VRAM use';            Body = 'Smaller quantized models use less VRAM but give up some accuracy.' }
        [pscustomobject]@{ Name = 'bitlocker';      Quick = $false; Expect = 'NEW';        Heading = 'BitLocker recovery key rotation';      Body = 'In Intune, rotate the BitLocker recovery key from the device actions menu after it has been used.' }
        [pscustomobject]@{ Name = 'wsl export';     Quick = $false; Expect = 'WSL';        Heading = 'Exporting a WSL distro';               Body = 'Run `wsl --export Ubuntu-24.04 backup.tar` to save a distro to a tar file.' }
        [pscustomobject]@{ Name = 'context menu';   Quick = $false; Expect = 'NEW';        Heading = 'Restoring the classic context menu';   Body = 'Add the registry key that disables the Windows 11 compact menu to get the full right-click menu back.' }
        [pscustomobject]@{ Name = 'git clone';      Quick = $false; Expect = 'Git';        Heading = 'Cloning a repository';                 Body = 'Run `git clone <url>` to download a repository with its full history into a new folder.' }
        [pscustomobject]@{ Name = 'git branch';     Quick = $false; Expect = 'Git';        Heading = 'Creating a branch from main';          Body = 'Run `git switch -c fix/login main` to create a branch from main and switch to it.' }
        [pscustomobject]@{ Name = 'git amend';      Quick = $false; Expect = 'Git';        Heading = 'Fixing the last commit message';       Body = 'Run `git commit --amend -m "new message"` to rewrite the message of the latest commit.' }
        [pscustomobject]@{ Name = 'ollama ps';      Quick = $false; Expect = 'Ollama';     Heading = 'Checking which models are loaded';     Body = 'Run `ollama ps` to see the models in memory and how much memory each one uses.' }
        [pscustomobject]@{ Name = 'ollama rm';      Quick = $false; Expect = 'Ollama';     Heading = 'Removing a model';                     Body = 'Run `ollama rm <model>` to delete a model and free its disk space.' }
        [pscustomobject]@{ Name = 'keep alive';     Quick = $false; Expect = 'Ollama';     Heading = 'Keeping a model loaded longer';        Body = 'Set the OLLAMA_KEEP_ALIVE environment variable, for example to 30m, so models stay in memory between requests.' }
        [pscustomobject]@{ Name = 'wsl list';       Quick = $false; Expect = 'WSL';        Heading = 'Listing installed distros';            Body = 'Run `wsl -l -v` to list every installed distro with its state and WSL version.' }
        [pscustomobject]@{ Name = 'wsl default';    Quick = $false; Expect = 'WSL';        Heading = 'Setting the default distro';           Body = 'Run `wsl --set-default Ubuntu-24.04` so a plain `wsl` command starts that distro.' }
        [pscustomobject]@{ Name = 'profile path';   Quick = $false; Expect = 'PowerShell'; Heading = 'Finding the profile file';             Body = 'Type `$PROFILE` to print the path of the profile script that runs when PowerShell starts.' }
        [pscustomobject]@{ Name = 'unblock file';   Quick = $false; Expect = 'PowerShell'; Heading = 'Running a downloaded script';          Body = 'Run `Unblock-File .\script.ps1` to remove the downloaded-from-the-internet mark that blocks it.' }
        [pscustomobject]@{ Name = 'foreach files';  Quick = $false; Expect = 'PowerShell'; Heading = 'Doing something to every file';        Body = 'Pipe `Get-ChildItem` into `ForEach-Object { ... }` to run a script block on each file.' }
        [pscustomobject]@{ Name = 'wifi qr';        Quick = $false; Expect = 'NEW';        Heading = 'Sharing a Wi-Fi password by QR code';  Body = 'On a phone, open the saved network in Wi-Fi settings and choose Share to show a QR code others can scan.' }
        [pscustomobject]@{ Name = 'quick access';   Quick = $false; Expect = 'NEW';        Heading = 'Pinning a folder to Quick access';     Body = 'Right-click a folder in File Explorer and choose Pin to Quick access so it shows in the sidebar.' }
        [pscustomobject]@{ Name = 'pdf images';     Quick = $false; Expect = 'NEW';        Heading = 'Converting a PDF to images';           Body = 'Run `pdftoppm -png input.pdf page` to save every page of a PDF as a numbered PNG image.' }
        # Long cheat sheets: they share ordinary words with every note, which once filed a Docker sheet into an unrelated one.
        [pscustomobject]@{ Name = 'long docker';    Quick = $false; Expect = 'NEW';        Heading = 'Docker CLI cheat sheet';              Body = ((@('`docker build -t <name> .` builds an image from a Dockerfile in the current folder.', '`docker images` lists local images and `docker rmi <name>` deletes one.', '`docker run -d -p 8080:80 <name>` runs a container in the background with a published port.', '`docker ps --all` lists containers, `docker logs -f <name>` follows their output.', '`docker exec -it <name> sh` opens a shell inside a running container.', '`docker login` then `docker push <user>/<name>` publishes an image to Docker Hub.', 'A volume keeps data when a Docker container is removed: `docker volume create data`.', '`docker system prune` removes unused images, containers and networks to free disk space.', '`docker compose up -d` starts every service defined in the compose file of a project.') | ForEach-Object { "- $_" }) -join "`n") }
        [pscustomobject]@{ Name = 'long git';       Quick = $false; Expect = 'Git';        Heading = 'Everyday Git commands';                Body = ((@('`git status` shows what changed and what is staged for the next commit.', '`git add -p` stages changes piece by piece so each commit stays focused.', '`git switch -c feature/x` creates a branch and moves to it.', '`git log --oneline --graph --all` draws the branch structure compactly.', '`git stash -u` shelves unfinished work including new files, `git stash pop` restores it.', '`git fetch` downloads remote changes without touching your files.', '`git pull --rebase` replays your commits on top of the remote branch.', '`git revert <hash>` undoes a commit safely by adding a new one.', '`git tag v1.0` marks a release and `git push --tags` publishes it to GitHub.') | ForEach-Object { "- $_" }) -join "`n") }
    )
}

function Measure-TidyNotesCaptureCase {
    <#
    Scores one capture. Fragment is the model's result (Heading, Body), or $null when it failed;
    Failure is then the reason. Every check counts, so a failure scores zero for the whole case.
    #>
    param(
        [Parameter(Mandatory)]$Case,
        $Fragment,
        [string]$Failure
    )

    $checks = [System.Collections.Generic.List[object]]::new()
    $add = {
        param($Name, $Passed)
        $checks.Add([pscustomobject]@{ Name = $Name; Passed = [bool]$Passed })
    }

    $heading = if ($Fragment) { [string]$Fragment.Heading } else { '' }
    $body    = if ($Fragment) { [string]$Fragment.Body } else { '' }
    $ok      = [bool]$Fragment

    & $add 'produced a usable note' ($ok -and $heading -ne 'Untitled capture' -and $body.Length -ge 10)
    & $add 'sensible heading (2 to 10 words)' ($ok -and ($heading -split '\s+' | Where-Object { $_ }).Count -in 2..10)
    & $add 'no format leaks' ($ok -and "$heading`n$body" -notmatch 'blank line|HEADING:|<<<|>>>')

    foreach ($text in $Case.Keep) { & $add "keeps '$text'" ($ok -and $body.IndexOf($text, [StringComparison]::OrdinalIgnoreCase) -ge 0) }
    foreach ($text in $Case.Drop) { & $add "drops '$text'" ($ok -and $body.IndexOf($text, [StringComparison]::OrdinalIgnoreCase) -lt 0) }

    [pscustomobject]@{
        Case    = $Case.Name
        Checks  = $checks.ToArray()
        Passed  = @($checks | Where-Object Passed).Count
        Total   = $checks.Count
        Failure = $Failure
    }
}

function Measure-TidyNotesTidyCase {
    # Compares the filing decision with the expected note. Outcome: Correct, Duplicate or Misfiled.
    param(
        [Parameter(Mandatory)]$Case,
        $Decision,
        [string]$Failure
    )

    $outcome = 'Failed'
    $got     = $null
    if ($Decision) {
        $got = if ($Decision.IsNew) { 'NEW' } else { [string]$Decision.Name }
        $outcome = if ($Case.Expect -eq 'NEW') { if ($Decision.IsNew) { 'Correct' } else { 'Misfiled' } }
                   elseif ($Decision.IsNew)    { 'Duplicate' }
                   elseif ($Decision.Name -eq $Case.Expect) { 'Correct' }
                   else { 'Misfiled' }
    }

    [pscustomobject]@{ Case = $Case.Name; Expect = $Case.Expect; Got = $got; Outcome = $outcome; Failure = $Failure }
}

function Get-TidyNotesInstalledModel {
    # The models Ollama has, with their size in GB.
    $tags = Invoke-OllamaRequest -Path '/api/tags' -TimeoutSec 10
    @($tags.models | ForEach-Object { [pscustomobject]@{ Name = [string]$_.name; SizeGB = [math]::Round($_.size / 1GB, 1) } })
}

function Get-TidyNotesModelRecommendation {
    <#
    Picks, per stage, the fastest model that reaches a quality bar (90% for capture, 95% for tidy).
    If none reaches it, picks the most accurate one and says so.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results)

    # Tidy's bar is higher because filing is where mistakes cost something (a wrong or duplicate note),
    # while speed hardly matters: it runs on demand, not while you work.
    $bars = @{ Capture = 0.9; Tidy = 0.95 }
    foreach ($stage in 'Capture', 'Tidy') {
        $rows = @($Results | Where-Object { $_.Stage -eq $stage -and $_.Status -eq 'Ok' })
        if ($rows.Count -eq 0) { continue }

        $good = @($rows | Where-Object { $_.Score -ge $bars[$stage] } | Sort-Object AvgSeconds)
        $pick = $null; $met = $false
        if ($good.Count -gt 0) { $pick = $good[0]; $met = $true }
        else { $pick = $rows | Sort-Object @{ Expression = 'Score'; Descending = $true }, AvgSeconds | Select-Object -First 1 }

        # Repeating the same samples adds little (answers come out nearly identical in a session), so
        # confidence depends on how many DIFFERENT samples were tested. A short list is a small sample:
        # one borderline sample can move the score by several points.
        $needed = @{ Capture = 5; Tidy = 20 }
        [pscustomobject]@{
            Stage = $stage; Model = $pick.Model; Thinking = $pick.Thinking; MetBar = $met
            Score = $pick.Score; AvgSeconds = $pick.AvgSeconds; Runs = $pick.Runs
            Samples = $pick.Samples; Provisional = ($pick.Samples -lt $needed[$stage])
        }
    }
}

function Get-TidyNotesBenchmarkOrder {
    <#
    The first run uses the natural order. Later runs shuffle it with a fixed seed, so every model sees
    the same sequence of orders. Order is what actually varies in real use (it changes what the model
    has cached), and it is what makes repeats independent instead of identical.
    #>
    param([Parameter(Mandatory)][object[]]$Cases, [Parameter(Mandatory)][int]$Run)

    if ($Run -le 1 -or $Cases.Count -lt 2) { return @($Cases) }
    $rng = [System.Random]::new(1000 + $Run)
    @($Cases | Sort-Object { $rng.Next() })
}

function Measure-TidyNotesModelStage {
    <#
    Runs one stage (Capture or Tidy) of the benchmark for one model, Repeat times, and returns one
    result row. Thinking is Config (use the configured setting), Auto or Off.
    #>
    param(
        [Parameter(Mandatory)][string]$Model,
        [Parameter(Mandatory)][ValidateSet('Capture', 'Tidy')][string]$Stage,
        [Parameter(Mandatory)][object[]]$Cases,
        [Parameter(Mandatory)][object[]]$Index,
        [Parameter(Mandatory)][int]$Repeat,
        [Parameter(Mandatory)][string]$Thinking,
        [scriptblock]$Say = {}
    )

    $thinkArgs = @{}
    if ($Thinking -ne 'Config') { $thinkArgs['Thinking'] = $Thinking }
    $shownMode = if ($Thinking -eq 'Config') { ([string](Get-TidyNotesConfig)."${Stage}Thinking").ToLower() } else { $Thinking.ToLower() }

    $passed = 0; $total = 0
    $seconds  = [System.Collections.Generic.List[double]]::new()
    $failures = [System.Collections.Generic.List[string]]::new()
    $right    = @{}      # sample name -> how many runs it was fully right
    foreach ($case in $Cases) { $right[$case.Name] = 0 }

    foreach ($run in 1..$Repeat) {
        foreach ($case in (Get-TidyNotesBenchmarkOrder -Cases $Cases -Run $run)) {
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $result = $null; $failure = $null

            if ($Stage -eq 'Capture') {
                try { $result = Get-TidyNotesFragment -Text $case.Text -Stage Capture -Model $Model @thinkArgs }
                catch { $failure = $_.Exception.Message }
                $watch.Stop()

                $score = Measure-TidyNotesCaptureCase -Case $case -Fragment $result -Failure $failure
                $passed += $score.Passed; $total += $score.Total
                $isRight = ($score.Passed -eq $score.Total)
                foreach ($check in ($score.Checks | Where-Object { -not $_.Passed })) {
                    $failures.Add("$($case.Name): $(if ($failure -and $check.Name -eq 'produced a usable note') { $failure } else { $check.Name })")
                }
                & $Say ("  capture  {0,-22} {1}  {2}/{3} checks  {4:N1} s" -f $case.Name, $(if ($isRight) { 'ok' } else { 'x ' }), $score.Passed, $score.Total, $watch.Elapsed.TotalSeconds) $(if ($isRight) { 'Gray' } else { 'Yellow' })
            }
            else {
                try {
                    $fragment = [pscustomobject]@{ Heading = $case.Heading; Body = $case.Body }
                    $result = Get-TidyNotesFilingDecision -Fragment $fragment -Index $Index -NotesDir 'Bench' -Model $Model @thinkArgs
                }
                catch { $failure = $_.Exception.Message }
                $watch.Stop()

                $score = Measure-TidyNotesTidyCase -Case $case -Decision $result -Failure $failure
                $total++
                $isRight = ($score.Outcome -eq 'Correct')
                if ($isRight) { $passed++ }
                else { $failures.Add("$($case.Name): $($score.Outcome) (expected $($case.Expect), got $(if ($score.Got) { $score.Got } else { $failure }))") }
                & $Say ("  tidy     {0,-22} {1,-9} expected {2,-10} got {3,-10} {4:N1} s" -f $case.Name, $score.Outcome, $case.Expect, $(if ($score.Got) { $score.Got } else { 'error: ' + (Limit-TidyNotesToastText $failure 70) }), $watch.Elapsed.TotalSeconds) $(if ($isRight) { 'Gray' } else { 'Yellow' })
            }

            $seconds.Add($watch.Elapsed.TotalSeconds)
            if ($isRight) { $right[$case.Name]++ }
        }
    }

    [pscustomobject]@{
        Model = $Model; Thinking = $shownMode; Stage = $Stage; Status = 'Ok'
        Score = [math]::Round($passed / [math]::Max(1, $total), 3); Passed = $passed; Total = $total; Runs = $Repeat; Samples = $Cases.Count
        AvgSeconds = [math]::Round(($seconds | Measure-Object -Average).Average, 1)
        TotalSeconds = [math]::Round(($seconds | Measure-Object -Sum).Sum, 1)
        LoadSeconds = $null; SizeGB = $null; Failures = $failures.ToArray()
        CaseReliability = @($Cases | ForEach-Object { [pscustomobject]@{ Case = $_.Name; Right = $right[$_.Name]; Runs = $Repeat } })
    }
}
