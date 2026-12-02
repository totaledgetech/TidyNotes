function Test-TidyNotesOllama {
    <#
    .SYNOPSIS
        Checks that Ollama is running and that the configured models are installed.
    .DESCRIPTION
        Never throws for an unreachable server. Returns an object whose Ready property says whether
        everything needed is in place, and whose Message explains what to do if not.
    .EXAMPLE
        Test-TidyNotesOllama
    #>
    [CmdletBinding()]
    param(
        # Check only the model one stage needs. The default checks both.
        [ValidateSet('All', 'Capture', 'Tidy')][string]$Stage = 'All'
    )

    $config   = Get-TidyNotesConfig
    $required = switch ($Stage) {
        'Capture' { @($config.CaptureModel) }
        'Tidy'    { @($config.TidyModel) }
        default   { @($config.CaptureModel, $config.TidyModel) | Select-Object -Unique }
    }
    $required = @($required)

    $result = [ordered]@{
        Ready     = $false
        Reachable = $false
        Version   = $null
        Required  = $required
        Missing   = @()
        Message   = ''
    }

    try {
        $result.Version   = (Invoke-OllamaRequest -Path '/api/version' -TimeoutSec 5).version
        $result.Reachable = $true
        $tags = Invoke-OllamaRequest -Path '/api/tags' -TimeoutSec 10
    }
    catch {
        $result.Message = $_.Exception.Message
        return [pscustomobject]$result
    }

    $installed = @($tags.models | ForEach-Object { $_.name })

    $result.Missing = @($required | Where-Object {
        $name = $_
        # "gemma3" and "gemma3:latest" mean the same thing to Ollama.
        $candidates = if ($name -match ':') { @($name) } else { @($name, "${name}:latest") }
        -not ($candidates | Where-Object { $_ -in $installed })
    })

    if ($result.Missing.Count -gt 0) {
        $pulls = ($result.Missing | ForEach-Object { "ollama pull $_" }) -join '; '
        $result.Message = "Ollama is running (version $($result.Version)) but is missing: $($result.Missing -join ', '). Run: $pulls"
    }
    else {
        $result.Ready   = $true
        $result.Message = "Ollama $($result.Version) is running with all required models."
    }

    [pscustomobject]$result
}
