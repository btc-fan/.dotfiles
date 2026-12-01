<#
install-lite.ps1: the lite AI setup for one Windows user (Claude Code, Codex).

It installs the global rules, the skills (Matt Pocock, ours, the verify skills) and the plugins
i-have-adhd and ponytail. It installs no router hooks, no RTK, no graphify, no Serena, no MCP servers.

Everything goes under one root folder (-Root, any disk): <root>\claude is the Claude config
(user variable CLAUDE_CONFIG_DIR), <root>\plugins the plugin sources, <root>\state the undo record.
Codex gets the rules and skills only when CODEX_HOME is set: they go to $env:CODEX_HOME.

Run it in a normal (not elevated) PowerShell, from a clone of this repo (the clone can sit in the root):
    powershell -NoProfile -ExecutionPolicy Bypass -File <clone>\ai\windows\install-lite.ps1 -Root D:\ai -DryRun
    powershell -NoProfile -ExecutionPolicy Bypass -File <clone>\ai\windows\install-lite.ps1 -Root D:\ai

Needs: git, python 3.9+, node (the plugin hooks run node), claude. codex is optional.
Every merge goes through ai/lib/aiconf.py: it records each change for undo and keeps owner text.
Undo: python <clone>\ai\lib\aiconf.py --state <root>\state\managed-keys.json undo, then delete <root>\claude
and the user variable CLAUDE_CONFIG_DIR.
#>
[CmdletBinding()]
param([switch]$DryRun, [string]$Root = (Join-Path $HOME '.ai-lite'))

$ErrorActionPreference = 'Stop'
# Legacy native quoting on every PowerShell: an inner double quote goes to python only as \".
$PSNativeCommandArgumentPassing = 'Legacy'
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Aiconf = Join-Path $Repo 'ai\lib\aiconf.py'
$Root = [IO.Path]::GetFullPath($Root)
$PluginsDir = Join-Path $Root 'plugins'
$ClaudeDir = Join-Path $Root 'claude'
$State = Join-Path $Root 'state\managed-keys.json'
$Tmp = Join-Path $Root 'tmp'

# Global skills from ai/adapters/tools.sh (mattpocock_link) and the project defaults from ai/bin/ai-start
# (DEFAULT_SKILLS and their callees). ai/tests/test_windows_lite.py keeps this list in sync.
$MattSkills = @(
    'grilling', 'grill-me', 'wait-what', 'writing-for-agents', 'retro', 'ask-matt',
    'grill-with-docs', 'domain-modeling', 'to-spec', 'to-tickets', 'tdd', 'pr', 'diagnosing-bugs',
    'improve-codebase-architecture', 'implement', 'research', 'handoff', 'wayfinder', 'prototype',
    'codebase-design', 'code-review'
)
$Plugins = @(
    @{ Name = 'mattpocock-skills'; Url = 'https://github.com/mattpocock/skills' },
    @{ Name = 'ponytail'; Url = 'https://github.com/DietrichGebert/ponytail' },
    @{ Name = 'i-have-adhd'; Url = 'https://github.com/ayghri/i-have-adhd' }
)

function Main {
    Test-Tools
    Set-ClaudeHome
    Install-Rules
    $Plugins | ForEach-Object { Get-Source $_.Name $_.Url }
    Install-Skills (Join-Path $ClaudeDir 'skills')
    if ($env:CODEX_HOME) { Install-Skills (Join-Path $env:CODEX_HOME 'skills') }
    Install-Plugins
    Install-Settings
    Write-Host "done. Open a new terminal (it reads CLAUDE_CONFIG_DIR), then restart every Claude and Codex session."
}

# ---------------------------------------------------------------- steps

function Test-Tools {
    $hints = @{
        git    = 'winget install --id Git.Git -e'
        python = 'winget install --id Python.Python.3.13 -e'
        node   = 'winget install --id OpenJS.NodeJS.LTS -e'
        claude = 'irm https://claude.ai/install.ps1 | iex'
    }
    $missing = @($hints.Keys | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) })
    foreach ($t in $missing) { Write-Host "missing: $t. Install: $($hints[$t])" }
    if ($missing.Count -gt 0 -and -not $DryRun) { throw "install the missing tools, open a new PowerShell, run again" }
}

function Set-ClaudeHome {
    # Claude Code keeps settings, plugins, skills and .claude.json in CLAUDE_CONFIG_DIR when it is set.
    $now = [Environment]::GetEnvironmentVariable('CLAUDE_CONFIG_DIR', 'User')
    if ($now -eq $ClaudeDir) { Write-Host "same CLAUDE_CONFIG_DIR = $ClaudeDir" }
    elseif ($DryRun) { Write-Host "[dry-run] user variable CLAUDE_CONFIG_DIR = $ClaudeDir (was: $now)" }
    else {
        [Environment]::SetEnvironmentVariable('CLAUDE_CONFIG_DIR', $ClaudeDir, 'User')
        Write-Host "set user variable CLAUDE_CONFIG_DIR = $ClaudeDir (was: $now)"
    }
    $env:CLAUDE_CONFIG_DIR = $ClaudeDir
    if (-not $DryRun) { New-Item -ItemType Directory -Force $ClaudeDir, $Tmp | Out-Null }
}

