function Get-TidyNotesConfig {
    <#
    .SYNOPSIS
        Returns the effective TidyNotes settings.
    .DESCRIPTION
        Settings are layered, lowest priority first:
          1. Built-in defaults
          2. The user config file (see Get-TidyNotesConfigPath; normally %APPDATA%\TidyNotes\config.json)
          3. The TIDYNOTES_DIR environment variable (overrides NotesDir only)
        Derived paths (InboxPath, IconPath) are added to the result.
    .EXAMPLE
        Get-TidyNotesConfig
    #>
    [CmdletBinding()]
    param()

    $config = Get-TidyNotesDefaults

    $configPath = Get-TidyNotesConfigPath
    if (Test-Path -LiteralPath $configPath) {
        try {
            $user = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "Could not read config file '$configPath': $($_.Exception.Message)"
        }
        foreach ($key in @($config.Keys)) {
            if ($user.ContainsKey($key) -and -not [string]::IsNullOrWhiteSpace([string]$user[$key])) {
                $config[$key] = $user[$key]
            }
        }
    }

    if ($env:TIDYNOTES_DIR) { $config['NotesDir'] = $env:TIDYNOTES_DIR }

    # Derived values.
    # [IO.Path]::Combine only builds the string. Join-Path would also verify the drive exists,
    # which fails when the notes folder is on an unplugged or not-yet-created drive.
    $config['InboxPath']  = [IO.Path]::Combine($config['NotesDir'], 'inbox.md')
    $config['ConfigPath'] = $configPath

    # The toast icon ships in the repo's assets folder (src\TidyNotes -> repo root is two levels up).
    $icon = Join-Path $script:ModuleRoot '..\..\assets\TidyNotes.png'
    $config['IconPath'] = if (Test-Path -LiteralPath $icon) { (Resolve-Path -LiteralPath $icon).Path } else { $null }

    [pscustomobject]$config
}
