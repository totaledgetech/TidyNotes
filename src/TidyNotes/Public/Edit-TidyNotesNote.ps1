function Edit-TidyNotesNote {
    <#
    .SYNOPSIS
        Opens a note in your editor (the Editor setting, default nvim).
    .PARAMETER Section
        Edit only this section (-s for short). The section opens in a temporary draft; save and close it,
        then press Enter to put it back. The start of a name is enough. A section that does not exist is
        added if you write something under its heading.
    .EXAMPLE
        Edit-TidyNotesNote Git
    .EXAMPLE
        Edit-TidyNotesNote Git -Section 'Undo a commit'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Name,
        # Open at this line, in editors that support it (nvim, vim, nano, micro, edit, VS Code, Notepad++).
        [int]$Line = 0,
        # Edit only this section, in a temporary draft.
        [Alias('s')][string]$Section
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

    if ($PSBoundParameters.ContainsKey('Section')) {
        Edit-TidyNotesSection -Note $note -Editor $editor -Section $Section
        return
    }

    Start-TidyNotesEditor -Editor $editor -Path $note.Path -Line $Line
}
