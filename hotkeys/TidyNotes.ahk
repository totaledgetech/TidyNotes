#Requires AutoHotkey v2.0
#SingleInstance Force

; TidyNotes hotkeys. The scripts sit next to this file, so the repo can live anywhere.

; Win + ;   capture the clipboard into the inbox
#`;::
{
    Run('pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "' A_ScriptDir '\capture.ps1"', , "Hide")
}

; Win + Z   file the inbox into your notes
#z::
{
    Run('pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "' A_ScriptDir '\tidy.ps1"', , "Hide")
}
