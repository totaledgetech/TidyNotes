# Internal helpers for reading and safely modifying the inbox.

function Invoke-TidyNotesInboxLock {
    <#
    Runs a script block while holding a machine-wide lock on the inbox, so capture (which appends)
    and tidy (which removes processed entries) can never overwrite each other's changes.
    #>
    param(
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [int]$TimeoutSec = 30
    )

    $mutex    = [System.Threading.Mutex]::new($false, 'Local\TidyNotesInbox')
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne([TimeSpan]::FromSeconds($TimeoutSec)) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }   # previous holder crashed

        if (-not $acquired) { throw 'Timed out waiting for the inbox lock. Is another tidy or capture stuck?' }
        & $ScriptBlock
    }
    finally {
        if ($acquired) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Write-TidyNotesFileAtomic {
    # Writes to a temp file next to the target, then swaps it in, so a crash never leaves half a file.
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text    # an emptied inbox is valid
    )
    $tmp ="$Path.tmp-$([guid]::NewGuid().ToString('N'))"
    try {
        [System.IO.File]::WriteAllText($tmp, $Text, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Move($tmp, $Path, $true)
    }
    finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

function Read-TidyNotesInbox {
    # Returns every well-formed entry. Block is the exact text of the entry, used for removal.
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $text = [System.IO.File]::ReadAllText($Path)

    $rx = [regex]'(?s)<!-- tn:begin (\d{4}-\d{2}-\d{2} \d{2}:\d{2}) (distilled|raw)(?: topic="([^"\r\n]*)")? -->\r?\n(.*?)\r?\n<!-- tn:end -->\r?\n*'
    @($rx.Matches($text) | ForEach-Object {
        [pscustomobject]@{
            Block   = $_.Value
            Stamp   = $_.Groups[1].Value
            Status  = $_.Groups[2].Value
            Topic   = $_.Groups[3].Value
            Content = $_.Groups[4].Value
        }
    })
}

function Remove-TidyNotesInboxEntry {
    <#
    Removes one entry (by its exact block text) from the inbox. The file is re-read under the lock,
    so entries captured in the meantime are kept. Returns $true if the entry was found and removed.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Block
    )

    Invoke-TidyNotesInboxLock {
        $text  = [System.IO.File]::ReadAllText($Path)
        $index = $text.IndexOf($Block, [StringComparison]::Ordinal)
        if ($index -lt 0) { return $false }
        Write-TidyNotesFileAtomic -Path $Path -Text $text.Remove($index, $Block.Length)
        $true
    }
}

function Set-TidyNotesInboxTopic {
    # Records the topic on an entry already in the inbox. Returns $false if the entry is no longer there.
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Block,
        [Parameter(Mandatory)][string]$Topic
    )
    $safe = ConvertTo-TidyNotesSafeName $Topic
    if (-not $safe) { return $false }
    $new = ([regex]'\A(<!-- tn:begin \d{4}-\d{2}-\d{2} \d{2}:\d{2} (?:distilled|raw))(?: topic="[^"\r\n]*")?( -->)').Replace(
        $Block, [System.Text.RegularExpressions.MatchEvaluator] { param($x) "$($x.Groups[1].Value) topic=`"$safe`"$($x.Groups[2].Value)" }, 1)

    Invoke-TidyNotesInboxLock {
        $text  = [System.IO.File]::ReadAllText($Path)
        $index = $text.IndexOf($Block, [StringComparison]::Ordinal)
        if ($index -lt 0) { return $false }
        Write-TidyNotesFileAtomic -Path $Path -Text ($text.Remove($index, $Block.Length).Insert($index, $new))
        $true
    }
}

function Backup-TidyNotesInbox {
    # Copies the inbox to <notes>\.backup\inbox-<timestamp>.md and keeps the 10 newest copies.
    param([Parameter(Mandatory)][string]$NotesDir, [Parameter(Mandatory)][string]$InboxPath)

    if (-not (Test-Path -LiteralPath $InboxPath) -or (Get-Item -LiteralPath $InboxPath).Length -eq 0) { return $null }

    $dir = [System.IO.Path]::Combine($NotesDir, '.backup')
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }

    $dest = [System.IO.Path]::Combine($dir, "inbox-$(Get-Date -Format 'yyyyMMdd-HHmmss').md")
    Copy-Item -LiteralPath $InboxPath -Destination $dest

    Get-ChildItem -LiteralPath $dir -Filter 'inbox-*.md' -File |
        Sort-Object Name -Descending | Select-Object -Skip 10 |
        Remove-Item -Force -ErrorAction SilentlyContinue

    $dest
}
