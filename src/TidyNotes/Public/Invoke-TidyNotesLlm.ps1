function Invoke-TidyNotesLlm {
    <#
    .SYNOPSIS
        Sends a prompt to the local Ollama model configured for a stage and returns the answer.
    .DESCRIPTION
        Without -Schema the answer is returned as text.
        With -Schema (a hashtable describing JSON Schema) Ollama is forced to answer in that shape,
        and the result is returned as a parsed hashtable.
        Temperature is 0 so repeated runs give consistent results.
    .PARAMETER Stage
        Capture or Tidy. Selects CaptureModel or TidyModel from the config.
    .PARAMETER Model
        Overrides the configured model for this call.
    .EXAMPLE
        Invoke-TidyNotesLlm -Stage Capture -Prompt 'Reply with exactly: ok'
    .EXAMPLE
        $schema = @{
            type = 'object'
            properties = @{ note = @{ type = 'string' } }
            required = @('note')
        }
        Invoke-TidyNotesLlm -Stage Tidy -Prompt $text -Schema $schema
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Capture', 'Tidy')][string]$Stage,
        [Parameter(Mandatory)][string]$Prompt,
        [string]$System,
        [hashtable]$Schema,
        [string]$Model,
        [int]$TimeoutSec = 120,
        # For thinking models (e.g. qwen3, gemma4): Off skips the reasoning phase for a faster answer,
        # Auto leaves the model's default. When omitted, the CaptureThinking / TidyThinking setting is used.
        [ValidateSet('Auto', 'Off')][string]$Thinking,
        # Same as -Thinking Off (kept for scripts that already use it).
        [switch]$NoThink
    )

    $config = Get-TidyNotesConfig
    if (-not $Model) { $Model = $config."${Stage}Model" }
    $numCtx = [int]$config.NumCtx
    $thinkingMode = if ($PSBoundParameters.ContainsKey('Thinking')) { $Thinking }
                    elseif ($NoThink) { 'Off' }
                    else { [string]$config."${Stage}Thinking" }
    $messages = @()
    if ($System) { $messages += @{ role = 'system'; content = $System } }
    $messages += @{ role = 'user'; content = $Prompt }

    $body = @{
        model    = $Model
        messages = $messages
        stream   = $false
        options  = @{ temperature = 0; num_ctx = $numCtx }
    }
    if ($Schema)  { $body['format'] = $Schema }
    if ($thinkingMode -eq 'Off') { $body['think'] = $false }

    $response = Invoke-OllamaRequest -Path '/api/chat' -Method Post -Body $body -TimeoutSec $TimeoutSec

    # If the prompt filled the whole context window, the start of it was probably cut off.
    if ($response.prompt_eval_count -and $response.prompt_eval_count -ge ($numCtx - 16)) {
        Write-Warning "The input may have been truncated: it used the whole $numCtx-token context window. Raise NumCtx with Set-TidyNotesConfig, or shorten the input."
    }

    $text = [string]$response.message.content

    if ($Schema) {
        try {
            return $text | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        }
        catch {
            $record = New-OllamaErrorRecord 'OllamaBadOutput' InvalidResult `
                "The model did not return valid JSON for the requested schema. Raw answer: $text" $Model
            $PSCmdlet.ThrowTerminatingError($record)
        }
    }

    $text
}
