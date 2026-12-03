#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\TidyNotes\TidyNotes.psd1') -Force

    $script:note = @(
        '---', 'tags: [git]', '---', '# Git', '', '## Branches', '', 'Text.', '',
        '```bash', '## not a heading', '```', '', '### Undo a branch', '',
        '## Undo a commit', '', '## Undo', '', '## Remotes ##'
    )

    function Get-Headings { param([string[]]$Lines)
        InModuleScope TidyNotes -Parameters @{ l = $Lines } { Get-TidyNotesHeading -Lines $l }
    }
    function Find-Heading { param([string]$Name)
        InModuleScope TidyNotes -Parameters @{ l = $script:note; n = $Name } {
            Find-TidyNotesHeading -Headings @(Get-TidyNotesHeading -Lines $l) -Name $n
        }
    }
}

Describe 'Listing headings' {

    It 'lists headings in order and skips code fences' {
        (Get-Headings $script:note).Text | Should -Be 'Git', 'Branches', 'Undo a branch', 'Undo a commit', 'Undo', 'Remotes'
    }

    It 'reports the level and the line' {
        $h = (Get-Headings $script:note)[2]
        $h.Level | Should -Be 3
        $h.Index | Should -Be 13
    }

    It 'skips the frontmatter' {
        (Get-Headings '---', '# not a heading', '---', '## Real').Text | Should -Be 'Real'
    }

    It 'returns nothing for an empty note' {
        @(Get-Headings @()).Count | Should -Be 0
    }
}

Describe 'Matching a section name' {

    It 'ignores case' {
        (Find-Heading 'bRANCHES').Text | Should -Be 'Branches'
    }

    It 'accepts the start of a name' {
        (Find-Heading 'rem').Text | Should -Be 'Remotes'
    }

    It 'prefers an exact match over longer names' {
        (Find-Heading 'undo').Text | Should -Be 'Undo'
    }

    It 'returns every heading that starts with an ambiguous name' {
        (Find-Heading 'und').Text | Should -Be 'Undo a branch', 'Undo a commit', 'Undo'
    }

    It 'never matches the level 1 title' {
        @(Find-Heading 'Git').Count | Should -Be 0
    }

    It 'returns nothing for an unknown or blank name' {
        @(Find-Heading 'nope').Count | Should -Be 0
        @(Find-Heading '   ').Count | Should -Be 0
    }
}
