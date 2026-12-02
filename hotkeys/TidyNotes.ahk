#Requires AutoHotkey v2.0

#`;::
{
    Run('pwsh.exe -ExecutionPolicy Bypass -File "D:\IT\TidyNotes\legacy\capture.ps1"', "", "Hide")
}
#z::
{
    Run('pwsh.exe -ExecutionPolicy Bypass -File "D:\IT\TidyNotes\legacy\tidy.ps1"', "", "Hide")
}
