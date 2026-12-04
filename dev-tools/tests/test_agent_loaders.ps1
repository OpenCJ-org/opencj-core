# Exercise installation and rollback in a disposable Windows home, without SSH.
param([scriptblock]$InstallerScript)

$ErrorActionPreference = 'Stop'
if ($InstallerScript) {
    $installer = $InstallerScript
}
else {
    $installer = Join-Path $PSScriptRoot '../scripts/install-agent-loaders.ps1'
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('opencj-agent-loaders-' + [Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($testRoot) | Out-Null
$catalogue = @(
    @{name='example'; description='Synthetic workflow'; source='.agents/skills/example/SKILL.md'; openai_yaml=$null}
    @{name='second-example'; description='Second synthetic workflow'; source='.agents/skills/second-example/SKILL.md'; openai_yaml=$null}
    @{name='private-example'; description='Private synthetic workflow'; source='/srv/private-tools/.agents/skills/private-example/SKILL.md'; openai_yaml=$null}
)
$catalogue = ConvertTo-Json -InputObject @($catalogue)
$settings = @{
    CatalogueJson = $catalogue
    SshHost = 'source.example.invalid'
    SshUser = 'operator'
    SshPort = 2222
    IdentityFile = 'C:\Keys\example'
    Checkout = '/srv/opencj-core'
    InstallHome = $testRoot
}
function Assert-True($condition, $message) {
    if (-not $condition) {
        throw $message
    }
}
try {
    foreach ($agent in @('.agents', '.claude', '.codex')) {
        $old = Join-Path $testRoot ($agent + '/skills/example')
        [IO.Directory]::CreateDirectory($old) | Out-Null
        [IO.File]::WriteAllText((Join-Path $old 'SKILL.md'), "Original $agent")
        [IO.File]::WriteAllText((Join-Path $old 'private-note.txt'), 'Preserve supporting files')
    }
    $unrelated = Join-Path $testRoot '.codex/skills/unrelated'
    [IO.Directory]::CreateDirectory($unrelated) | Out-Null
    [IO.File]::WriteAllText((Join-Path $unrelated 'SKILL.md'), 'Unrelated')
    & $installer @settings
    $codex = Join-Path $testRoot '.agents/skills/example/SKILL.md'
    $claude = Join-Path $testRoot '.claude/skills/example/SKILL.md'
    Assert-True ((Get-Content -Raw $codex) -ceq (Get-Content -Raw $claude)) 'Loader bodies differ'
    foreach ($agent in @('.agents', '.claude')) {
        $secondLoader = Join-Path $testRoot ($agent + '/skills/second-example/SKILL.md')
        Assert-True (Test-Path -LiteralPath $secondLoader) "No loader for the second catalogue entry in $agent"
    }
    $core = Get-Content -Raw $codex
    Assert-True ($core.Contains('Read `/srv/opencj-core/.agents/skills/example/SKILL.md`.')) 'Core skill source not read from the checkout'
    $private = Get-Content -Raw (Join-Path $testRoot '.claude/skills/private-example/SKILL.md')
    Assert-True ($private.Contains('Read `/srv/private-tools/.agents/skills/private-example/SKILL.md`.')) 'Private skill not read from its repository'
    Assert-True ($private.Contains('belongs to `/srv/private-tools`; read its `AGENTS.md` too.')) 'Private repository instructions not named'
    Assert-True (-not (Test-Path (Join-Path $testRoot '.codex/skills/example'))) 'Legacy duplicate remains'
    Assert-True ((Get-Content -Raw (Join-Path $unrelated 'SKILL.md')) -ceq 'Unrelated') 'Unrelated skill changed'
    $notes = @(Get-ChildItem (Join-Path $testRoot '.opencj-agent-backups') -Recurse -Filter 'private-note.txt')
    Assert-True ($notes.Count -eq 3) 'Original supporting files were not preserved'
    $before = (Get-FileHash $codex).Hash
    & $installer @settings
    Assert-True ((Get-FileHash $codex).Hash -ceq $before) 'Repeat installation changed loader contents'

    $badSettings = $settings.Clone()
    $badSettings.CatalogueJson = '[{"name":"../escape","description":"Invalid","source":"escape"}]'
    $rejected = $false
    try {
        & $installer @badSettings
    }
    catch {
        $rejected = $true
    }
    Assert-True $rejected 'Traversal name was accepted'
    $badSettings.CatalogueJson = '[{"name":"example","description":"Invalid","source":"/srv/../etc/.agents/skills/example/SKILL.md"}]'
    $rejected = $false
    try {
        & $installer @badSettings
    }
    catch {
        $rejected = $true
    }
    Assert-True $rejected 'Traversal source was accepted'
    Assert-True ((Get-FileHash $codex).Hash -ceq $before) 'Rejected input modified installed loader'

    # Inject one move failure after Codex replacement to exercise full rollback.
    $script:failureInjected = $false
    function Move-Item {
        param($LiteralPath, $Destination)
        if (-not $script:failureInjected -and $LiteralPath -like '*staged*.claude*') {
            $script:failureInjected = $true
            throw 'Synthetic installation failure'
        }
        Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination
    }
    $rolledBack = $false
    try {
        & $installer @settings
    }
    catch {
        $rolledBack = $true
    }
    finally {
        Remove-Item Function:\Move-Item
    }
    Assert-True ($rolledBack -and $script:failureInjected) 'Failure scenario did not run'
    Assert-True ((Get-FileHash $codex).Hash -ceq $before) 'Codex rollback failed'
    Assert-True ((Get-FileHash $claude).Hash -ceq $before) 'Claude rollback failed'
    Write-Output 'PASS: discovery parity, every catalogue entry, private repository sources, preservation, repeat install, invalid input and rollback'
}
finally {
    $resolved = [IO.Path]::GetFullPath($testRoot)
    $temporaryParent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ([IO.Path]::GetDirectoryName($resolved) -ceq $temporaryParent -and (Split-Path $resolved -Leaf) -like 'opencj-agent-loaders-*') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
