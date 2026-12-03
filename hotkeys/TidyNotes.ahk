#Requires AutoHotkey v2.0
#SingleInstance Force
#MaxThreadsPerHotkey 4

; TidyNotes hotkeys. The scripts sit next to this file, so the repo can live anywhere.

; Win + ;   capture the clipboard into the inbox
#`;::
{
    Run('pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "' A_ScriptDir '\capture.ps1"', , "Hide")
    ; bring the topic window to the front when it appears
    if WinWait("TidyNotes - Topic",, 120)
        WinActivate()
}

; Win + Z   file the inbox into your notes
#z::
{
    Run('pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "' A_ScriptDir '\tidy.ps1"', , "Hide")
}
