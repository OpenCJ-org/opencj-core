# Install private SSH loaders; canonical workflow bodies remain on the source host.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CatalogueJson,
    [Parameter(Mandatory)][string]$SshHost,
    [Parameter(Mandatory)][string]$SshUser,
    [Parameter(Mandatory)][ValidateRange(1, 65535)][int]$SshPort,
    [Parameter(Mandatory)][string]$IdentityFile,
    [Parameter(Mandatory)][string]$Checkout,
    [string]$InstallHome = [Environment]::GetFolderPath('UserProfile')
)

$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 emits a JSON array as one object; unroll it so each
# catalogue entry is validated and installed separately.
$skills = @($CatalogueJson | ConvertFrom-Json | ForEach-Object { $_ })
if ($skills.Count -eq 0) {
    throw 'The canonical skill catalogue is empty.'
}
if (-not [IO.Path]::IsPathRooted($InstallHome)) {
    throw 'InstallHome must be an absolute path.'
}
$installRoot = [IO.Path]::GetFullPath($InstallHome)
$seenNames = @{}
foreach ($skill in $skills) {
    if ($skill.name -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$' -or $seenNames.ContainsKey($skill.name)) {
        throw 'Invalid or duplicate skill name in catalogue.'
    }
    $expectedSource = '.agents/skills/' + $skill.name + '/SKILL.md'
    # A listed private repository's skill has an absolute source without dot segments.
    $privateSource = '^/(?:[A-Za-z0-9_-][A-Za-z0-9_.-]*/)+\.agents/skills/' + $skill.name + '/SKILL\.md$'
    $validSource = ($skill.source -ceq $expectedSource) -or ($skill.source -cmatch $privateSource)
    if (-not $validSource -or [string]::IsNullOrWhiteSpace($skill.description)) {
        throw 'Invalid canonical skill path or description.'
    }
    if ($skill.description -match '[\r\n]' -or $skill.description.Contains(': ')) {
        throw 'Loader descriptions must be single-line plain YAML values.'
    }
    $seenNames[$skill.name] = $true
}
foreach ($value in @($SshHost, $SshUser, $IdentityFile, $Checkout)) {
    if ([string]::IsNullOrWhiteSpace($value) -or $value -match '[\r\n`]') {
        throw 'SSH loader settings must be nonempty single-line values without Markdown backticks.'
    }
}

$runId = (Get-Date -Format 'yyyyMMddTHHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$backupRoot = Join-Path $installRoot ('.opencj-agent-backups/' + $runId)
$stageRoot = Join-Path $backupRoot 'staged'
$utf8 = New-Object Text.UTF8Encoding($false)
$operations = @()

# Refuse junction ancestors: a lexical path check alone cannot constrain a move.
foreach ($relative in @('.agents', '.agents/skills', '.claude', '.claude/skills', '.codex', '.codex/skills', '.opencj-agent-backups')) {
    $ancestor = Join-Path $installRoot $relative
    if (Test-Path -LiteralPath $ancestor) {
        $item = Get-Item -Force -LiteralPath $ancestor
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a regular directory: $ancestor"
        }
    }
}
[IO.Directory]::CreateDirectory($stageRoot) | Out-Null

foreach ($skill in $skills) {
    if ($skill.source.StartsWith('/')) {
        $repository = $skill.source.Substring(0, $skill.source.Length - ('/.agents/skills/' + $skill.name + '/SKILL.md').Length)
        $readLines = @(
            ('Read `' + $skill.source + '`.'),
            ('This skill belongs to `' + $repository + '`; read its `AGENTS.md` too.')
        )
    }
    else {
        $readLines = @(('Read `' + $Checkout.TrimEnd('/') + '/' + $skill.source + '`.'))
    }
    $lines = @(
        '---',
        ('name: ' + $skill.name),
        ('description: ' + $skill.description),
        '---',
        '',
        ('# ' + $skill.name),
        '',
        'This generated entry point contains no workflow copy. Read the current',
        'canonical skill over SSH before acting; resolve its relative references',
        'against its server-side directory. If it cannot be read, report that',
        'limitation instead of substituting an old local workflow.',
        '',
        ('Use Windows OpenSSH with BatchMode=yes, host `' + $SshHost + '`,'),
        ('user `' + $SshUser + '`, port `' + $SshPort + '`, and identity `' + $IdentityFile + '`.'),
        ('Canonical checkout: `' + $Checkout + '`.')
    )
    $lines += $readLines
    $lines += @(
        '',
        'Read the current core AGENTS.md and its required policies as well.',
        'Before environment, deployment or game-control work, read the private',
        'operator notes identified there. Preserve project briefs, draft status,',
        'existing work and installation limits. Do not copy source to Windows.',
        '',
        'Regenerate this loader from dev-tools/scripts/install-agent-loaders.ps1',
        'when canonical names/descriptions change. Workflow edits are read live.',
        ''
    )
    foreach ($agent in @('.agents', '.claude')) {
        $staged = Join-Path $stageRoot ($agent + '/' + $skill.name)
        [IO.Directory]::CreateDirectory($staged) | Out-Null
        [IO.File]::WriteAllText((Join-Path $staged 'SKILL.md'), ($lines -join "`n"), $utf8)
        if ($skill.openai_yaml) {
            [IO.Directory]::CreateDirectory((Join-Path $staged 'agents')) | Out-Null
            [IO.File]::WriteAllText((Join-Path $staged 'agents/openai.yaml'), $skill.openai_yaml, $utf8)
        }
    }
    foreach ($agent in @('.agents', '.claude', '.codex')) {
        $target = [IO.Path]::GetFullPath((Join-Path $installRoot ($agent + '/skills/' + $skill.name)))
        $expectedParent = [IO.Path]::GetFullPath((Join-Path $installRoot ($agent + '/skills')))
        if ([IO.Path]::GetDirectoryName($target) -cne $expectedParent) {
            throw "Target escapes its skill root: $target"
        }
        $operations += [pscustomobject]@{
            Target = $target
            Backup = (Join-Path $backupRoot ('previous/' + $agent + '/' + $skill.name))
            Staged = (Join-Path $stageRoot ($agent + '/' + $skill.name))
            Retire = ($agent -eq '.codex')
            Saved = $false
            Installed = $false
        }
    }
}

try {
    foreach ($operation in $operations) {
        if (Test-Path -LiteralPath $operation.Target) {
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($operation.Backup)) | Out-Null
            Move-Item -LiteralPath $operation.Target -Destination $operation.Backup
            $operation.Saved = $true
        }
        if (-not $operation.Retire) {
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($operation.Target)) | Out-Null
            Move-Item -LiteralPath $operation.Staged -Destination $operation.Target
            $operation.Installed = $true
        }
    }
}
catch {
    # Preserve failed candidates too; restore every moved original without deletion.
    [array]::Reverse($operations)
    foreach ($operation in $operations) {
        if ($operation.Installed) {
            Move-Item -LiteralPath $operation.Target -Destination $operation.Staged
        }
        if ($operation.Saved) {
            Move-Item -LiteralPath $operation.Backup -Destination $operation.Target
        }
    }
    throw
}
Write-Output "Installed $($skills.Count) shared SSH loaders for Codex and Claude."
Write-Output "Preserved previous entries outside discovery: $backupRoot"
