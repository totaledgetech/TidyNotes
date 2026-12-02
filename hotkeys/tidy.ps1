# Run by the Win+Z hotkey (see TidyNotes.ahk): files the inbox into notes and shows a toast.
Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1')
Invoke-TidyNotesHotkey -Action Tidy
