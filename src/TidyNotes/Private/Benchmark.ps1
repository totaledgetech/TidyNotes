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
    Picks, per stage, the fastest model that reaches a quality bar (90% for capture, 80% for tidy).
    If none reaches it, picks the most accurate one and says so.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results)

    $bars = @{ Capture = 0.9; Tidy = 0.8 }
    foreach ($stage in 'Capture', 'Tidy') {
        $rows = @($Results | Where-Object { $_.Stage -eq $stage -and $_.Status -eq 'Ok' })
        if ($rows.Count -eq 0) { continue }

        $good = @($rows | Where-Object { $_.Score -ge $bars[$stage] } | Sort-Object AvgSeconds)
        if ($good.Count -gt 0) {
            [pscustomobject]@{ Stage = $stage; Model = $good[0].Model; MetBar = $true; Score = $good[0].Score; AvgSeconds = $good[0].AvgSeconds }
        }
        else {
            $best = $rows | Sort-Object @{ Expression = 'Score'; Descending = $true }, AvgSeconds | Select-Object -First 1
            [pscustomobject]@{ Stage = $stage; Model = $best.Model; MetBar = $false; Score = $best.Score; AvgSeconds = $best.AvgSeconds }
        }
    }
}
