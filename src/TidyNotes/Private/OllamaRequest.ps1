function New-OllamaErrorRecord {
    # Builds an ErrorRecord with a stable ErrorId so callers can tell failure types apart.
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][System.Management.Automation.ErrorCategory]$Category,
        [Parameter(Mandatory)][string]$Message,
        $Target
    )
    [System.Management.Automation.ErrorRecord]::new(
        [System.InvalidOperationException]::new($Message), $Id, $Category, $Target)
}

function Invoke-OllamaRequest {
    <#
    .SYNOPSIS
        Sends one request to the Ollama HTTP API and translates failures into typed errors.
    .DESCRIPTION
        Error ids thrown:
          OllamaUnreachable    server not running or wrong URL
          OllamaModelNotFound  the requested model is not pulled
          OllamaTimeout        no answer within TimeoutSec
          OllamaError          any other error reported by the server
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [ValidateSet('Get', 'Post')][string]$Method = 'Get',
        [hashtable]$Body,
        [int]$TimeoutSec = 30
    )

    $base = (Get-TidyNotesConfig).OllamaUrl.TrimEnd('/')
    $uri  = $base + $Path

    $params = @{
        Uri         = $uri
        Method      = $Method
        TimeoutSec  = $TimeoutSec
        ErrorAction = 'Stop'
    }
    if ($Body) {
        # Send as a UTF-8 string so non-ASCII text (accents, symbols) survives the trip.
        $params['Body']        = $Body | ConvertTo-Json -Depth 20 -Compress
        $params['ContentType'] = 'application/json; charset=utf-8'
    }

    try {
        Invoke-RestMethod @params
    }
    catch {
        $err    = $_
        $ex     = $err.Exception
        $detail = if ($err.ErrorDetails) { $err.ErrorDetails.Message } else { '' }
        $model  = if ($Body -and $Body.ContainsKey('model')) { $Body['model'] } else { $null }

        if ($detail -match 'not found') {
            $pull = if ($model) { "ollama pull $model" } else { 'ollama pull <model>' }
            $record = New-OllamaErrorRecord 'OllamaModelNotFound' ObjectNotFound `
                "Ollama does not have the requested model installed. Install it with: $pull" $model
        }
        elseif ($ex -is [Microsoft.PowerShell.Commands.HttpResponseException]) {
            $record = New-OllamaErrorRecord 'OllamaError' InvalidResult `
                "Ollama returned an error: $detail" $uri
        }
        elseif ($ex -is [System.Threading.Tasks.TaskCanceledException] -or
                $ex.InnerException -is [System.TimeoutException] -or
                $ex.Message -match 'timeout|timed out|canceled') {
            $record = New-OllamaErrorRecord 'OllamaTimeout' OperationTimeout `
                "Ollama did not answer within $TimeoutSec seconds. A large model may still be loading: try again, use a smaller model, or raise the timeout." $uri
        }
        else {
            $record = New-OllamaErrorRecord 'OllamaUnreachable' ConnectionError `
                "Cannot reach Ollama at $base. Is it running? Start the Ollama app (or run 'ollama serve') and try again." $uri
        }

        $PSCmdlet.ThrowTerminatingError($record)
    }
}
