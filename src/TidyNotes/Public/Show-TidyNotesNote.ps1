function Show-TidyNotesNote {
    <#
    .SYNOPSIS
        Displays a note, rendered with glow when it is installed.
    .EXAMPLE
        Show-TidyNotesNote Git
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][string]$Name)

    $note = Resolve-TidyNotesNote -Name $Name
    if (-not $note) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.IO.FileNotFoundException]::new("No single note matches '$Name'. Run 'notes' to list them."),
            'TidyNotesNoteNotFound', 'ObjectNotFound', $Name))
        return
    }

    $glow = Get-Command glow -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($glow) {
        & $glow.Source $note.Path
    }
    else {
        Write-Host "(glow is not installed, showing plain text. Install it with: winget install charmbracelet.glow)" -ForegroundColor DarkGray
        Get-Content -LiteralPath $note.Path -Encoding utf8 | Write-Host
    }
}
