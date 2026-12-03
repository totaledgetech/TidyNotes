# Internal: editing one section of a note through a temporary draft file.

function Read-TidyNotesAnswer {
    # Separate so tests can answer the questions.
    param([Parameter(Mandatory)][string]$Prompt)
    Read-Host -Prompt $Prompt
}

function ConvertTo-TidyNotesDraftLine {
    # A draft as lines, without the blank lines at either end or a trailing "---" rule. Editors differ in
    # line endings and final newlines, so this is also how "did anything change?" is decided.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $lines = [System.Collections.Generic.List[string]]::new([string[]]($Text -split '\r?\n'))
    while ($lines.Count -gt 0 -and $lines[0].Trim() -eq '') { $lines.RemoveAt(0) }
    while ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -in '', '---') { $lines.RemoveAt($lines.Count - 1) }
    $lines
}

function Read-TidyNotesNoteLine {
    # A note as lines, plus the line ending it uses. Joining the lines with it gives the file back.
    param([Parameter(Mandatory)][string]$Path)

    $text = [System.IO.File]::ReadAllText($Path)
    [pscustomobject]@{
        Lines   = [string[]]($text -split '\r?\n')
        NewLine = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
        Text    = $text
    }
}

function Select-TidyNotesHeading {
    # Asks which section is meant when a name matches several. Returns $null when the user gives no number.
    param([Parameter(Mandatory)][object[]]$Matched)

    Write-Host 'Several sections match:'
    for ($i = 0; $i -lt $Matched.Count; $i++) {
        Write-Host ('  {0}) {1} {2}  (line {3})' -f ($i + 1), ('#' * $Matched[$i].Level), $Matched[$i].Text, ($Matched[$i].Index + 1))
    }
    $number = 0
    if ([int]::TryParse((Read-TidyNotesAnswer -Prompt 'Number (Enter to cancel)'), [ref]$number) -and
        $number -ge 1 -and $number -le $Matched.Count) { return $Matched[$number - 1] }
    $null
}

function Find-TidyNotesUnchangedSection {
    <#
    After editing, finds the section again in the note as it is now. Other parts of the note may have
    changed (tidy appends in the background), so it is located by its exact text. Returns the matching
    heading, or $null when the section itself was changed or removed.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines,
        [Parameter(Mandatory)][object]$Target,
        [Parameter(Mandatory)][string]$Original
    )

    $headings = @(Get-TidyNotesHeading -Lines $Lines)
    $headings |
        Where-Object { $_.Level -eq $Target.Level -and $_.Text -ceq $Target.Text } |
        Where-Object {
            $end = Get-TidyNotesSectionEnd -Lines $Lines -Headings $headings -Target $_
            ($Lines[$_.Index..($end - 1)] -join "`n") -ceq $Original
        } |
        Sort-Object { [Math]::Abs($_.Index - $Target.Index) } |
        Select-Object -First 1
}

function Remove-TidyNotesSectionLine {
    # The note's lines without one section, leaving a single separator where it was.
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines,
        [Parameter(Mandatory)][object]$Target
    )

    $headings = @(Get-TidyNotesHeading -Lines $Lines)
    $end      = Get-TidyNotesSectionEnd -Lines $Lines -Headings $headings -Target $Target
    $next     = $headings | Where-Object { $_.Index -gt $Target.Index -and $_.Level -le $Target.Level } | Select-Object -First 1
    $result   = [System.Collections.Generic.List[string]]::new($Lines)
    $from     = $Target.Index

    if (-not $next) {
        $result.RemoveRange($from, $result.Count - $from)
        $floor = Get-TidyNotesBodyStart -Lines $Lines      # never eat the end of the frontmatter
        while ($result.Count -gt $floor -and $result[$result.Count - 1].Trim() -in '', '---') { $result.RemoveAt($result.Count - 1) }
        $result.Add('')                                    # the final newline
        return $result.ToArray()
    }

    $before = $from
    while ($before -gt 0 -and $Lines[$before - 1].Trim() -in '', '---') { $before-- }
    $ruleBefore = $before -lt $from -and @($Lines[$before..($from - 1)] | Where-Object { $_.Trim() -eq '---' }).Count -gt 0
    $ruleAfter  = $end -lt $next.Index -and @($Lines[$end..($next.Index - 1)] | Where-Object { $_.Trim() -eq '---' }).Count -gt 0

    if ($ruleAfter -and -not $ruleBefore) {
        # Keep the rule that follows: it now separates what came before from the next section.
        while ($from -gt 0 -and $Lines[$from - 1].Trim() -eq '') { $from-- }
        $result.RemoveRange($from, $end - $from)
    }
    else { $result.RemoveRange($from, $next.Index - $from) }
    $result.ToArray()
}

