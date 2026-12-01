<#
install-lite.ps1: the lite AI setup for one Windows user (Claude Code, Codex).

It installs the global rules, the skills (Matt Pocock, ours, the verify skills) and the plugins
i-have-adhd and ponytail. It installs no router hooks, no RTK, no graphify, no Serena, no MCP servers.

Run it from a clone of this repo at $HOME\.dotfiles-ai, in a normal (not elevated) PowerShell:
    powershell -NoProfile -ExecutionPolicy Bypass -File $HOME\.dotfiles-ai\ai\windows\install-lite.ps1 -DryRun
    powershell -NoProfile -ExecutionPolicy Bypass -File $HOME\.dotfiles-ai\ai\windows\install-lite.ps1

Needs: git, python 3.9+, node (the plugin hooks run node), claude. codex is optional.
Every merge goes through ai/lib/aiconf.py: it records each change for undo and keeps owner text.
Undo: python $HOME\.dotfiles-ai\ai\lib\aiconf.py undo, then remove the copied skill folders (they hold .ai-lite).
#>
[CmdletBinding()]
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
# Legacy native quoting on every PowerShell: an inner double quote goes to python only as \".
$PSNativeCommandArgumentPassing = 'Legacy'
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Aiconf = Join-Path $Repo 'ai\lib\aiconf.py'
$PluginsDir = Join-Path $HOME '.local\share\ai\plugins'
$ClaudeDir = Join-Path $HOME '.claude'
$CodexDir = Join-Path $HOME '.codex'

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
    Install-Rules
    $Plugins | ForEach-Object { Get-Source $_.Name $_.Url }
    Install-Skills (Join-Path $ClaudeDir 'skills')
    Install-Skills (Join-Path $HOME '.agents\skills')
    Install-Plugins
    Install-Settings
    Write-Host "done. Restart every Claude and Codex session."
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

function Install-Rules {
    # ai-render needs PyYAML (it falls back to uv, which a lite machine may not have).
    # No stderr redirect: Windows PowerShell 5.1 turns native stderr into a stop error.
    & python -c "import importlib.util as u, sys; sys.exit(u.find_spec('yaml') is None)"
    if ($LASTEXITCODE -ne 0) { Invoke-Native "pip install pyyaml" { & python -m pip install --user --quiet 'pyyaml==6.0.2' } }

    $out = Join-Path ([IO.Path]::GetTempPath()) "ai-lite-render-$PID"
    New-Item -ItemType Directory -Force $out | Out-Null
    & python (Join-Path $Repo 'ai\bin\ai-render') --out $out --profile dev-mac | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "ai-render failed" }

    $rules = Join-Path $out 'AGENTS.md'
    Add-Content -Encoding UTF8 $rules ("`n" + (Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'lite-notes.md')))

    Invoke-Aiconf file-put (Join-Path $HOME '.config\ai\AGENTS.md') $rules
    Invoke-Aiconf line-add (Join-Path $ClaudeDir 'CLAUDE.md') '@~/.config/ai/AGENTS.md'
    # Codex reads no @import: the rules go in a managed block of ~/.codex/AGENTS.md.
    # block-upsert finds its block by a numeric version: the commit count, not a hash.
    $version = (& git -C $Repo rev-list --count HEAD)
    Invoke-Aiconf block-upsert (Join-Path $CodexDir 'AGENTS.md') ai $version $rules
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
    # The i-have-adhd hook tests only that this file exists. Codex reads the same path.
    $empty = Join-Path ([IO.Path]::GetTempPath()) "ai-lite-empty-$PID"
    [IO.File]::WriteAllText($empty, '')
    Invoke-Aiconf file-put (Join-Path $ClaudeDir '.i-have-adhd-always') $empty
    Remove-Item $empty

    Invoke-Aiconf json-set (Join-Path $HOME '.config\ponytail\config.json') defaultMode '\"full\"'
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
    $flags = @()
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
