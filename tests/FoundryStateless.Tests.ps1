BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../components/powershell/foundry-stateless-agent/Azd.FoundryStateless.psd1') -Force
}
Describe 'Stateless Foundry boundaries' {
    BeforeEach {
        $script:endpoint = 'https://fixture.services.ai.azure.com/api/projects/review'
        $script:token = ConvertTo-SecureString 'synthetic-token' -AsPlainText -Force
        $script:schema = @{ type = 'object'; additionalProperties = $false; properties = @{ summary = @{ type = 'string' } }; required = @('summary') }
        $script:definition = New-AzdFoundryAgentDefinition -ModelDeployment 'gpt-6-luna' -Instructions 'Summarize supplied facts only.' -OutputSchema $script:schema
        $script:readback = @{ name = 'test-review'; version = '7'; definition = $script:definition }
        $script:response = @{ status = 'completed'; store = $false; output = @(@{ type = 'reasoning'; summary = @() }, @{ type = 'message'; role = 'assistant'; status = 'completed'; content = @(@{ type = 'output_text'; text = '{"summary":"review required"}' }) }) }
        Mock -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp {
            if ($Method -eq 'GET') { return $script:readback }
            return $script:response
        }
        $script:receipt = Test-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token
    }
    It 'sends exactly one version-bound synchronous unstored response without conversation state' {
        $result = Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'sanitized facts'
        $result.result.summary | Should -BeExactly 'review required'
        $result.receipt.schemaVersion | Should -BeExactly '1.0'
        $result.receipt.componentVersion | Should -BeExactly (Get-Module Azd.FoundryStateless).Version.ToString()
        $result.receipt.definitionSha256 | Should -Match '^[a-f0-9]{64}$'
        $result.receipt.store | Should -BeFalse
        ($result.receipt | ConvertTo-Json) | Should -Not -Match 'synthetic-token|sanitized facts|review required|instructions'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter {
            if ($Method -ne 'POST') { return $false }; $request = $BodyJson | ConvertFrom-Json -AsHashtable
            $Method -eq 'POST' -and $Uri -eq 'https://fixture.services.ai.azure.com/api/projects/review/openai/v1/responses' -and
            $request.agent_reference.version -ceq '7' -and $request.agent_reference.name -ceq 'test-review' -and
            $request.store -eq $false -and $request.background -eq $false -and $request.stream -eq $false -and
            $request.tools.Count -eq 0 -and $request.tool_choice -ceq 'none' -and $request.max_output_tokens -eq 2048 -and
            -not $request.Contains('conversation') -and -not $request.Contains('previous_response_id')
        }
    }
    It 'sends one direct agent endpoint request with the verified version override' {
        $result = Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'sanitized facts' -MaxOutputTokens 256 -UseAgentEndpoint
        $result.result.summary | Should -BeExactly 'review required'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter {
            if ($Method -ne 'POST') { return $false }
            $request = $BodyJson | ConvertFrom-Json -AsHashtable
            $Uri -ceq 'https://fixture.services.ai.azure.com/api/projects/review/agents/test-review/endpoint/protocols/openai/responses?api-version=v1' -and
            $AgentVersionOverride -ceq '7' -and $request.store -eq $false -and $request.background -eq $false -and
            $request.stream -eq $false -and $request.tools.Count -eq 0 -and $request.tool_choice -ceq 'none' -and
            $request.parallel_tool_calls -eq $false -and $request.max_output_tokens -eq 256 -and
            -not $request.Contains('agent_reference') -and -not $request.Contains('conversation') -and -not $request.Contains('previous_response_id')
        }
    }
    It 'surfaces a direct endpoint denial after one request' {
        Mock -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp {
            throw 'Foundry HTTP 403 (authentication-or-authorization). No automatic retry was performed.'
        } -ParameterFilter { $Method -eq 'POST' }
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'sanitized facts' -UseAgentEndpoint } |
            Should -Throw '*HTTP 403*'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
    It 'rejects decorated, non-Azure and ambiguous endpoints before transport: <Endpoint>' -ForEach @(
        @{ Endpoint = 'http://fixture.services.ai.azure.com/api/projects/review' }
        @{ Endpoint = 'https://fixture.services.ai.azure.com.evil.example/api/projects/review' }
        @{ Endpoint = 'https://user@fixture.services.ai.azure.com/api/projects/review' }
        @{ Endpoint = 'https://fixture.services.ai.azure.com:444/api/projects/review' }
        @{ Endpoint = 'https://fixture.services.ai.azure.com/api/projects/review?next=evil' }
        @{ Endpoint = 'https://fixture.services.ai.azure.com/api/projects/review%2fother' }
        @{ Endpoint = 'https://fixture.services.ai.azure.com/api/projects/review/../other' }
        @{ Endpoint = "https://fixture.services.ai.azure.com/api/projects/review`n" }
    ) {
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $Endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
    It 'rejects mismatched verification receipt before inference' {
        foreach ($key in @($script:receipt.Keys)) {
            $saved = $script:receipt[$key]
            $script:receipt[$key] = 'other'
            { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*receipt does not match*'
            $script:receipt[$key] = $saved
        }
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
    It 'requires every receipt binding to be a scalar string before calling the service' {
        foreach ($key in @($script:receipt.Keys)) {
            $saved = $script:receipt[$key]
            $invalidBindings = [object[]]::new(5)
            $invalidBindings[0] = @($saved)
            $invalidBindings[1] = @{ value = $saved }
            $invalidBindings[2] = 7
            $invalidBindings[3] = $true
            $invalidBindings[4] = $null
            foreach ($binding in $invalidBindings) {
                $script:receipt[$key] = $binding
                { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*receipt does not match*'
            }
            $script:receipt[$key] = $saved
        }
        # BeforeEach reads the initial receipt. Rejected invocations add no transport calls.
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter { $Method -eq 'GET' }
    }
    It 'rejects case changes and setup receipts from the previous component version' {
        $script:receipt.status = 'Verified'
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*receipt does not match*'
        $script:receipt.status = 'verified'
        $script:receipt.componentVersion = '0.1.6'
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*receipt does not match*'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly
    }
    It 'rejects changed persisted tools, instructions or schemas before inference' {
        foreach ($key in @('tools', 'instructions', 'text')) {
            $remote = $script:definition | ConvertTo-Json -Depth 40 | ConvertFrom-Json -AsHashtable
            $remote[$key] = if ($key -eq 'tools') { @(@{type='web_search'}) } else { 'changed' }
            $script:readback.definition = $remote
            { Test-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token } | Should -Throw '*differs*'
        }
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
    It 'rejects incomplete, stored or conversation-linked responses' {
        foreach ($case in @(@{key='status';value='incomplete'}, @{key='store';value=$true}, @{key='conversation';value='conv_123'}, @{key='previous_response_id';value='resp_123'})) {
            $original = $script:response[$case.key]
            $script:response[$case.key] = $case.value
            { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*cannot be used*'
            $script:response[$case.key] = $original
        }
    }
    It 'rejects tool output and refusal even when status is completed' {
        $script:response.output = @(@{ type = 'function_call'; name = 'mutate' })
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*tool call*'
        $script:response.output = @(@{ type = 'message'; role = 'assistant'; status = 'completed'; content = @(@{type='refusal';refusal='no'}) })
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*refusal*'
    }
    It 'requires exact schema validity and never exposes invalid output' {
        $script:response.output[1].content[0].text = '{"summary":"ok","approved":true}'
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts' } | Should -Throw '*reviewed JSON schema*'
    }
    It 'preserves date-shaped output strings after schema validation' {
        $timestamp = '2026-01-02T03:04:05.123+05:30'
        $script:response.output[1].content[0].text = @{ summary = $timestamp } | ConvertTo-Json -Compress
        $result = Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText 'facts'
        $result.result.summary | Should -BeOfType [string]
        $result.result.summary | Should -BeExactly $timestamp
        $result.receipt.definitionSha256 | Should -BeExactly $script:receipt.definitionSha256
    }
    It 'bounds UTF-8 input before sending any request' {
        { Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token -VerificationReceipt $script:receipt -InputText ('é' * 40000) } | Should -Throw '*UTF-8 bytes*'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
    It 'rejects external schema references and unexpected definition properties' {
        $script:schema.properties.summary = @{ '$ref' = 'https://evil.example/schema' }
        { New-AzdFoundryAgentDefinition -ModelDeployment 'gpt-6-luna' -Instructions 'safe' -OutputSchema $script:schema } | Should -Throw '*local*'
        $script:definition['connections'] = @('external')
        { Test-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -AgentVersion '7' -Definition $script:definition -AccessToken $script:token } | Should -Throw '*minimal*'
    }
    It 'creates a version once and verifies exact readback' {
        Mock -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp { return $script:readback }
        $receipt = Publish-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -Definition $script:definition -AccessToken $script:token -Confirm:$false
        $receipt.status | Should -BeExactly 'verified'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 2 -Exactly -ParameterFilter { $Method -eq 'GET' }
    }
    It 'does not retry an uncertain creation or write during WhatIf' {
        Publish-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -Definition $script:definition -AccessToken $script:token -WhatIf
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
        Mock -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp { throw 'uncertain outcome' }
        { Publish-AzdFoundryAgentVersion -ProjectEndpoint $script:endpoint -AgentName 'test-review' -Definition $script:definition -AccessToken $script:token -Confirm:$false } | Should -Throw '*uncertain*'
        Should -Invoke -ModuleName Azd.FoundryStateless Invoke-AzdFoundryHttp -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }
}
Describe 'Foundry provenance and transport invariants' {
    It 'preserves date-shaped wire strings for exact definition readback and hashing' {
        InModuleScope Azd.FoundryStateless {
            $timestamp = '2026-01-02T03:04:05.123+05:30'
            $schema = @{ type = 'object'; additionalProperties = $false; properties = @{ summary = @{ type = 'string'; const = $timestamp } }; required = @('summary') }
            $definition = New-AzdFoundryAgentDefinition -ModelDeployment model -Instructions $timestamp -OutputSchema $schema
            $wire = @{ name = 'agent'; version = '1'; definition = $definition } | ConvertTo-Json -Depth 40 -Compress
            $decoded = ConvertFrom-AzdFoundryJson $wire
            $decoded.definition.instructions | Should -BeOfType [string]
            $decoded.definition.instructions | Should -BeExactly $timestamp
            $decoded.definition.text.format.schema.properties.summary.const | Should -BeOfType [string]
            $decoded.definition.text.format.schema.properties.summary.const | Should -BeExactly $timestamp
            Mock Invoke-AzdFoundryHttp { $decoded }
            $receipt = Test-AzdFoundryAgentVersion -ProjectEndpoint 'https://fixture.services.ai.azure.com/api/projects/review' -AgentName agent -AgentVersion 1 -Definition $definition -AccessToken (ConvertTo-SecureString synthetic -AsPlainText -Force)
            $receipt.definitionSha256 | Should -BeExactly (Get-AzdFoundryTextHash (ConvertTo-AzdFoundryCanonicalJson $definition))
        }
    }
    It 'uses ordinal schema-key hashing across cultures' {
        InModuleScope Azd.FoundryStateless {
            $old = [Threading.Thread]::CurrentThread.CurrentCulture
            try {
                $value = '{"z":1,"a":2,"A":3,"é":4}' | ConvertFrom-Json -AsHashtable
                $observed = foreach ($culture in @('en-US', 'sv-SE', 'tr-TR')) {
                    [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::new($culture)
                    ConvertTo-AzdFoundryCanonicalJson $value
                }
                @($observed | Select-Object -Unique).Count | Should -Be 1
                $observed[0] | Should -BeExactly '{"A":3,"a":2,"z":1,"é":4}'
            }
            finally { [Threading.Thread]::CurrentThread.CurrentCulture = $old }
        }
    }
    It 'includes a shadowing Keys property in the exact canonical definition' {
        InModuleScope Azd.FoundryStateless {
            $value = '{"z":1,"Keys":["z"],"a":2}' | ConvertFrom-Json -AsHashtable
            ConvertTo-AzdFoundryCanonicalJson $value | Should -BeExactly '{"Keys":["z"],"a":2,"z":1}'
        }
    }
    It 'rejects an external schema reference next to a shadowing Keys property' {
        $schema = '{"type":"object","properties":{"summary":{"Keys":[],"$ref":"https://fixture.invalid/schema"}},"additionalProperties":false}' | ConvertFrom-Json -AsHashtable
        { New-AzdFoundryAgentDefinition -ModelDeployment model -Instructions 'review' -OutputSchema $schema } | Should -Throw '*local*'
    }
    It 'disables HTTP redirects and bounds both headers and body reads' {
        $source = Get-Content (Join-Path $PSScriptRoot '../components/powershell/foundry-stateless-agent/Azd.FoundryStateless.psm1') -Raw
        $source | Should -Match 'AllowAutoRedirect = \$false'
        $source | Should -Match 'ResponseHeadersRead'
        $source | Should -Match 'ContentLength -gt 1048576'
        $source | Should -Match '\$memory.Length \+ \$count -gt 1048576'
        $source | Should -Match 'CancellationTokenSource.*FromSeconds\(120\)'
        $source | Should -Not -Match 'Write-(Host|Output|Verbose|Debug).*\$(AccessToken|tokenText|BodyJson)'
    }
    It 'fails closed on unknown non-null persisted agent behavior' {
        InModuleScope Azd.FoundryStateless {
            $definition = New-AzdFoundryAgentDefinition -ModelDeployment 'model' -Instructions 'review' -OutputSchema @{type='object';additionalProperties=$false;properties=@{};required=@()}
            $remote = $definition | ConvertTo-Json -Depth 40 | ConvertFrom-Json -AsHashtable
            $remote['new_tool_binding'] = 'unexpected'
            Mock Invoke-AzdFoundryHttp { @{name='agent';version='1';definition=$remote} }
            { Test-AzdFoundryAgentVersion -ProjectEndpoint 'https://fixture.services.ai.azure.com/api/projects/review' -AgentName agent -AgentVersion 1 -Definition $definition -AccessToken (ConvertTo-SecureString synthetic -AsPlainText -Force) } | Should -Throw '*unreviewed*'
        }
    }
    It 'rejects unreviewed saved agent behavior even with a shadowing Keys field' {
        InModuleScope Azd.FoundryStateless {
            $definition = New-AzdFoundryAgentDefinition -ModelDeployment model -Instructions review -OutputSchema @{type='object';additionalProperties=$false;properties=@{}}
            $remote = $definition | ConvertTo-Json -Depth 30 | ConvertFrom-Json -AsHashtable
            $remote['harness'] = @{ type = 'fixture' }
            $remote['Keys'] = @()
            Mock Invoke-AzdFoundryHttp { @{name='agent';version='1';definition=$remote} }
            { Test-AzdFoundryAgentVersion -ProjectEndpoint 'https://fixture.services.ai.azure.com/api/projects/review' -AgentName agent -AgentVersion 1 -Definition $definition -AccessToken (ConvertTo-SecureString synthetic -AsPlainText -Force) } | Should -Throw '*unreviewed*'
        }
    }
    It 'rejects a case-variant extra saved definition field' {
        InModuleScope Azd.FoundryStateless {
            $definition = New-AzdFoundryAgentDefinition -ModelDeployment model -Instructions review -OutputSchema @{type='object';additionalProperties=$false;properties=@{}}
            $wire = $definition | ConvertTo-Json -Depth 30 -Compress
            $remote = ConvertFrom-AzdFoundryJson -Json ($wire.Insert(1, '"Tools":["fixture"],')) -ProviderMetadata:$false
            Mock Invoke-AzdFoundryHttp { @{name='agent';version='1';definition=$remote} }
            { Test-AzdFoundryAgentVersion -ProjectEndpoint 'https://fixture.services.ai.azure.com/api/projects/review' -AgentName agent -AgentVersion 1 -Definition $definition -AccessToken (ConvertTo-SecureString synthetic -AsPlainText -Force) } | Should -Throw '*unreviewed*'
        }
    }
}

Describe 'Foundry runtime failure evidence' {
    BeforeAll {
        Add-Type -TypeDefinition @"
using System;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public sealed class FoundryTestHandler : HttpMessageHandler
{
    private readonly HttpStatusCode status;
    private readonly string body;
    private readonly Exception fault;
    private readonly bool failContentDisposal;
    private readonly byte[] wireBytes;
    private readonly bool understateContentLength;
    public int Calls { get; private set; }
    public bool Disposed { get; private set; }
    public string VersionOverride { get; private set; }
    public string PathAndQuery { get; private set; }
    public string RequestBody { get; private set; }

    public FoundryTestHandler(int status, string body, Exception fault) : this(status, body, fault, false) { }

    public FoundryTestHandler(int status, byte[] wireBytes) : this(status, wireBytes, false) { }

    public FoundryTestHandler(int status, byte[] wireBytes, bool understateContentLength) : this(status, null, null, false)
    {
        this.wireBytes = wireBytes;
        this.understateContentLength = understateContentLength;
    }

    public FoundryTestHandler(int status, string body, Exception fault, bool failContentDisposal)
    {
        this.status = (HttpStatusCode)status;
        this.body = body;
        this.fault = fault;
        this.failContentDisposal = failContentDisposal;
    }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        Calls++;
        PathAndQuery = request.RequestUri.PathAndQuery;
        RequestBody = request.Content?.ReadAsStringAsync().GetAwaiter().GetResult();
        if (request.Headers.TryGetValues("x-agent-version-override", out var versions))
            VersionOverride = versions.Single();
        if (fault != null)
            return Task.FromException<HttpResponseMessage>(fault);
        HttpContent content = wireBytes != null ? new ByteArrayContent(wireBytes) :
            failContentDisposal ? new FaultyContent(body) : new StringContent(body);
        if (understateContentLength)
            content.Headers.ContentLength = 1;
        return Task.FromResult(new HttpResponseMessage(status) { Content = content });
    }

    protected override void Dispose(bool disposing)
    {
        Disposed = true;
        base.Dispose(disposing);
    }

    private sealed class FaultyContent : StringContent
    {
        public FaultyContent(string content) : base(content) { }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
            if (disposing)
                throw new InvalidOperationException("private-fixture-marker");
        }
    }
}
"@
    }

    BeforeEach {
        $script:fakeEndpoint = 'https://fixture.services.ai.azure.com/api/projects/review'
        $script:fakeToken = ConvertTo-SecureString 'fixture-bearer-token' -AsPlainText -Force
        $schema = @{ type = 'object'; additionalProperties = $false; properties = @{ status = @{ type = 'string'; enum = @('ready') } }; required = @('status') }
        $script:fakeDefinition = New-AzdFoundryAgentDefinition -ModelDeployment 'gpt-6-luna' -Instructions 'Return the fixture result.' -OutputSchema $schema
        $setupBody = @{ name = 'fixture-agent'; version = '1'; definition = $script:fakeDefinition } | ConvertTo-Json -Depth 25 -Compress
        $script:fixtureHandler = [FoundryTestHandler]::new(200, $setupBody, $null)
        Mock -ModuleName Azd.FoundryStateless New-AzdFoundryHttpClient {
            [Net.Http.HttpClient]::new($script:fixtureHandler)
        }
        $script:fakeReceipt = Test-AzdFoundryAgentVersion -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken
        $script:fakeResponse = @{
            status = 'completed'; store = $false
            output = @(@{ type = 'message'; role = 'assistant'; status = 'completed'; content = @(@{ type = 'output_text'; text = '{"status":"ready"}' }) })
        }
    }

    It 'sends the exact version header and distinguishes the version echo (<Echo>)' -ForEach @(
        @{ Echo = $true; ExpectedServiceVersion = '1' }
        @{ Echo = $false; ExpectedServiceVersion = $null }
    ) {
        if ($Echo) { $script:fakeResponse.agent_reference = @{ name = 'fixture-agent'; version = '1' } }
        $script:fixtureHandler = [FoundryTestHandler]::new(200, ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress), $null)
        $result = Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        $result.result.status | Should -BeExactly 'ready'
        $result.receipt.agentVersion | Should -BeExactly '1'
        $result.receipt.Contains('serviceAgentVersion') | Should -BeTrue
        $result.receipt.serviceAgentVersion | Should -Be $ExpectedServiceVersion
        $result.receipt.httpStatus | Should -Be 200
        $script:fixtureHandler.VersionOverride | Should -BeExactly '1'
        $script:fixtureHandler.PathAndQuery | Should -BeExactly '/api/projects/review/agents/fixture-agent/endpoint/protocols/openai/responses?api-version=v1'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'records request and service store evidence separately on the opted-in direct route (<Echo>)' -ForEach @(
        @{ Echo = $false }
        @{ Echo = $true }
    ) {
        if (-not $Echo) { $script:fakeResponse.Remove('store') }
        $script:fixtureHandler = [FoundryTestHandler]::new(200, ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress), $null)
        $result = Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'synthetic fixture' -UseAgentEndpoint -AllowMissingStoreEcho
        $result.result.status | Should -BeExactly 'ready'
        $result.receipt.requestStore | Should -BeOfType [bool]
        $result.receipt.requestStore | Should -BeFalse
        $result.receipt.Contains('store') | Should -BeTrue
        if ($Echo) {
            $result.receipt.store | Should -BeOfType [bool]
            $result.receipt.store | Should -BeFalse
        }
        else { ($null -eq $result.receipt.store) | Should -BeTrue }
        $wire = $script:fixtureHandler.RequestBody | ConvertFrom-Json -AsHashtable
        $wire.store | Should -BeOfType [bool]
        $wire.store | Should -BeFalse
        $wire.background | Should -BeFalse
        $wire.stream | Should -BeFalse
        $wire.tools.Count | Should -Be 0
        $wire.tool_choice | Should -BeExactly 'none'
        foreach ($key in 'conversation', 'previous_response_id', 'agent_reference') {
            $wire.Contains($key) | Should -BeFalse
        }
        $script:fixtureHandler.PathAndQuery | Should -BeExactly '/api/projects/review/agents/fixture-agent/endpoint/protocols/openai/responses?api-version=v1'
        $script:fixtureHandler.VersionOverride | Should -BeExactly '1'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'requires an explicit store echo on the project route and blocks its compatibility opt-in before transport' {
        $script:fakeResponse.Remove('store')
        $script:fixtureHandler = [FoundryTestHandler]::new(200, ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress), $null)
        $params = @{
            ProjectEndpoint = $script:fakeEndpoint; AgentName = 'fixture-agent'; AgentVersion = '1'
            Definition = $script:fakeDefinition; AccessToken = $script:fakeToken; VerificationReceipt = $script:fakeReceipt
            InputText = 'synthetic fixture'
        }
        { Invoke-AzdFoundryStatelessResponse @params -AllowMissingStoreEcho } | Should -Throw '*requires -UseAgentEndpoint*'
        $script:fixtureHandler.Calls | Should -Be 0
        $failure = $null
        try { Invoke-AzdFoundryStatelessResponse @params }
        catch { $failure = $_.Exception }
        $failure.Data['AzdFoundryValidationReason'] | Should -BeExactly 'StoreMissing'
        $script:fixtureHandler.PathAndQuery | Should -BeExactly '/api/projects/review/openai/v1/responses'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'rejects <Case> with the direct compatibility option enabled' -ForEach @(
        @{ Case = 'explicit null'; Set = @{ store = $null }; Reason = 'StoreTypeInvalid' }
        @{ Case = 'true'; Set = @{ store = $true }; Reason = 'StoreEnabled' }
        @{ Case = 'a false-looking string'; Set = @{ store = 'false' }; Reason = 'StoreTypeInvalid' }
        @{ Case = 'an array containing false'; Set = @{ store = @($false) }; Reason = 'StoreTypeInvalid' }
        @{ Case = 'true with a shadowing Keys field'; Set = @{ Keys = @(); store = $true }; Reason = 'StoreEnabled' }
        @{ Case = 'null with shadowing Keys and GetEnumerator fields'; Set = @{ Keys = 'unrelated'; GetEnumerator = 'unrelated'; store = $null }; Reason = 'StoreTypeInvalid' }
        @{ Case = 'a case-variant key even with false'; Set = @{ Store = $false }; Reason = 'StoreMissing' }
        @{ Case = 'case-variant explicit true'; Set = @{ STORE = $true }; Reason = 'StoreMissing' }
        @{ Case = 'case-variant true with a shadowing Keys field'; Set = @{ Keys = @(); STORE = $true }; Reason = 'StoreMissing' }
        @{ Case = 'a duplicate field'; Insert = '"store":false,"st\u006fre":true,'; Stage = 'response-decoding' }
        @{ Case = 'background'; Set = @{ background = $true }; Reason = 'BackgroundInvalid' }
        @{ Case = 'streaming'; Set = @{ stream = $true }; Reason = 'StreamInvalid' }
        @{ Case = 'a linked conversation'; Set = @{ conversation = 'private-fixture-marker' }; Reason = 'ConversationLinked' }
        @{ Case = 'a prior response'; Set = @{ previous_response_id = 'private-fixture-marker' }; Reason = 'PreviousResponseLinked' }
        @{ Case = 'an incomplete response without an echo'; Set = @{ status = 'incomplete'; incomplete_details = @{ reason = 'max_output_tokens' } }; Reason = 'StatusNotCompleted' }
        @{ Case = 'a tool call'; Set = @{ output = @(@{ type = 'function_call'; name = 'private-fixture-marker' }) }; Reason = 'OutputItemUnsupported' }
        @{ Case = 'a mismatched version'; Set = @{ agent_reference = @{ name = 'fixture-agent'; version = '2' } }; Stage = 'version-selection' }
    ) {
        $script:fakeResponse.Remove('store')
        if ($Set) {
            foreach ($entry in $Set.GetEnumerator()) { $script:fakeResponse[$entry.Key] = $entry.Value }
        }
        $wire = $script:fakeResponse | ConvertTo-Json -Depth 10 -Compress
        if ($Insert) { $wire = $wire.Insert(1, $Insert) }
        $script:fixtureHandler = [FoundryTestHandler]::new(200, $wire, $null)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint -AllowMissingStoreEcho
        }
        catch { $failure = $_.Exception }
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly ($Stage ?? 'response-validation')
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be 200
        $failure.Data['AzdFoundryValidationReason'] | Should -Be $Reason
        $failure.Data.Contains('AzdFoundryFailureDetail') | Should -BeFalse
        ($failure.ToString() + ($failure.Data | ConvertTo-Json -Compress)) | Should -Not -Match 'private-fixture-marker|fixture-bearer-token'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'rejects HTTP <Status> on the <Route> Responses route with a completed-looking body and sends only one request' -ForEach @(
        @{ Status = 206; Route = 'project' }
        @{ Status = 206; Route = 'direct' }
        @{ Status = 404; Route = 'project' }
        @{ Status = 503; Route = 'direct' }
    ) {
        $body = $script:fakeResponse | ConvertTo-Json -Depth 10 -Compress
        $script:fixtureHandler = [FoundryTestHandler]::new($Status, $body, $null)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint:($Route -eq 'direct') | Out-Null
        }
        catch {
            $failure = $_.Exception
        }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly 'http-response'
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be $Status
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'reports <Stage> with only a verified HTTP status when one was observed' -ForEach @(
        @{ Stage = 'http-response'; Status = 403 }
        @{ Stage = 'timeout'; Status = $null }
        @{ Stage = 'cancellation'; Status = $null }
        @{ Stage = 'transport-exception'; Status = $null }
        @{ Stage = 'runtime-exception'; Status = $null }
        @{ Stage = 'response-decoding'; Status = 200 }
        @{ Stage = 'version-selection'; Status = 200 }
        @{ Stage = 'response-validation'; Status = 200 }
    ) {
        $fault = $null
        $body = 'private-fixture-marker'
        switch ($Stage) {
            'timeout' { $fault = [Threading.Tasks.TaskCanceledException]::new('private-fixture-marker', [TimeoutException]::new('private-fixture-marker')) }
            'cancellation' { $fault = [OperationCanceledException]::new('private-fixture-marker') }
            'transport-exception' { $fault = [Net.Http.HttpRequestException]::new('private-fixture-marker') }
            'runtime-exception' { $fault = [InvalidOperationException]::new('private-fixture-marker') }
            'version-selection' {
                $script:fakeResponse.agent_reference = @{ name = 'fixture-agent'; version = '2' }
                $body = $script:fakeResponse | ConvertTo-Json -Depth 10 -Compress
            }
            'response-validation' {
                $script:fakeResponse.store = $true
                $script:fakeResponse.error = 'private-fixture-marker'
                $body = $script:fakeResponse | ConvertTo-Json -Depth 10 -Compress
            }
        }
        $script:fixtureHandler = [FoundryTestHandler]::new([int]$Status, $body, $fault)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        }
        catch {
            $failure = $_.Exception
        }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly $Stage
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be $Status
        if ($Stage -eq 'response-validation') {
            $failure.Data['AzdFoundryValidationReason'] | Should -BeExactly 'ServiceErrorPresent'
        }
        else { $failure.Data.Contains('AzdFoundryValidationReason') | Should -BeFalse }
        ($failure.ToString() + ($failure.Data | ConvertTo-Json -Compress)) | Should -Not -Match 'private-fixture-marker|fixture-bearer-token'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'retains only the allowlisted incomplete detail for <Case>' -ForEach @(
        @{ Case = 'empty output'; ExpectedDetail = 'max_output_tokens' }
        @{ Case = 'partial assistant output'; ExpectedDetail = 'max_output_tokens'; Envelope = @{
            output = @(@{ type = 'message'; role = 'assistant'; status = 'incomplete'; content = @(@{ type = 'output_text'; text = 'private-fixture-marker' }) })
            tools = @(); agent_reference = @{ type = 'agent_reference'; name = 'fixture-agent'; version = '1' }
        } }
        @{ Case = 'other reason'; Reason = 'private-fixture-marker' }
        @{ Case = 'case variant'; Reason = 'MAX_OUTPUT_TOKENS' }
        @{ Case = 'non-ordinal variant'; Reason = "max_output_tokens`u{00AD}" }
        @{ Case = 'reason array'; Reason = @('max_output_tokens') }
        @{ Case = 'reason object'; Reason = @{ value = 'max_output_tokens' } }
        @{ Case = 'status array'; Envelope = @{ status = @('incomplete') } }
        @{ Case = 'case-variant status'; Envelope = @{ status = 'INCOMPLETE' } }
        @{ Case = 'completed status'; Envelope = @{ status = 'completed' } }
        @{ Case = 'details array'; Envelope = @{ incomplete_details = @(@{ reason = 'max_output_tokens' }) } }
        @{ Case = 'missing details'; Envelope = @{ incomplete_details = $null } }
        @{ Case = 'stored'; Envelope = @{ store = $true } }
        @{ Case = 'background'; Envelope = @{ background = $true } }
        @{ Case = 'conversation'; Envelope = @{ conversation = 'private-fixture-marker' } }
        @{ Case = 'service error'; Envelope = @{ error = 'private-fixture-marker' } }
        @{ Case = 'tool output'; Envelope = @{ output = @(@{ type = 'function_call' }) } }
        @{ Case = 'configured tool'; Envelope = @{ tools = @(@{ type = 'function' }) } }
        @{ Case = 'refusal output'; Envelope = @{
            output = @(@{ type = 'message'; role = 'assistant'; content = @(@{ type = 'refusal'; refusal = 'private-fixture-marker' }) })
        } }
        @{ Case = 'another version'; Envelope = @{ agent_reference = @{ name = 'fixture-agent'; version = '2' } } }
        @{ Case = 'malformed echo'; Envelope = @{ agent_reference = @{ name = 'fixture-agent'; version = @('1') } } }
        @{ Case = 'case-variant reason key'; RawDetails = '{"Reason":"max_output_tokens"}' }
        @{ Case = 'duplicate reason'; RawDetails = '{"reason":"max_output_tokens","reason":"private-fixture-marker"}'; Stage = 'response-decoding' }
        @{ Case = 'escaped duplicate reason'; RawDetails = '{"reason":"max_output_tokens","reas\u006fn":"private-fixture-marker"}'; Stage = 'response-decoding' }
        @{ Case = 'HTTP denial takes precedence'; HttpStatus = 403; Stage = 'http-response' }
    ) {
        $reasonValue = if ($null -ne $Reason) { ,$Reason } else { 'max_output_tokens' }
        $incomplete = @{
            status = 'incomplete'; store = $false; output = @()
            incomplete_details = @{ reason = $reasonValue; message = 'private-fixture-marker' }
            usage = @{ output_tokens = 256 }
        }
        if ($Envelope) {
            foreach ($key in $Envelope.Keys) { $incomplete[$key] = $Envelope[$key] }
        }
        $body = $incomplete | ConvertTo-Json -Depth 15 -Compress
        if ($RawDetails) {
            $incomplete.Remove('incomplete_details')
            $body = (($incomplete | ConvertTo-Json -Depth 15 -Compress) -replace '}$', '') + ',"incomplete_details":' + $RawDetails + '}'
        }
        $expectedStatus = $HttpStatus ?? 200
        $script:fixtureHandler = [FoundryTestHandler]::new($expectedStatus, $body, $null)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        }
        catch { $failure = $_.Exception }
        $failure | Should -Not -BeNullOrEmpty
        $failure.GetType().Name | Should -BeExactly 'AzdFoundryFailureException'
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly ($Stage ?? 'response-validation')
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be $expectedStatus
        $expectedKeys = @('AzdFoundryFailureStage', 'AzdFoundryHttpStatus')
        if (($Stage ?? 'response-validation') -eq 'response-validation') {
            $expectedKeys += 'AzdFoundryValidationReason'
            $failure.Data['AzdFoundryValidationReason'] | Should -Not -BeNullOrEmpty
        }
        if ($ExpectedDetail) {
            $expectedKeys += 'AzdFoundryFailureDetail'
            $failure.Data['AzdFoundryFailureDetail'] | Should -BeExactly $ExpectedDetail
            $failure.Data['AzdFoundryValidationReason'] | Should -BeExactly 'StatusNotCompleted'
        }
        else {
            $failure.Data.Contains('AzdFoundryFailureDetail') | Should -BeFalse
        }
        ($failure.Data.Keys | Sort-Object) -join ',' | Should -BeExactly (($expectedKeys | Sort-Object) -join ',')
        ($failure.ToString() + ($failure.Data | ConvertTo-Json -Compress)) | Should -Not -Match 'private-fixture-marker|fixture-bearer-token|output_tokens\W*256'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'rejects <Name> at <Stage> after one HTTP response' -ForEach @(
        @{ Name = 'singleton root array'; Stage = 'response-validation'; Change = { param($wire) "[$wire]" } }
        @{ Name = 'duplicate store keys'; Stage = 'response-decoding'; Change = { param($wire) $wire.Insert(1, '"store":true,') } }
        @{ Name = 'case-variant store keys'; Stage = 'response-decoding'; Change = { param($wire) $wire.Insert(1, '"Store":true,') } }
        @{ Name = 'duplicate version keys'; Stage = 'response-decoding'; Change = { param($wire) $wire.Insert(1, '"agent_reference":{"name":"fixture-agent","version":"2","version":"1"},') } }
        @{ Name = 'array status'; Stage = 'response-validation'; Change = { param($wire) $wire.Replace('"status":"completed"', '"status":["completed"]') } }
        @{ Name = 'array item type'; Stage = 'response-validation'; Change = { param($wire) $wire.Replace('"type":"message"', '"type":["message"]') } }
        @{ Name = 'scalar usage'; Stage = 'response-validation'; Change = { param($wire) $wire.Insert(1, '"usage":"private-fixture-marker",') } }
        @{ Name = 'array version'; Stage = 'response-validation'; Change = { param($wire) $wire.Insert(1, '"agent_reference":{"name":"fixture-agent","version":["1"]},') } }
        @{ Name = 'number version'; Stage = 'response-validation'; Change = { param($wire) $wire.Insert(1, '"agent_reference":{"name":"fixture-agent","version":1},') } }
        @{ Name = 'soft hyphen in name'; Stage = 'version-selection'; Change = { param($wire) $wire.Insert(1, '"agent_reference":{"name":"fixture-\u00adagent","version":"1"},') } }
    ) {
        $body = & $Change ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress)
        $script:fixtureHandler = [FoundryTestHandler]::new(200, $body, $null)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        }
        catch { $failure = $_.Exception }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly $Stage
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be 200
        $failure.ToString() | Should -Not -Match 'private-fixture-marker'
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'reports fixed validation reason <Reason> for <Case> without emitting payload or a result' -ForEach @(
        @{ Reason = 'ResponseRootInvalid'; Case = 'a root array'; WireChange = { param($wire) "[$wire]" } }
        @{ Reason = 'ServiceErrorPresent'; Case = 'private service error'; Set = @{ error = 'private-fixture-marker' } }
        @{ Reason = 'StoreMissing'; Case = 'an absent store field'; Remove = 'store' }
        @{ Reason = 'StoreTypeInvalid'; Case = 'a null store field'; Set = @{ store = $null } }
        @{ Reason = 'StoreTypeInvalid'; Case = 'a string store field'; Set = @{ store = 'private-fixture-marker' } }
        @{ Reason = 'StoreEnabled'; Case = 'a stored response'; Set = @{ store = $true } }
        @{ Reason = 'BackgroundInvalid'; Case = 'an enabled background response'; Set = @{ background = $true } }
        @{ Reason = 'BackgroundInvalid'; Case = 'a malformed background field'; Set = @{ background = @($false) } }
        @{ Reason = 'StreamInvalid'; Case = 'an enabled stream'; Set = @{ stream = $true } }
        @{ Reason = 'StreamInvalid'; Case = 'a malformed stream field'; Set = @{ stream = 'private-fixture-marker' } }
        @{ Reason = 'ConversationLinked'; Case = 'an attached conversation'; Set = @{ conversation = @{ id = 'private-fixture-marker' } } }
        @{ Reason = 'PreviousResponseLinked'; Case = 'an attached previous response'; Set = @{ previous_response_id = 'private-fixture-marker' } }
        @{ Reason = 'StatusTypeInvalid'; Case = 'an array status'; Set = @{ status = @('completed') } }
        @{ Reason = 'StatusTypeInvalid'; Case = 'a missing status'; Remove = 'status' }
        @{ Reason = 'StatusNotCompleted'; Case = 'a foreign status'; Set = @{ status = 'private-fixture-marker' } }
        @{ Reason = 'IncompleteDetailsPresent'; Case = 'contradictory incomplete details'; Set = @{ incomplete_details = @{ reason = 'private-fixture-marker' } } }
        @{ Reason = 'AgentMetadataInvalid'; Case = 'a malformed version echo'; Set = @{ agent_reference = @{ type = 'private-fixture-marker'; name = 'fixture-agent'; version = '1' } } }
        @{ Reason = 'OutputShapeInvalid'; Case = 'an object in place of an output array'; Set = @{ output = @{ text = 'private-fixture-marker' } } }
        @{ Reason = 'OutputItemShapeInvalid'; Case = 'a scalar output item'; Set = @{ output = @('private-fixture-marker') } }
        @{ Reason = 'OutputItemUnsupported'; Case = 'a tool call'; WireChange = { param($wire) $wire.Replace('"type":"message"', '"type":"function_call"') } }
        @{ Reason = 'OutputContentInvalid'; Case = 'a refusal'; WireChange = { param($wire) $wire.Replace('"type":"output_text"', '"type":"refusal"') } }
        @{ Reason = 'OutputEmpty'; Case = 'empty output'; Set = @{ output = @() } }
        @{ Reason = 'OutputTooLarge'; Case = 'over 64 KiB of UTF-8 output'; OutputText = ('é' * 32769) }
        @{ Reason = 'OutputSchemaInvalid'; Case = 'valid JSON outside the schema'; OutputText = '{"status":"private-fixture-marker"}' }
        @{ Reason = 'OutputSchemaInvalid'; Case = 'output with duplicate keys'; OutputText = '{"status":"ready","status":"ready"}' }
        @{ Reason = 'OutputJsonInvalid'; Case = 'schema-valid output exceeds the separate JSON nesting bound'; DeepOutput = $true }
        @{ Reason = 'UsageShapeInvalid'; Case = 'a scalar usage value'; Set = @{ usage = 'private-fixture-marker' } }
        @{ Reason = 'UsageTokenTypeInvalid'; Case = 'a usage object missing a token count'; Set = @{ usage = @{ output_tokens = 5; total_tokens = 7 } } }
        @{ Reason = 'UsageTokenTypeInvalid'; Case = 'a string token count'; Set = @{ usage = @{ input_tokens = 'private-fixture-marker'; output_tokens = 5; total_tokens = 7 } } }
        @{ Reason = 'UsageTokenNegative'; Case = 'a negative token count'; Set = @{ usage = @{ input_tokens = 2; output_tokens = 5; total_tokens = -731 } } }
        @{ Reason = 'ResponseTooLarge'; Case = 'an oversized content length'; LargeResponse = $true }
        @{ Reason = 'ResponseTooLarge'; Case = 'an oversized body with a misleading content length'; LargeResponse = $true; UnderstateLength = $true }
    ) {
        $script:fakeResponse.metadata = @{ fixture = 'private-fixture-marker' }
        if ($Set) {
            foreach ($key in $Set.Keys) { $script:fakeResponse[$key] = $Set[$key] }
        }
        if ($Remove) { $script:fakeResponse.Remove($Remove) }
        if ($OutputText) { $script:fakeResponse.output[0].content[0].text = $OutputText }
        if ($DeepOutput) {
            $schema = @{ type = 'object'; additionalProperties = $false; properties = @{ status = @{ const = 'ready' }; depth = $true }; required = @('status') }
            $script:fakeDefinition = New-AzdFoundryAgentDefinition -ModelDeployment 'gpt-6-luna' -Instructions 'Return the fixture result.' -OutputSchema $schema
            $setupBody = @{ name = 'fixture-agent'; version = '1'; definition = $script:fakeDefinition } | ConvertTo-Json -Depth 25 -Compress
            $script:fixtureHandler = [FoundryTestHandler]::new(200, $setupBody, $null)
            $script:fakeReceipt = Test-AzdFoundryAgentVersion -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken
            $script:fakeResponse.output[0].content[0].text = '{"status":"ready","depth":' + ('[' * 42) + '0' + (']' * 42) + '}'
        }
        if ($LargeResponse) {
            $oversized = [Text.Encoding]::UTF8.GetBytes(('private-fixture-marker' * 52000))
            $script:fixtureHandler = [FoundryTestHandler]::new(200, $oversized, [bool] $UnderstateLength)
        }
        else {
            $wire = $script:fakeResponse | ConvertTo-Json -Depth 12 -Compress
            if ($WireChange) { $wire = & $WireChange $wire }
            $script:fixtureHandler = [FoundryTestHandler]::new(200, $wire, $null)
        }
        $failure = $null
        $observed = [Collections.Generic.List[object]]::new()
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint *>&1 |
                ForEach-Object { $observed.Add($_) }
        }
        catch { $failure = $_.Exception }
        $failure.GetType().Name | Should -BeExactly 'AzdFoundryFailureException'
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly 'response-validation'
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be 200
        $failure.Data['AzdFoundryValidationReason'] | Should -BeExactly $Reason
        $failure.Data.Count | Should -Be 3
        $observed.Count | Should -Be 0
        ($failure.ToString() + ($failure.Data | ConvertTo-Json -Compress)) | Should -Not -Match 'private-fixture-marker|fixture-bearer-token|-731'
        $script:fixtureHandler.Disposed | Should -BeTrue
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'sanitizes a foreign failure tag from <Origin>' -ForEach @(
        @{ Origin = 'client creation'; Status = $null }
        @{ Origin = 'response processing'; Status = 200 }
    ) {
        $script:foreign = [InvalidOperationException]::new('private-fixture-marker')
        $script:foreign.Data['AzdFoundryFailureStage'] = 'foreign-marker'
        $script:foreign.Data['AzdFoundryHttpStatus'] = 418
        $script:foreign.Data['AzdFoundryFailureDetail'] = 'max_output_tokens'
        $script:foreign.Data['AzdFoundryValidationReason'] = 'StoreMissing'
        $script:fixtureHandler = [FoundryTestHandler]::new(200, ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress), $null)
        if ($Origin -eq 'client creation') {
            Mock -ModuleName Azd.FoundryStateless New-AzdFoundryHttpClient { throw $script:foreign }
        }
        else {
            Mock -ModuleName Azd.FoundryStateless Get-AzdFoundryTextHash {
                [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant()
            }
            Mock -ModuleName Azd.FoundryStateless Get-AzdFoundryTextHash { throw $script:foreign } -ParameterFilter { $Text -eq '{"status":"ready"}' }
        }
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        }
        catch { $failure = $_.Exception }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly 'runtime-exception'
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be $Status
        $failure.Data.Contains('AzdFoundryFailureDetail') | Should -BeFalse
        $failure.Data.Contains('AzdFoundryValidationReason') | Should -BeFalse
        ($failure.ToString() + ($failure.Data | ConvertTo-Json -Compress)) | Should -Not -Match 'private-fixture-marker|foreign-marker'
    }

    It 'preserves <Stage> and completes client disposal when response disposal throws' -ForEach @(
        @{ Status = 403; Stage = 'http-response' }
        @{ Status = 200; Stage = 'runtime-exception' }
    ) {
        $script:fixtureHandler = [FoundryTestHandler]::new($Status, ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress), $null, $true)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'private-fixture-marker' -UseAgentEndpoint
        }
        catch { $failure = $_.Exception }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly $Stage
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be $Status
        $failure.ToString() | Should -Not -Match 'private-fixture-marker'
        $script:fixtureHandler.Disposed | Should -BeTrue
        $script:fixtureHandler.Calls | Should -Be 1
    }

    It 'rejects invalid UTF-8 without exposing the response body' {
        $wire = ($script:fakeResponse | ConvertTo-Json -Depth 10 -Compress).Insert(1, '"metadata":{"source":"x-private-fixture-marker"},')
        $wireBytes = [Text.Encoding]::UTF8.GetBytes($wire)
        $wireBytes[$wire.IndexOf('x-private-fixture-marker', [StringComparison]::Ordinal)] = 0xff
        $script:fixtureHandler = [FoundryTestHandler]::new(200, $wireBytes)
        $failure = $null
        try {
            Invoke-AzdFoundryStatelessResponse -ProjectEndpoint $script:fakeEndpoint -AgentName 'fixture-agent' -AgentVersion '1' -Definition $script:fakeDefinition -AccessToken $script:fakeToken -VerificationReceipt $script:fakeReceipt -InputText 'synthetic fixture' -UseAgentEndpoint
        }
        catch { $failure = $_.Exception }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Data['AzdFoundryFailureStage'] | Should -BeExactly 'response-decoding'
        $failure.Data['AzdFoundryHttpStatus'] | Should -Be 200
        $failure.ToString() | Should -Not -Match 'private-fixture-marker'
        $script:fixtureHandler.Calls | Should -Be 1
    }
}
