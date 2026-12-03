# Internal helpers for Install-TidyNotes and Uninstall-TidyNotes. Each wraps one system action so
# the installer can be tested without installing anything.

$script:ProfileBegin = '# >>> TidyNotes >>>'
$script:ProfileEnd   = '# <<< TidyNotes <<<'

function Write-TidyNotesStep {
    param([string]$Status, [string]$Text)
    $mark, $color = switch ($Status) {
        'OK'      { '[ok]', 'Green' }
        'Skipped' { '[--]', 'DarkGray' }
        'WhatIf'  { '[??]', 'Cyan' }
        'Warning' { '[!!]', 'Yellow' }
        'Failed'  { '[xx]', 'Red' }
        default   { '[..]', 'Gray' }
    }
    Write-Host "$mark $Text" -ForegroundColor $color
}

function Get-TidyNotesBlockedFile {
    # TidyNotes' own scripts that Windows has marked as downloaded from the internet (a ZIP download). PowerShell 7
    # refuses to load those from a profile. Only the program's files are looked at, nothing else in the folder.
    param([Parameter(Mandatory)][string]$Root)

    $files = @(
        foreach ($dir in 'src', 'hotkeys') {
            $path = Join-Path $Root $dir
            if (Test-Path -LiteralPath $path) { Get-ChildItem -LiteralPath $path -Recurse -File }
        }
        $installer = Join-Path $Root 'install.ps1'
        if (Test-Path -LiteralPath $installer) { Get-Item -LiteralPath $installer }
    )
    @($files | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1', '.ahk' -and
        (Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue) } | ForEach-Object { $_.FullName })
}

