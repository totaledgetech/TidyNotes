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

function Resolve-TidyNotesEditor {
    # The configured editor if it is installed, else $env:EDITOR, else notepad. Returns a command path.
    $candidates = @((Get-TidyNotesConfig).Editor, $env:EDITOR, 'notepad') | Where-Object { $_ }
    foreach ($candidate in $candidates) {
        $command = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) { return $command.Source }
    }
    $null
}

function Start-TidyNotesEditor {
    # Separate so tests can replace it without launching a real editor.
    param([Parameter(Mandatory)][string]$Editor, [Parameter(Mandatory)][string]$Path)
    & $Editor $Path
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
