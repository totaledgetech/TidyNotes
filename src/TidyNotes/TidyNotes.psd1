@{
    RootModule        = 'TidyNotes.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '6f1c0a52-8d3e-4b7a-9c41-2e5b7d90a3f1'
    Author            = 'totaledgetech'
    Description       = 'TidyNotes: capture clipboard text, distill it with a local LLM, and file it into notes.'
    PowerShellVersion = '7.0'
    FunctionsToExport = @(
        'Get-TidyNotesConfig'
        'Set-TidyNotesConfig'
        'Initialize-TidyNotes'
        'Invoke-TidyNotesLlm'
        'Test-TidyNotesOllama'
        'Invoke-TidyNotesCapture'
        'Invoke-TidyNotesTidy'
        'Get-TidyNotesNote'
        'Search-TidyNotesNote'
        'Show-TidyNotesNote'
        'Show-TidyNotesSection'
        'Edit-TidyNotesNote'
        'Test-TidyNotesModel'
        'Update-TidyNotesIndex'
        'Install-TidyNotes'
        'Uninstall-TidyNotes'
        'Send-TidyNotesToast'
        'Invoke-TidyNotesHotkey'
        'notes'
        'editnote'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
