function Show-TidyNotesSection {
    <#
    .SYNOPSIS
        Displays the full section behind a search-by-meaning result.
    .DESCRIPTION
        Shows everything from the result's heading to the next heading of the same or a higher level,
        rendered with glow when it is installed. Pick the result by its number in the last search, or
        pipe a result from Search-TidyNotesNote -Semantic.
    .PARAMETER Number
        The result number shown by the last search by meaning.
    .PARAMETER PassThru
        Return the section as an object (Heading, StartLine, EndLine, Text) instead of displaying it.
    .EXAMPLE
        Show-TidyNotesSection 2
    .EXAMPLE
        Search-TidyNotesNote -s 'undo a commit' | Select-Object -First 1 | Show-TidyNotesSection
    #>
    [CmdletBinding(DefaultParameterSetName = 'Number')]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Number')][int]$Number,
        [Parameter(Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'Result')][string]$Path,
        [Parameter(Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'Result')][int]$LineNumber,
        [Parameter(Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'Result')][string]$Heading,
        [switch]$PassThru
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Number') {
            $result = Get-TidyNotesLastResult -Number $Number
            $Path = $result.Path; $LineNumber = $result.LineNumber; $Heading = $result.Heading
        }

        $name    = [System.IO.Path]::GetFileNameWithoutExtension($Path)
        $section = if (Test-Path -LiteralPath $Path) { Get-TidyNotesSection -Path $Path -LineNumber $LineNumber -Heading $Heading }
        if (-not $section) {
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new("The section '$Heading' is no longer in $name. The note has changed, so search again."),
                'TidyNotesSectionNotFound', 'ObjectNotFound', $Path))
            return
        }
        if ($PassThru) { return $section }

        Write-Host "$name  (lines $($section.StartLine)-$($section.EndLine))" -ForegroundColor DarkGray
        $glow = Get-Command glow -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($glow) {
            $temp = Join-Path ([System.IO.Path]::GetTempPath()) "tidynotes-section-$([guid]::NewGuid().ToString('N')).md"
            try {
                [System.IO.File]::WriteAllText($temp, $section.Text, [System.Text.UTF8Encoding]::new($false))
                & $glow.Source $temp
            }
            finally { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        }
        else { Write-Host $section.Text }

        if ($section.Truncated) {
            Write-Host "(Only the introduction is shown: this title covers a very large note. Open it in your editor to see the rest.)" -ForegroundColor DarkGray
        }
    }
}
