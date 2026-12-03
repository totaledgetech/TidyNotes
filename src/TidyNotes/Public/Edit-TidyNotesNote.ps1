function Edit-TidyNotesNote {
    <#
    .SYNOPSIS
        Opens a note in your editor (the Editor setting, default nvim).
    .EXAMPLE
        Edit-TidyNotesNote Git
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Name,
        # Open at this line, in editors that support it (nvim, vim, nano, micro, edit, VS Code, Notepad++).
        [int]$Line = 0
    )

    $note = Resolve-TidyNotesNote -Name $Name
    if (-not $note) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.IO.FileNotFoundException]::new("No single note matches '$Name'. Run 'notes' to list them."),
            'TidyNotesNoteNotFound', 'ObjectNotFound', $Name))
        return
    }

    $editor = Resolve-TidyNotesEditor
    if (-not $editor) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new('No editor found. Install one (for example: winget install Microsoft.Edit), or choose one you have with: Set-TidyNotesConfig -Name Editor -Value <program>'),
            'TidyNotesNoEditor', 'ObjectNotFound', $null))
        return
    }

    Start-TidyNotesEditor -Editor $editor -Path $note.Path -Line $Line
}
