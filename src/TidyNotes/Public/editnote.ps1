function editnote {
    <#
    .SYNOPSIS
        Opens a note in your editor. Tab-completes note names.
    .EXAMPLE
        editnote git
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Name,
        [Parameter(ValueFromRemainingArguments)][string[]]$Rest
    )

    # Allow unquoted multi-word names: editnote wsl 2
    $full = (@($Name) + @($Rest) | Where-Object { $_ }) -join ' '
    Edit-TidyNotesNote -Name $full
}
