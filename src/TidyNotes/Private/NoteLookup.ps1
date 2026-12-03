# Internal helpers for finding notes by name, picking an editor, and formatting search results.

function Resolve-TidyNotesNote {
    <#
    Finds one note from what the user typed. Accepts "Git", "git", "Git.md" and an unambiguous
    prefix ("gi"). Returns the note, or $null when nothing or more than one note matches.
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)

    $wanted = ($Name.Trim() -replace '\.md$', '').Trim()
    if (-not $wanted) { return $null }

    $index = @(Get-TidyNotesIndex -NotesDir (Get-TidyNotesConfig).NotesDir)

    $exact = @($index | Where-Object { $_.Name -eq $wanted })
    if ($exact.Count -eq 1) { return $exact[0] }

    $prefix = @($index | Where-Object { $_.Name.StartsWith($wanted, [StringComparison]::OrdinalIgnoreCase) })
    if ($prefix.Count -eq 1) { return $prefix[0] }

    $null
}

function Get-TidyNotesRegisteredPath {
    # The PATH as Windows has it now, which can be newer than the one this window started with.
    $values = foreach ($scope in 'Machine', 'User') { [Environment]::GetEnvironmentVariable('Path', $scope) }
    @(($values -join ';') -split ';' | Where-Object { $_ })
}

function Find-TidyNotesProgram {
    <#
    Returns the command for a program, or $null. A program installed after this window (or the one it was
    started from) opened is not on its PATH yet, so before giving up the missing folders are added.
    Nothing already on the PATH is removed or reordered.
    #>
    param([Parameter(Mandatory)][string]$Name)

    $find = { Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 }
    $command = & $find
    if ($command) { return $command }

    $have    = @($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') })
    $missing = @(Get-TidyNotesRegisteredPath | Where-Object { $_.TrimEnd('\') -notin $have })
    if ($missing.Count -eq 0) { return $null }
    $env:Path = (@($env:Path.TrimEnd(';')) + $missing) -join ';'
    & $find
}

function Resolve-TidyNotesEditor {
    # The configured editor if it is installed, else $env:EDITOR, else notepad, else edit (Microsoft's terminal
    # editor; some systems, such as Windows Sandbox, have it but no notepad). Returns a command path.
    $candidates = @((Get-TidyNotesConfig).Editor, $env:EDITOR, 'notepad', 'edit') | Where-Object { $_ }
    foreach ($candidate in $candidates) {
        $command = Find-TidyNotesProgram -Name $candidate
        if ($command) { return $command.Source }
    }
    $null
}

function Get-TidyNotesEditorArgument {
    # How to ask each editor to open a file at a line. Unknown editors just get the file.
    param([Parameter(Mandatory)][string]$Editor, [Parameter(Mandatory)][string]$Path, [int]$Line = 0)
    if ($Line -le 0) { return $Path }
    switch -Regex ([System.IO.Path]::GetFileNameWithoutExtension($Editor)) {
        '^(nvim|vim|vi|gvim|nano|micro)$' { return "+$Line", $Path }
        '^(code|code-insiders|cursor)$'   { return '-g', "${Path}:$Line" }
        '^notepad\+\+$'                   { return "-n$Line", $Path }
        '^edit$'                          { return "${Path}:$Line" }
        default                            { return $Path }
    }
}

function Start-TidyNotesEditor {
    # Separate so tests can replace it without launching a real editor.
    param([Parameter(Mandatory)][string]$Editor, [Parameter(Mandatory)][string]$Path, [int]$Line = 0)
    $arguments = @(Get-TidyNotesEditorArgument -Editor $Editor -Path $Path -Line $Line)
    if ($Line -gt 0 -and $arguments.Count -eq 1 -and $arguments[0] -eq $Path) {
        Write-Host "This editor cannot be opened at a line. Go to line $Line." -ForegroundColor DarkGray
    }
    & $Editor @arguments
}

function Format-TidyNotesSearchResult {
    # Turns Search-TidyNotesNote results into colored, grouped lines for the terminal.
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results,
        [Parameter(Mandatory)][string]$Pattern,
        [switch]$Regex
    )

    $cyan   = $PSStyle.Foreground.Cyan
    $yellow = $PSStyle.Foreground.BrightYellow
    $dim    = $PSStyle.Foreground.BrightBlack
    $reset  = $PSStyle.Reset

    $source = if ($Regex) { $Pattern } else { [regex]::Escape($Pattern) }
    $rx = [regex]::new($source, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $highlight = [System.Text.RegularExpressions.MatchEvaluator] { param($m) "$yellow$($m.Value)$reset" }

    foreach ($group in ($Results | Group-Object Note)) {
        ''
        "$cyan===$reset $($group.Name) $cyan===$reset"
        foreach ($r in $group.Group) {
            switch ($r.Kind) {
                'Name' { "  $dim(name matches)$reset" }
                'Tag'  { "  $dim(tag: $($r.Text))$reset" }
                'More' { "  $dim$($r.Text)$reset" }
                'Line' { "  $dim$('{0,4}' -f $r.LineNumber):$reset " + $rx.Replace($r.Text, $highlight) }
            }
        }
    }
}