function Update-TidyNotesSessionPath {
    # A program installed a moment ago is not on this session's PATH yet: reload it.
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user    = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

function Test-TidyNotesDependency {
    # Returns where the dependency is installed, or $null.
    param([Parameter(Mandatory)][ValidateSet('Ollama', 'AutoHotkey', 'glow', 'Neovim', 'BurntToast')][string]$Name)

    $commandPath = {
        param($cmd)
        $c = Get-Command $cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { $c.Source }
    }

    switch ($Name) {
        'BurntToast' { if (Get-Module -ListAvailable BurntToast) { return 'module' } }
        'glow'       { $p = & $commandPath 'glow'; if ($p) { return $p } }
        'Neovim'     { $p = & $commandPath 'nvim'; if ($p) { return $p } }
        'Ollama' {
            $p = & $commandPath 'ollama'; if ($p) { return $p }
            $known = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
            if (Test-Path -LiteralPath $known) { return $known }
        }
        'AutoHotkey' {
            $known = @(
                (Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey64.exe'),
                (Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey.exe'),
                (Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey\v2\AutoHotkey64.exe')
            )
            foreach ($path in $known) { if (Test-Path -LiteralPath $path) { return $path } }
            $p = & $commandPath 'AutoHotkey64'; if ($p) { return $p }
        }
    }
    $null
}

function Install-TidyNotesDependency {
    param([Parameter(Mandatory)][string]$Id)

    $winget = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $winget) { throw "winget is not available. Install '$Id' manually, then run the installer again." }

    & $winget.Source install --id $Id -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
    # 0 = installed. 0x8A15002B (-1978335189) = already installed and nothing newer is available.
    if ($LASTEXITCODE -notin 0, -1978335189) { throw "winget could not install '$Id' (exit code $LASTEXITCODE)." }
}

function Install-TidyNotesBurntToast {
    Install-Module BurntToast -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
}

function Invoke-OllamaCli {
    # Runs the ollama command line (for example: pull gemma3:4b). Returns its exit code.
    param([Parameter(Mandatory)][string[]]$Arguments)

    $ollama = Test-TidyNotesDependency -Name Ollama
    if (-not $ollama) { throw 'The ollama command was not found.' }
    & $ollama @Arguments
    $LASTEXITCODE
}

function Start-TidyNotesOllamaServer {
    $ollama = Test-TidyNotesDependency -Name Ollama
    if ($ollama) { Start-Process -FilePath $ollama -ArgumentList 'serve' -WindowStyle Hidden }
}

function Wait-TidyNotesOllama {
    # Waits until the Ollama server answers. Returns $true if it did.
    param([int]$TimeoutSec = 45)

    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        if ((Test-TidyNotesOllama).Reachable) { return $true }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    $false
}

function Get-TidyNotesGpuMemoryMB {
    # Total memory of the first NVIDIA GPU in MB, or $null.
    $smi = Get-Command nvidia-smi -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $smi) { return $null }
    $value = & $smi.Source --query-gpu=memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($value -match '^\s*(\d+)') { [int]$Matches[1] } else { $null }
}

function Set-TidyNotesProfileBlock {
    <#
    Makes the PowerShell profile import this module. Returns:
      Added          the block was appended
      Updated        an existing TidyNotes block pointed somewhere else and was corrected
      Unchanged      already correct
      ExternalImport the profile already imports TidyNotes.psd1 by hand; left alone
    #>
    param(
        [Parameter(Mandatory)][string]$ProfilePath,
        [Parameter(Mandatory)][string]$ModulePath
    )

    $block = "$script:ProfileBegin`nImport-Module '$ModulePath'`n$script:ProfileEnd"

    $dir = Split-Path $ProfilePath -Parent
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }

    $text = if (Test-Path -LiteralPath $ProfilePath) { [System.IO.File]::ReadAllText($ProfilePath) } else { '' }
    $eol  = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $blockEol = $block -replace "`n", $eol

    $managed = [regex]::new("(?s)$([regex]::Escape($script:ProfileBegin)).*?$([regex]::Escape($script:ProfileEnd))")

    if ($managed.IsMatch($text)) {
        $new = $managed.Replace($text, [System.Text.RegularExpressions.MatchEvaluator] { param($m) $blockEol }, 1)
        if ($new -eq $text) { return 'Unchanged' }
        $result = 'Updated'
    }
    elseif ($text -match 'TidyNotes\.psd1') {
        return 'ExternalImport'
    }
    else {
        $new = if ($text.Length -eq 0) { $blockEol + $eol }
               else { $text.TrimEnd() + $eol + $eol + $blockEol + $eol }
        $result = 'Added'
    }

    if (Test-Path -LiteralPath $ProfilePath) {
        $backup = "$ProfilePath.bak-tidynotes"
        if (-not (Test-Path -LiteralPath $backup)) { Copy-Item -LiteralPath $ProfilePath -Destination $backup }
    }
    [System.IO.File]::WriteAllText($ProfilePath, $new, [System.Text.UTF8Encoding]::new($false))
    $result
}

function Remove-TidyNotesProfileBlock {
    # Removes only the block the installer added. Returns $true if there was one.
    param([Parameter(Mandatory)][string]$ProfilePath)

    if (-not (Test-Path -LiteralPath $ProfilePath)) { return $false }
    $text = [System.IO.File]::ReadAllText($ProfilePath)

    $rx = [regex]::new("(\r?\n)*$([regex]::Escape($script:ProfileBegin)).*?$([regex]::Escape($script:ProfileEnd))(\r?\n)?", 'Singleline')
    if (-not $rx.IsMatch($text)) { return $false }

    [System.IO.File]::WriteAllText($ProfilePath, $rx.Replace($text, '', 1), [System.Text.UTF8Encoding]::new($false))
    $true
}

function New-TidyNotesShortcut {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Target,
        [string]$Arguments = '',
        [string]$WorkingDirectory = '',
        [string]$Description = ''
    )

    $shell = New-Object -ComObject WScript.Shell
    try {
        $link = $shell.CreateShortcut($Path)
        $link.TargetPath       = $Target
        $link.Arguments        = $Arguments
        $link.WorkingDirectory = $WorkingDirectory
        $link.Description      = $Description
        $link.Save()
    }
    finally { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
}

function Start-TidyNotesHotkeys {
    # Starts (or restarts, thanks to #SingleInstance Force in the script) the AutoHotkey hotkeys.
    param([Parameter(Mandatory)][string]$AutoHotkeyPath, [Parameter(Mandatory)][string]$ScriptPath)
    Start-Process -FilePath $AutoHotkeyPath -ArgumentList "`"$ScriptPath`""
}
