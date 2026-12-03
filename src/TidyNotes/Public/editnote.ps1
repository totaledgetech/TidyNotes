function editnote {
    <#
    .SYNOPSIS
        Opens a note, or one section of it, in your editor. Tab-completes note names.
    .EXAMPLE
        editnote git
    .EXAMPLE
        editnote git -s 'Undo a commit'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Name,
        [Parameter(ValueFromRemainingArguments)][string[]]$Rest,
        # Edit only this section, in a temporary draft. -s for short.
        [Alias('s')][string]$Section
    )

    # Allow unquoted multi-word names: editnote wsl 2
    $full = (@($Name) + @($Rest) | Where-Object { $_ }) -join ' '
    $extra = @{}
    if ($PSBoundParameters.ContainsKey('Section')) { $extra['Section'] = $Section }
    Edit-TidyNotesNote -Name $full @extra
}
