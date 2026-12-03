function Set-TidyNotesConfig {
    <#
    .SYNOPSIS
        Saves one TidyNotes setting to the user config file.
    .EXAMPLE
        Set-TidyNotesConfig -Name NotesDir -Value 'D:\IT\Notes'
    .EXAMPLE
        Set-TidyNotesConfig -Name TidyModel -Value 'qwen3.8:27b'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            (Get-TidyNotesDefaults).Keys | Where-Object { $_ -like "$word*" }
        })]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Value
    )

    $valid = @((Get-TidyNotesDefaults).Keys)
    if ($Name -notin $valid) {
        throw "Unknown setting '$Name'. Valid settings: $($valid -join ', ')"
    }

    if ($Name -like '*Thinking' -and $Value -notin 'auto', 'off') {
        throw "$Name must be 'auto' or 'off'."
    }

    if ($Name -eq 'AskTopic' -and $Value -notin 'on', 'off') { throw "AskTopic must be 'on' or 'off'." }

    $configPath = Get-TidyNotesConfigPath
    $user = @{}
    if (Test-Path -LiteralPath $configPath) {
        $user = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    }
    $user[$Name] = $Value

    if ($PSCmdlet.ShouldProcess($configPath, "Set $Name = $Value")) {
        $dir = Split-Path $configPath -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        $user | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding utf8NoBOM
    }
}
