# Internal: the topic of a capture. The model suggests one, the user confirms or changes it in a small
# window, and tidy then files the entry there without asking the model.

function Get-TidyNotesTopicSuggestion {
    <#
    Asks the model what the text is about. It deliberately does not see the list of notes (small models
    drift towards whatever is listed); the answer is matched against the notes here instead.
    Returns '' when no suggestion is available.
    #>
    param(
        [Parameter(Mandatory)][string]$Text,
        [AllowEmptyCollection()][object[]]$Index = @()
    )

    $system = 'Name the main subject of the text in 1 to 3 words: the product, tool or technology it is about. For example: Docker, PowerShell, BitLocker. Answer with the name only.'
    if ($Text.Length -gt 3000) { $Text = $Text.Substring(0, 3000) }

    try { $answer = Invoke-TidyNotesLlm -Stage Capture -System $system -Prompt "<<<`n$Text`n>>>" -TimeoutSec 60 }
    catch { return '' }

    $name = ConvertTo-TidyNotesSafeName ($answer -replace '(?i)^\s*(topic|subject|name)\s*:\s*', '' -replace '["''<>]', '')
    if (-not $name) { return '' }

    $note = $Index | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if (-not $note -and $Index.Count -gt 0) { $note = Find-TidyNotesNoteNamedIn -Index $Index -Text $name }
    if ($note) { return $note.Name }
    $name
}

function New-TidyNotesTopicForm {
    # Builds the topic window. Separate from showing it, so it can be tested and previewed.
    param(
        [AllowEmptyString()][string]$Heading,
        [AllowEmptyString()][string]$Suggestion,
        [AllowEmptyCollection()][string[]]$NoteNames = @(),
        [AllowEmptyString()][AllowNull()][string]$IconPath
    )

    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    if (-not ('TidyNotes.Window' -as [type])) {
        Add-Type -Namespace TidyNotes -Name Window -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr hWnd);
'@
    }
    try { $null = [System.Windows.Forms.Application]::SetHighDpiMode('PerMonitorV2') } catch { }
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $ink    = [System.Drawing.Color]::FromArgb(32, 32, 36)
    $muted  = [System.Drawing.Color]::FromArgb(105, 105, 115)
    $accent = [System.Drawing.Color]::FromArgb(0, 103, 192)
    $font   = [System.Drawing.Font]::new('Segoe UI', 10)

    $form = [System.Windows.Forms.Form]::new()
    $form.SuspendLayout()
    $form.AutoScaleDimensions = [System.Drawing.SizeF]::new(96, 96)
    $form.AutoScaleMode   = 'Dpi'
    $form.Text            = 'TidyNotes - Topic'
    $form.ClientSize      = [System.Drawing.Size]::new(460, 232)
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox     = $false
    $form.MinimizeBox     = $false
    $form.StartPosition   = 'CenterScreen'
    $form.TopMost         = $true
    $form.BackColor       = [System.Drawing.Color]::White
    $form.ForeColor       = $ink
    $form.Font            = $font

    $add = {
        param($control, $x, $y, $w, $h)
        $control.SetBounds($x, $y, $w, $h)
        $form.Controls.Add($control)
        $control
    }

    $textLeft = 20
    if ($IconPath -and (Test-Path -LiteralPath $IconPath)) {
        $stream = [System.IO.MemoryStream]::new([System.IO.File]::ReadAllBytes($IconPath))
        $image  = [System.Drawing.Bitmap]::new($stream)
        $picture = [System.Windows.Forms.PictureBox]::new()
        $picture.Image    = $image
        $picture.SizeMode = 'Zoom'
        $null = & $add $picture 20 18 52 52
        $small = [System.Drawing.Bitmap]::new($image, 64, 64)
        $form.Icon = [System.Drawing.Icon]::FromHandle($small.GetHicon())
        $textLeft = 86
    }

    $title = [System.Windows.Forms.Label]::new()
    $title.Text = 'Note captured'
    $title.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 13)
    $null = & $add $title $textLeft 18 (440 - $textLeft) 26

    $sub = [System.Windows.Forms.Label]::new()
    $sub.Text = $Heading
    $sub.ForeColor = $muted
    $sub.AutoEllipsis = $true
    $sub.UseMnemonic = $false
    $null = & $add $sub $textLeft 47 (440 - $textLeft) 22

    $label = [System.Windows.Forms.Label]::new()
    $label.Text = if ($Suggestion) { 'Topic (suggested by AI, change it if needed)' } else { 'Topic' }
    $null = & $add $label 20 88 420 22

    $box = [System.Windows.Forms.ComboBox]::new()
    $box.Name = 'Topic'
    $box.DropDownStyle      = 'DropDown'
    $box.Font               = [System.Drawing.Font]::new('Segoe UI', 11)
    $box.AutoCompleteMode   = 'SuggestAppend'
    $box.AutoCompleteSource = 'ListItems'
    $box.MaxLength          = 50
    foreach ($n in ($NoteNames | Sort-Object)) { $null = $box.Items.Add($n) }
    $box.Text = $Suggestion
    $null = & $add $box 20 112 420 28

    $status = [System.Windows.Forms.Label]::new()
    $status.Name = 'Status'
    $status.ForeColor = $muted
    $status.UseMnemonic = $false
    $null = & $add $status 20 146 420 22

    $names = @($NoteNames)
    $update = {
        $typed = $box.Text.Trim()
        $match = $names | Where-Object { $_ -eq $typed } | Select-Object -First 1
        $status.Text = if (-not $typed) { 'No topic: AI will decide where it goes.' }
                       elseif ($match)  { "Will be added to your note '$match'." }
                       else             { "Will create a new note '$typed'." }
    }.GetNewClosure()
    $box.add_TextChanged($update)
    & $update

    $save = [System.Windows.Forms.Button]::new()
    $save.Name = 'Save'
    $save.Text = 'Save'
    $save.DialogResult = 'OK'
    $save.FlatStyle = 'Flat'
    $save.FlatAppearance.BorderSize = 0
    $save.BackColor = $accent
    $save.ForeColor = [System.Drawing.Color]::White
    $null = & $add $save 330 182 110 34

    $skip = [System.Windows.Forms.Button]::new()
    $skip.Name = 'Skip'
    $skip.Text = 'Let AI decide'
    $skip.DialogResult = 'Cancel'
    $skip.FlatStyle = 'Flat'
    $skip.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(200, 200, 206)
    $null = & $add $skip 192 182 128 34

    $form.AcceptButton = $save
    $form.CancelButton = $skip
    $form.add_Shown({
        # The hotkey starts PowerShell hidden, so ask explicitly to be shown and focused.
        [TidyNotes.Window]::ShowWindow($this.Handle, 5) | Out-Null
        [TidyNotes.Window]::SetForegroundWindow($this.Handle) | Out-Null
        $this.Activate()
        $c = $this.Controls['Topic']; $null = $c.Focus(); $c.SelectAll()
    })
    $form.ResumeLayout($false)
    $form
}

