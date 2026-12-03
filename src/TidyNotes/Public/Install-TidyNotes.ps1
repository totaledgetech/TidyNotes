function Install-TidyNotes {
    <#
    .SYNOPSIS
        Sets TidyNotes up on this machine. Safe to run again: anything already in place is left alone.
    .DESCRIPTION
        1. Installs what is missing (Ollama, AutoHotkey, glow, BurntToast; optionally Neovim) with winget.
        2. Chooses and creates your notes folder and saves it in the config.
           (If TidyNotes was downloaded as a ZIP, it also offers to unblock its own files.)
        3. Starts Ollama and pulls the configured models, plus the small embedding model used for search by meaning.
        4. Adds one block to your PowerShell profile that imports the module (notes, editnote, tab completion).
        5. Starts the hotkeys now and at every logon (Win+; captures, Win+Z tidies).
        Use -WhatIf to see what would happen without changing anything.
        Normally run through install.ps1 in the repository root.
    .PARAMETER NotesDir
        Where your notes live. Asked for interactively when omitted (default: the current setting).
    .PARAMETER Yes
        Accept all defaults without asking.
    .EXAMPLE
        .\install.ps1 -NotesDir D:\Notes
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$NotesDir,
        [string]$CaptureModel,
        [string]$TidyModel,
        [string]$EmbeddingModel,
        [switch]$SkipDependencies,
        [switch]$SkipModels,
        [switch]$SkipHotkeys,
        [switch]$SkipProfile,
        [switch]$InstallNeovim,
        [switch]$Yes,
        [Parameter(DontShow)][string]$ProfilePath,
        [Parameter(DontShow)][string]$StartupDir
    )

    $results = [System.Collections.Generic.List[object]]::new()
    $report = {
        param($Step, $Status, $Detail)
        $results.Add([pscustomobject]@{ Step = $Step; Status = $Status; Detail = $Detail })
        Write-TidyNotesStep $Status "$Step $Detail"
    }

    $moduleManifest = Join-Path $script:ModuleRoot 'TidyNotes.psd1'
    $repoRoot       = (Resolve-Path (Join-Path $script:ModuleRoot '..\..')).Path
    if (-not $ProfilePath) { $ProfilePath = $PROFILE.CurrentUserCurrentHost }
    if (-not $StartupDir)  { $StartupDir  = [Environment]::GetFolderPath('Startup') }

    Write-Host "`nTidyNotes setup" -ForegroundColor Cyan
    if (-not $WhatIfPreference -and -not ($SkipDependencies -and $SkipModels)) {
        Write-Host 'On a new computer this can take several minutes, mostly downloading. The screen may sit still: please wait.' -ForegroundColor DarkGray
    }

    # 1. Dependencies -------------------------------------------------------------------------
    # Needed = a failure here is an error; otherwise it is only a warning (glow and Neovim are conveniences).
    $dependencies = @(
        @{ Name = 'Ollama'; Id = 'Ollama.Ollama'; Needed = $true }
    )
    if (-not $SkipHotkeys) { $dependencies += @{ Name = 'AutoHotkey'; Id = 'AutoHotkey.AutoHotkey'; Needed = $true } }
    $dependencies += @{ Name = 'glow'; Id = 'charmbracelet.glow'; Needed = $false }
    if ($InstallNeovim)    { $dependencies += @{ Name = 'Neovim'; Id = 'Neovim.Neovim'; Needed = $false } }

    foreach ($dep in $dependencies) {
        $label = $dep.Name
        if ($SkipDependencies) { & $report $label 'Skipped' '(dependencies skipped)'; continue }

        $found = Test-TidyNotesDependency -Name $dep.Name
        if ($found) { & $report $label 'OK' "found: $found"; continue }

        if (-not $PSCmdlet.ShouldProcess($dep.Id, 'Install with winget')) { & $report $label 'WhatIf' "would install $($dep.Id)"; continue }

        try {
            Write-TidyNotesStep 'Working' "Installing $label with winget, please wait..."
            Install-TidyNotesDependency -Id $dep.Id
            Update-TidyNotesSessionPath
            $found = Test-TidyNotesDependency -Name $dep.Name
            if ($found) { & $report $label 'OK' 'installed' }
            else        { & $report $label 'Warning' 'installed, but not found yet. Open a new terminal and run the installer again.' }
        }
        catch { & $report $label $(if ($dep.Needed) { 'Failed' } else { 'Warning' }) $_.Exception.Message }
    }

    if (-not $SkipDependencies) {
        if (Test-TidyNotesDependency -Name BurntToast) { & $report 'BurntToast' 'OK' 'found' }
        elseif (-not $PSCmdlet.ShouldProcess('BurntToast', 'Install PowerShell module')) { & $report 'BurntToast' 'WhatIf' 'would install the module' }
        else {
            try { Write-TidyNotesStep 'Working' 'Installing BurntToast (notifications), please wait...'; Install-TidyNotesBurntToast; & $report 'BurntToast' 'OK' 'installed' }
            catch { & $report 'BurntToast' 'Warning' "could not install ($($_.Exception.Message)). Notifications will be skipped." }
        }
    }

    # 2. Notes folder and settings ------------------------------------------------------------
    $current = Get-TidyNotesConfig
    if (-not $NotesDir) {
        if ($Yes -or -not [Environment]::UserInteractive) { $NotesDir = $current.NotesDir }
        else {
            $answer = Read-Host "Where should your notes live? [$($current.NotesDir)]"
            $NotesDir = if ($answer.Trim()) { $answer.Trim().Trim('"') } else { $current.NotesDir }
        }
    }
    # Resolve as plain text. PowerShell's own path resolver throws on a drive that does not exist,
    # before we could explain the problem.
    $NotesDir = $NotesDir.Trim()
    if ($NotesDir -match '^~([\\/]|$)') { $NotesDir = Join-Path $HOME $NotesDir.Substring(1).TrimStart('\', '/') }
    if (-not [System.IO.Path]::IsPathRooted($NotesDir)) { $NotesDir = Join-Path (Get-Location).Path $NotesDir }
    $NotesDir = [System.IO.Path]::GetFullPath($NotesDir)

    $root = [System.IO.Path]::GetPathRoot($NotesDir)
    if ($root -and -not (Test-Path -LiteralPath $root)) {
        & $report 'Notes folder' 'Failed' "$root does not exist. Choose another folder with -NotesDir."
        return $results
    }

    if ($PSCmdlet.ShouldProcess($NotesDir, 'Create notes folder and save settings')) {
        if ($NotesDir -ne $current.NotesDir) { Set-TidyNotesConfig -Name NotesDir -Value $NotesDir }
        if ($CaptureModel) { Set-TidyNotesConfig -Name CaptureModel -Value $CaptureModel }
        if ($TidyModel)    { Set-TidyNotesConfig -Name TidyModel -Value $TidyModel }
        if ($EmbeddingModel) { Set-TidyNotesConfig -Name EmbeddingModel -Value $EmbeddingModel }

        $config = Initialize-TidyNotes
        & $report 'Notes folder' 'OK' $config.NotesDir

        # If the notes are ever put under git: never commit raw captures or backups, and keep line endings stable.
        $ignore = Join-Path $config.NotesDir '.gitignore'
        if (-not (Test-Path -LiteralPath $ignore)) {
            [System.IO.File]::WriteAllText($ignore, ".backup/`ninbox.md`n", [System.Text.UTF8Encoding]::new($false))
        }
        $attributes = Join-Path $config.NotesDir '.gitattributes'
        if (-not (Test-Path -LiteralPath $attributes)) {
            [System.IO.File]::WriteAllText($attributes, "* text=auto eol=lf`n", [System.Text.UTF8Encoding]::new($false))
        }
    }
    else { & $report 'Notes folder' 'WhatIf' "would use $NotesDir" }

    # 3. Ollama and models --------------------------------------------------------------------
    if ($SkipModels) { & $report 'Models' 'Skipped' '(models skipped)' }
    elseif (-not $PSCmdlet.ShouldProcess('Ollama', 'Start the server and pull missing models')) { & $report 'Models' 'WhatIf' 'would check Ollama and pull the models' }
    elseif (-not (Test-TidyNotesDependency -Name Ollama)) { & $report 'Models' 'Failed' 'Ollama is not installed, so no models were pulled.' }
    else {
        Write-TidyNotesStep 'Working' 'Checking that Ollama is running, please wait (up to a minute)...'
        if (-not (Wait-TidyNotesOllama -TimeoutSec 5)) {
            Start-TidyNotesOllamaServer
            $up = Wait-TidyNotesOllama -TimeoutSec 45
        }
        else { $up = $true }

        if (-not $up) { & $report 'Ollama' 'Failed' "the server did not start. Start the Ollama app and run the installer again." }
        else {
            & $report 'Ollama' 'OK' 'running'
            foreach ($model in @((Test-TidyNotesOllama).Missing)) {
                Write-Host "      downloading model $model, several GB, please wait..." -ForegroundColor DarkGray
                if ((Invoke-OllamaCli -Arguments @('pull', $model)) -eq 0) { & $report "Model $model" 'OK' 'pulled' }
                else { & $report "Model $model" 'Failed' "ollama pull $model failed. Run it yourself and try again." }
            }
            if (-not @((Test-TidyNotesOllama).Missing).Count) { & $report 'Models' 'OK' 'all configured models are installed' }

            # The embedding model powers search by meaning (notes -s). It is a small extra (about 274 MB),
            # so failing to get it is a warning, not a failure: everything else works without it.
            $embed = [string](Get-TidyNotesConfig).EmbeddingModel
            $have  = @(Get-TidyNotesInstalledModel | Where-Object { $_.Name -eq $embed -or $_.Name -eq "${embed}:latest" })
            if ($have.Count -gt 0) { & $report "Model $embed" 'OK' 'found (search by meaning)' }
            else {
                Write-Host "      downloading model $embed for search by meaning (small), please wait..." -ForegroundColor DarkGray
                if ((Invoke-OllamaCli -Arguments @('pull', $embed)) -eq 0) { & $report "Model $embed" 'OK' 'pulled (search by meaning)' }
                else { & $report "Model $embed" 'Warning' "ollama pull $embed failed, so notes -s will not work yet. Run it yourself later." }
            }
        }
    }

    # Downloaded as a ZIP? --------------------------------------------------------------------
    # The installer itself may run with the policy bypassed, but a new PowerShell 7 window will not load marked files.
    $blocked = @(Get-TidyNotesBlockedFile -Root $repoRoot)
    if ($blocked.Count -gt 0) {
        $fix = "Get-ChildItem '$($repoRoot -replace "'", "''")' -Recurse | Unblock-File"
        if (-not $PSCmdlet.ShouldProcess("$($blocked.Count) TidyNotes files in $repoRoot", 'Unblock downloaded files')) {
            & $report 'Downloaded files' 'WhatIf' "would unblock $($blocked.Count) files"
        }
        else {
            $agreed = $true
            if (-not $Yes -and [Environment]::UserInteractive) {
                Write-Host "`nWindows marked $($blocked.Count) TidyNotes files as downloaded from the internet. PowerShell 7 will not load them until they are unblocked." -ForegroundColor Yellow
                $agreed = (Read-Host 'Unblock them now? Say yes only if you trust where you downloaded TidyNotes from [Y/n]') -notmatch '^\s*n'
            }
            if (-not $agreed) { & $report 'Downloaded files' 'Warning' "left blocked, so notes will not load. To unblock later: $fix" }
            else {
                try { $blocked | ForEach-Object { Unblock-File -LiteralPath $_ -ErrorAction Stop }; & $report 'Downloaded files' 'OK' "unblocked $($blocked.Count) files" }
                catch { & $report 'Downloaded files' 'Failed' "could not unblock ($($_.Exception.Message)). Run: $fix" }
            }
        }
    }

    # 4. PowerShell profile -------------------------------------------------------------------
    $profileText = if (Test-Path -LiteralPath $ProfilePath) { [System.IO.File]::ReadAllText($ProfilePath) } else { '' }

    if ($SkipProfile) { & $report 'Profile' 'Skipped' '(profile skipped)' }
    elseif ($profileText -notmatch [regex]::Escape($script:ProfileBegin) -and $profileText -match 'TidyNotes\.psd1') {
        & $report 'Profile' 'OK' 'your profile already imports TidyNotes, left as it is'
    }
    elseif (-not $PSCmdlet.ShouldProcess($ProfilePath, 'Add TidyNotes import block')) { & $report 'Profile' 'WhatIf' "would add the import to $ProfilePath" }
    else {
        switch (Set-TidyNotesProfileBlock -ProfilePath $ProfilePath -ModulePath $moduleManifest) {
            'Added'          { & $report 'Profile' 'OK' "import added to $ProfilePath (open a new terminal)" }
            'Updated'        { & $report 'Profile' 'OK' "import updated in $ProfilePath" }
            'Unchanged'      { & $report 'Profile' 'OK' 'import already in place' }
            'ExternalImport' { & $report 'Profile' 'OK' 'your profile already imports TidyNotes, left as it is' }
        }
    }

    # 5. Hotkeys ------------------------------------------------------------------------------
    if ($SkipHotkeys) { & $report 'Hotkeys' 'Skipped' '(hotkeys skipped)' }
    else {
        $ahk    = Test-TidyNotesDependency -Name AutoHotkey
        $script = Join-Path $repoRoot 'hotkeys\TidyNotes.ahk'
        if (-not $ahk) { & $report 'Hotkeys' 'Warning' 'AutoHotkey was not found, so the hotkeys were not set up.' }
        elseif (-not $PSCmdlet.ShouldProcess($script, 'Start at logon and start now')) { & $report 'Hotkeys' 'WhatIf' 'would add a startup shortcut and start the hotkeys' }
        else {
            New-TidyNotesShortcut -Path (Join-Path $StartupDir 'TidyNotes.lnk') -Target $ahk -Arguments "`"$script`"" `
                -WorkingDirectory (Split-Path $script -Parent) -Description 'TidyNotes hotkeys (Win+; capture, Win+Z tidy)'
            Start-TidyNotesHotkeys -AutoHotkeyPath $ahk -ScriptPath $script
            & $report 'Hotkeys' 'OK' 'running now and at every logon (Win+; capture, Win+Z tidy)'
        }
    }

    # Summary ---------------------------------------------------------------------------------
    # Often the installer was started from Windows PowerShell 5.1, which is also what many "PowerShell"
    # shortcuts open, and the commands are not there.
    if (-not $SkipProfile -and -not $WhatIfPreference) {
        Write-Host "`nIMPORTANT: notes and editnote work in PowerShell 7 only." -ForegroundColor Yellow
        Write-Host 'Open a NEW window: Start menu > "PowerShell 7", or run  pwsh' -ForegroundColor Yellow
        Write-Host '"Windows PowerShell" (version 5.1) does not have these commands.' -ForegroundColor Yellow
    }
    $gpu = Get-TidyNotesGpuMemoryMB
    if ($gpu -and $gpu -ge 16000) {
        Write-Host ("`nYour GPU has {0:N0} GB, so larger models are an option. To compare models on your hardware:" -f ($gpu / 1024)) -ForegroundColor DarkGray
        Write-Host '  Test-TidyNotesModel -Model <model>, <model>' -ForegroundColor DarkGray
    }

    $bad = @($results | Where-Object Status -in 'Failed', 'Warning')
    if ($bad.Count -eq 0 -and -not $WhatIfPreference) {
        Write-Host "`nDone. Copy some text and press Win+; to capture it, then Win+Z to file it." -ForegroundColor Green
        Write-Host 'Then try these in PowerShell 7:' -ForegroundColor Green
        Write-Host '  notes                  list your notes'
        Write-Host '  notes <name>           show a note'
        Write-Host '  notes <word>           search all notes for a word or phrase'
        Write-Host '  notes -s <question>    search by meaning, in your own words'
    }
    elseif ($bad.Count -gt 0) {
        Write-Host "`nFinished with $($bad.Count) item(s) that need attention (see above). Fix them and run the installer again." -ForegroundColor Yellow
    }

    $results
}