function Install-Rules {
    # ai-render needs PyYAML (it falls back to uv, which a lite machine may not have).
    # No stderr redirect: Windows PowerShell 5.1 turns native stderr into a stop error.
    & python -c "import importlib.util as u, sys; sys.exit(u.find_spec('yaml') is None)"
    if ($LASTEXITCODE -ne 0) { Invoke-Native "pip install pyyaml" { & python -m pip install --user --quiet 'pyyaml==6.0.2' } }

    $out = Join-Path $Tmp "render-$PID"
    New-Item -ItemType Directory -Force $out | Out-Null
    & python (Join-Path $Repo 'ai\bin\ai-render') --out $out --profile dev-mac | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "ai-render failed" }

    $rules = Join-Path $out 'AGENTS.md'
    Add-Content -Encoding UTF8 $rules ("`n" + (Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'lite-notes.md')))

    # A managed block, not an @import: the file stays valid on any disk. block-upsert finds its block by a
    # numeric version: the commit count, not a hash. Owner text outside the block is kept.
    $version = (& git -C $Repo rev-list --count HEAD)
    Invoke-Aiconf block-upsert (Join-Path $ClaudeDir 'CLAUDE.md') ai $version $rules
    if ($env:CODEX_HOME) { Invoke-Aiconf block-upsert (Join-Path $env:CODEX_HOME 'AGENTS.md') ai $version $rules }
    else { Write-Host "skip Codex: CODEX_HOME is not set" }
    Remove-Item -Recurse -Force $out
}

function Install-Skills([string]$dest) {
    # Upstream groups the skills by category: skills\<category>\<name>\SKILL.md.
    $matt = Join-Path $PluginsDir 'mattpocock-skills'
    $found = @{}
    Get-ChildItem -Directory -Recurse (Join-Path $matt 'skills') -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'SKILL.md') } | ForEach-Object { $found[$_.Name] = $_.FullName }
    $sources = @($MattSkills | ForEach-Object { if ($found[$_]) { $found[$_] } else { Join-Path $matt $_ } })
    $sources += @(Get-ChildItem -Directory (Join-Path $Repo 'ai\skills') | ForEach-Object { $_.FullName })

    foreach ($src in $sources) {
        $name = Split-Path -Leaf $src
        $target = Join-Path $dest $name
        $fresh = $DryRun -and $src.StartsWith($PluginsDir) -and -not (Test-Path $src)
        if ($fresh) { Write-Host "[dry-run] copy $src -> $target (after the clone)"; continue }
        if (-not (Test-Path (Join-Path $src 'SKILL.md'))) { Write-Host "skip ${name}: no SKILL.md in $src"; continue }
        if ((Test-Path $target) -and -not (Test-Path (Join-Path $target '.ai-lite'))) {
            Write-Host "skip ${target}: a folder that is not ours"; continue
        }
        if ($DryRun) { Write-Host "[dry-run] copy $src -> $target"; continue }
        # Copies, not links: a Windows symlink needs Developer Mode or an elevated shell.
        if (Test-Path $target) { Remove-Item -Recurse -Force $target }
        Copy-Item -Recurse $src $target
        New-Item -ItemType File (Join-Path $target '.ai-lite') | Out-Null
    }
    Write-Host "ok  skills in $dest"
}

function Install-Plugins {
    if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { Write-Host "skip plugins: claude missing"; return }
    $known = (& claude plugin marketplace list) -join "`n"
    foreach ($name in 'ponytail', 'i-have-adhd') {
        $dir = Join-Path $PluginsDir $name
        if ($known -match "(^|[^\w-])$([regex]::Escape($name))([^\w-]|$)") {
            Invoke-Native "claude plugin marketplace update $name" { & claude plugin marketplace update $name }
        } else {
            Invoke-Native "claude plugin marketplace add $dir" { & claude plugin marketplace add $dir }
        }
        Invoke-Native "claude plugin install $name@$name" { & claude plugin install "$name@$name" --scope user }
    }
}

function Install-Settings {
    # The i-have-adhd hook tests only that this file exists, in CLAUDE_CONFIG_DIR.
    $empty = Join-Path $Tmp "empty-$PID"
    [IO.File]::WriteAllText($empty, '')
    Invoke-Aiconf file-put (Join-Path $ClaudeDir '.i-have-adhd-always') $empty
    Remove-Item $empty

    # One knowledge store: the repo. Claude auto memory is off.
    Invoke-Aiconf json-set (Join-Path $ClaudeDir 'settings.json') autoMemoryEnabled false
}

# ---------------------------------------------------------------- helpers

# Clone or move a plugin source to its newest vX.Y.Z tag (no tags: the default branch).
function Get-Source([string]$name, [string]$url) {
    $dir = Join-Path $PluginsDir $name
    $tags = @(& git ls-remote --tags --refs $url | ForEach-Object { ($_ -split 'refs/tags/')[1] } |
        Where-Object { $_ -match '^v?\d+\.\d+\.\d+$' } |
        Sort-Object { [version]($_ -replace '^v', '') })
    $ref = if ($tags.Count -gt 0) { $tags[-1] } else { 'origin/HEAD' }

    if ($DryRun) { Write-Host "[dry-run] $name at $ref -> $dir"; return }
    if (-not (Test-Path $dir)) { Invoke-Native "git clone $url" { & git clone --quiet $url $dir } }
    Invoke-Native "git fetch $name" { & git -C $dir fetch --quiet --tags origin }
    Invoke-Native "git checkout $name $ref" { & git -C $dir -c advice.detachedHead=false checkout --quiet $ref }
    Write-Host "ok  $name at $ref"
}

function Invoke-Aiconf {
    $flags = @('--state', $State)
    if ($DryRun) { $flags += '--dry-run' }
    & python $Aiconf @flags @args
    if ($LASTEXITCODE -ne 0) { throw "aiconf $($args -join ' ') failed" }
}

function Invoke-Native([string]$what, [scriptblock]$do) {
    if ($DryRun) { Write-Host "[dry-run] $what"; return }
    & $do
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

Main