function Show-TidyNotesTopicDialog {
    # Shows the window and waits. Returns the chosen topic, or '' to let the AI decide.
    param(
        [AllowEmptyString()][string]$Heading,
        [AllowEmptyString()][string]$Suggestion,
        [AllowEmptyCollection()][string[]]$NoteNames = @(),
        [AllowEmptyString()][AllowNull()][string]$IconPath
    )

    $form = New-TidyNotesTopicForm -Heading $Heading -Suggestion $Suggestion -NoteNames $NoteNames -IconPath $IconPath
    try {
        if ($form.ShowDialog() -eq 'OK') { return $form.Controls['Topic'].Text.Trim() }
        ''
    }
    finally { $form.Dispose() }
}

function Request-TidyNotesTopic {
    # After a hotkey capture: suggest, ask, and record the answer on the inbox entry. Returns the topic or ''.
    param([Parameter(Mandatory)]$Capture)

    $config = Get-TidyNotesConfig
    $index  = @(Get-TidyNotesIndex -NotesDir $config.NotesDir)
    $suggestion = ''
    $heading    = [string]$Capture.Heading
    if ($Capture.Status -eq 'Distilled') {
        $suggestion = Get-TidyNotesTopicSuggestion -Text $Capture.Entry -Index $index
    }
    else { $heading = 'Saved as raw text. It will be distilled at tidy.' }

    $chosen = Show-TidyNotesTopicDialog -Heading $heading -Suggestion $suggestion `
        -NoteNames @($index | ForEach-Object { $_.Name }) -IconPath $config.IconPath
    $topic = ConvertTo-TidyNotesSafeName $chosen
    if (-not $topic) { return '' }

    $existing = $index | Where-Object { $_.Name -eq $topic } | Select-Object -First 1
    if ($existing) { $topic = $existing.Name }
    if (-not (Set-TidyNotesInboxTopic -Path $config.InboxPath -Block $Capture.Entry -Topic $topic)) {
        throw 'The topic could not be saved: the entry had already left the inbox.'
    }
    $topic
}