function Edit-TidyNotesSection {
    <#
    Opens one section of a note as a draft, then puts the edited draft back. A section that does not
    exist yet is added at the end, but only if something is written under it. The note is read again
    after editing, and is not touched if that section changed in the meantime. The draft is deleted
    only when its content has been saved or is not wanted; otherwise its path is shown.
    #>
    param(
        [Parameter(Mandatory)][object]$Note,
        [Parameter(Mandatory)][string]$Editor,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Section
    )

    $wanted = ($Section -replace '^\s*#+', '').Trim()
    if (-not $wanted) { Write-Host 'Say which section, for example: editnote git -s Branches' -ForegroundColor Yellow; return }

    $file     = Read-TidyNotesNoteLine -Path $Note.Path
    $headings = @(Get-TidyNotesHeading -Lines $file.Lines)
    $matched  = @(Find-TidyNotesHeading -Headings $headings -Name $wanted)

    $target = $null
    if ($matched.Count -eq 1) { $target = $matched[0] }
    elseif ($matched.Count -gt 1) {
        $target = Select-TidyNotesHeading -Matched $matched
        if (-not $target) { Write-Host 'Nothing changed.' -ForegroundColor DarkGray; return }
    }

    if ($target) {
        $end      = Get-TidyNotesSectionEnd -Lines $file.Lines -Headings $headings -Target $target
        $original = $file.Lines[$target.Index..($end - 1)] -join "`n"
        $start    = $original
        Write-Host "Editing '$($target.Text)' in $($Note.Name)."
    }
    else {
        $original = $null
        $start    = "## $wanted"
        Write-Host "$($Note.Name) has no section '$wanted'. It will be added if you write something under the heading."
    }

    $draft = Join-Path ([System.IO.Path]::GetTempPath()) "tidynotes-edit-$([guid]::NewGuid().ToString('N')).md"
    [System.IO.File]::WriteAllText($draft, (($start -split '\n') -join $file.NewLine) + $file.NewLine + $(if (-not $target) { $file.NewLine }),
        [System.Text.UTF8Encoding]::new($false))

    $keep = $true      # anything unexpected must not lose what was typed
    try {
        Start-TidyNotesEditor -Editor $Editor -Path $draft

        $startText = (ConvertTo-TidyNotesDraftLine -Text $start) -join "`n"
        $prompt    = 'Save and close the draft, then press Enter'
        for ($try = 1; ; $try++) {
            $null  = Read-TidyNotesAnswer -Prompt $prompt
            $lines = @(ConvertTo-TidyNotesDraftLine -Text ([System.IO.File]::ReadAllText($draft)))
            if (($lines -join "`n") -cne $startText) { break }
            if ($try -ge 2) { Write-Host 'Nothing changed.' -ForegroundColor DarkGray; $keep = $false; return }
            $prompt = 'The draft is unchanged. Save it and press Enter, or press Enter again to cancel'
        }

        if (-not $target) {
            if ($lines.Count -gt 0 -and $lines[0] -notmatch '^#{2,6}\s+\S') { $lines = @("## $wanted", '') + $lines }
            if (@($lines | Select-Object -Skip 1 | Where-Object { $_.Trim() }).Count -eq 0) {
                Write-Host 'Nothing was written under the heading, so nothing was added.' -ForegroundColor DarkGray
                $keep = $false; return
            }
        }
        elseif ($lines.Count -eq 0) {
            if ((Read-TidyNotesAnswer -Prompt "The draft is empty. Delete the section '$($target.Text)'? (y/N)") -notmatch '^\s*y(es)?\s*$') {
                Write-Host 'Nothing changed.' -ForegroundColor DarkGray; $keep = $false; return
            }
        }
        elseif ($lines[0] -notmatch "^#{2,$($target.Level)}\s+\S") {
            $mark = '#' * $target.Level
            if ((Read-TidyNotesAnswer -Prompt "The draft no longer starts with a '$mark' heading, so its text will join the section above. Save anyway? (y/N)") -notmatch '^\s*y(es)?\s*$') {
                Write-Host 'The note was not changed.' -ForegroundColor Yellow; return
            }
        }

        if (-not (Test-Path -LiteralPath $Note.Path)) { Write-Host "$($Note.Name) no longer exists, so nothing was saved." -ForegroundColor Yellow; return }
        $now = Read-TidyNotesNoteLine -Path $Note.Path

        if ($target) {
            $current = Find-TidyNotesUnchangedSection -Lines $now.Lines -Target $target -Original $original
            if (-not $current) {
                Write-Host "'$($target.Text)' changed in the note while you were editing, so nothing was overwritten." -ForegroundColor Yellow
                return
            }
            if ($lines.Count -eq 0) {
                $result = @(Remove-TidyNotesSectionLine -Lines $now.Lines -Target $current)
                $done   = "Deleted '$($target.Text)' from $($Note.Name)."
            }
            else {
                $nowHeadings = @(Get-TidyNotesHeading -Lines $now.Lines)
                $end         = Get-TidyNotesSectionEnd -Lines $now.Lines -Headings $nowHeadings -Target $current
                $list        = [System.Collections.Generic.List[string]]::new($now.Lines)
                $list.RemoveRange($current.Index, $end - $current.Index)
                $list.InsertRange($current.Index, [string[]]$lines)
                $result = $list.ToArray()
                $done   = "Saved '$($target.Text)' in $($Note.Name)."
            }
            $text = $result -join $now.NewLine
        }
        else {
            $body = $now.Text.TrimEnd()
            $gap  = if (-not $body) { '' } elseif ($body -match '\n---$') { "`n`n" } else { "`n`n---`n`n" }
            $text = $body + ($gap -replace '\n', $now.NewLine) + ($lines -join $now.NewLine) + $now.NewLine
            $done = "Added a new section to $($Note.Name)."
        }

        Write-TidyNotesFileAtomic -Path $Note.Path -Text $text
        $keep = $false
        Write-Host $done -ForegroundColor Green
    }
    finally {
        if (Test-Path -LiteralPath $draft) {
            if ($keep) { Write-Host "Your draft is kept here: $draft" -ForegroundColor Yellow }
            else { Remove-Item -LiteralPath $draft -Force -ErrorAction SilentlyContinue }
        }
    }
}
