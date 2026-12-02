Describe 'Deployment effect warning pilot' {
    BeforeAll {
        $pilot = Join-Path (Split-Path $PSScriptRoot -Parent) 'examples/deployment-effect-warnings'
        $renderer = Join-Path $pilot 'Get-DeploymentEffectWarning.ps1'
        $schema = Join-Path $pilot 'deployment-effect-warning.schema.json'
    }

    It 'renders matching text and JSON for <Template> <Phase>' -ForEach @(
        @{ Template = 'azd-device-cleanup'; Phase = 'firstRun'; Codes = 'device-fresh,device-resources'; Expected = 'attach an inert runbook' }
        @{ Template = 'azd-device-cleanup'; Phase = 'rerun'; Codes = 'device-linked,device-linked-writes,device-partial'; Expected = 'Active device settings can remain active' }
        @{ Template = 'azd-device-cleanup'; Phase = 'teardown'; Codes = 'device-arm-down,device-retained'; Expected = 'soft-deleted vault and archives' }
        @{ Template = 'azd-pim'; Phase = 'firstRun'; Codes = 'pim-plan,pim-enforce'; Expected = 'Azure provisioning can occur before' }
        @{ Template = 'azd-pim'; Phase = 'rerun'; Codes = 'pim-rerun,pim-rerun-apply'; Expected = 'native read-only planner does not load that state' }
        @{ Template = 'azd-pim'; Phase = 'teardown'; Codes = 'pim-owned,pim-adopted,pim-retained,pim-session-revocation-retained,pim-azure-down'; Expected = 'Tenant cleanup defaults to off' }
    ) {
        $json = & $renderer -Template $Template -Phase $Phase -Format Json
        ($json | Test-Json -SchemaFile $schema -ErrorAction Stop) | Should -BeTrue
        $record = $json | ConvertFrom-Json
        $record.phase | Should -BeExactly $Phase
        $record.source.repository | Should -BeExactly "nathanmcnulty/$Template"
        ($record.effects.code -join ',') | Should -BeExactly $Codes

        $text = (& $renderer -Template $Template -Phase $Phase) -join "`n"
        $text | Should -Match ([regex]::Escape($record.source.commit))
        $text | Should -Match ([regex]::Escape($Expected))
        $text | Should -Match 'Target state is unknown. This warning grants no approval.'
        foreach ($effect in $record.effects) {
            $text | Should -Match ([regex]::Escape("[$($effect.disposition)] "))
            $text | Should -Match ([regex]::Escape(($effect.evidence -join ', ')))
        }
    }

    It 'reports <Code> and its exact evidence in standalone <Template> <Phase> output' -ForEach @(
        @{
            Template = 'azd-device-cleanup'
            Phase = 'rerun'
            Commit = '7f34b49503c287b9ef9fa0490d67b97b745beb92'
            Code = 'device-linked-writes'
            Disposition = 'unknown'
            Evidence = @('scripts/postprovision.ps1#L405-L419', 'scripts/postprovision.ps1#L467-L489')
            Message = 'A verified linked rerun can restore missing vault RBAC or Microsoft Graph app-role grants and republish the runbook.'
        }
        @{
            Template = 'azd-pim'
            Phase = 'rerun'
            Commit = '48bdbadb6a02c06fb4144e616ed9562b905b36ec'
            Code = 'pim-rerun-apply'
            Disposition = 'unknown'
            Evidence = @('scripts/Post-Provision.ps1#L85-L100')
            Message = 'A generic PIM rerun in enforced mode can invoke Invoke-AzdPimApply and mutate tenant policy.'
        }
        @{
            Template = 'azd-pim'
            Phase = 'teardown'
            Commit = '48bdbadb6a02c06fb4144e616ed9562b905b36ec'
            Code = 'pim-session-revocation-retained'
            Disposition = 'retained'
            Evidence = @('README.md#L54', 'scripts/Pre-Down.ps1#L33-L58')
            Message = 'If previously configured, tenant cleanup leaves the session-revocation app registration and service principal, Graph permissions, custom extensions, and custom-extension role links in place. Their existence is unknown.'
        }
    ) {
        $record = & $renderer -Template $Template -Phase $Phase -Format Json | ConvertFrom-Json
        $record.source.commit | Should -BeExactly $Commit
        $record.targetState | Should -BeExactly 'unknown'
        $effect = @($record.effects | Where-Object code -CEQ $Code)
        $effect.Count | Should -Be 1
        $effect[0].disposition | Should -BeExactly $Disposition
        ($effect[0].evidence -join ', ') | Should -BeExactly ($Evidence -join ', ')

        $text = (& $renderer -Template $Template -Phase $Phase) -join "`n"
        $text | Should -MatchExactly ([regex]::Escape("[$Disposition] $Message`n  Source files: $($Evidence -join ', ')"))
    }

    It 'rejects <Name> in the closed pilot format' -ForEach @(
        @{ Name = 'consent'; Change = { param($r) $r.approved = $true } }
        @{ Name = 'unreviewed source'; Change = { param($r) $r.source.commit = 'a' * 40 } }
        @{ Name = 'claimed target knowledge'; Change = { param($r) $r.targetState = 'verified' } }
        @{ Name = 'missing evidence'; Change = { param($r) $r.effects[0].evidence = @() } }
        @{ Name = 'unregistered evidence'; Change = { param($r) $r.effects[0].evidence = @('../../.azure/config') } }
        @{ Name = 'display command'; Change = { param($r) $r.effects[0].command = 'azd down' } }
        @{ Name = 'raw producer data'; Change = { param($r) $r.effects[0].evidence = @('https://example.invalid/?sig=fixture') } }
        @{ Name = 'unsupported version'; Change = { param($r) $r.schemaVersion = '2.0' } }
    ) {
        $record = (& $renderer -Template azd-pim -Phase teardown -Format Json) | ConvertFrom-Json -AsHashtable
        & $Change $record
        ($record | ConvertTo-Json -Depth 8 | Test-Json -SchemaFile $schema -ErrorAction SilentlyContinue) |
            Should -BeFalse
    }
}
