# Run by the Win+; hotkey (see TidyNotes.ahk): captures the clipboard and shows a toast.
Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1')
Invoke-TidyNotesHotkey -Action Capture
