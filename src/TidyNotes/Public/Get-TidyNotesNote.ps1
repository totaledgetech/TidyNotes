function Get-TidyNotesNote {
    <#
    .SYNOPSIS
        Lists notes (newest first) with their tags and description.
    .PARAMETER Name
        Optional name filter. Wildcards are allowed, for example 'Ol*'.
    .PARAMETER Tag
        Only notes carrying this tag.
    .EXAMPLE
        Get-TidyNotesNote -Tag ai
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][string]$Name = '*',
        [string]$Tag
    )

    $notes = @(Get-TidyNotesIndex -NotesDir (Get-TidyNotesConfig).NotesDir |
        Where-Object { $_.Name -like $Name })

    if ($Tag) { $notes = @($notes | Where-Object { $Tag -in $_.Tags }) }

    $notes | Sort-Object Updated -Descending
}
