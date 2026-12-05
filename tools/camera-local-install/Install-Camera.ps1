param(
    [string]$ResourcesPath = 'D:\FiveM_Test_Server\txData\Qbox_D233FD.base\resources',
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

function Full-Path([string]$Value) {
    return [IO.Path]::GetFullPath($Value).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
}

function Assert-NoReparse([string]$Value) {
    $full = [IO.Path]::GetFullPath($Value)
    $root = [IO.Path]::GetPathRoot($full)
    $parts = @($full.Substring($root.Length) -split '[\\/]' | Where-Object { $_ -ne '' })
    $current = $root
    foreach ($part in @('') + $parts) {
        if ($part) { $current = Join-Path $current $part }
        try { $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop }
        catch [System.Management.Automation.ItemNotFoundException] { continue }
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Reparse points/symbolic links are not allowed: $current"
        }
    }
}

function Tree-Files([string]$Root) {
    Assert-NoReparse $Root
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        foreach ($entry in @(Get-ChildItem -LiteralPath $pending.Pop() -Force)) {
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Reparse points/symbolic links are not allowed: $($entry.FullName)"
            }
            if ($entry.PSIsContainer) { $pending.Push($entry.FullName) }
            else { $entry.FullName }
        }
    }
}

function Is-Within([string]$Child, [string]$Parent) {
    $childPath = Full-Path $Child
    $parentPath = Full-Path $Parent
    return $childPath.Equals($parentPath, [StringComparison]::OrdinalIgnoreCase) -or
        $childPath.StartsWith($parentPath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)
}

$package = Full-Path $PSScriptRoot
$source = Join-Path $package 'flecity_camera'
$manifest = Join-Path $package 'checksums.json'
$expected = @(
    'flecity_camera/fxmanifest.lua', 'flecity_camera/config.lua',
    'flecity_camera/shared/settings.lua', 'flecity_camera/client/effects.lua',
    'flecity_camera/client/standalone.lua', 'flecity_camera/web/index.html',
    'flecity_camera/web/app.css', 'flecity_camera/web/app.js',
    'flecity_camera/web/gallery.js', 'flecity_camera/README.md'
)
$hashes = @{}

function Assert-Payload([string]$Root, [string]$ConfigHash) {
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { throw "Payload directory missing: $Root" }
    $files = @(Tree-Files $Root)
    if ($files.Count -ne $expected.Count) { throw "Payload must contain exactly $($expected.Count) files: $Root" }
    foreach ($file in $files) {
        $relative = 'flecity_camera/' + $file.Substring((Full-Path $Root).Length + 1).Replace('\', '/')
        if ($expected -cnotcontains $relative) { throw "Unexpected payload file: $relative" }
    }
    foreach ($relative in $expected) {
        $local = $relative.Substring('flecity_camera/'.Length).Replace('/', [IO.Path]::DirectorySeparatorChar)
        $path = Join-Path $Root $local
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required file missing: $relative" }
        Assert-NoReparse $path
        $wanted = $hashes[$relative]
        if ($ConfigHash -and $relative -eq 'flecity_camera/config.lua') { $wanted = $ConfigHash }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $wanted) {
            throw "SHA256 mismatch: $relative"
        }
    }
}

function Find-Resources([string]$Root) {
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        foreach ($entry in @(Get-ChildItem -LiteralPath $pending.Pop() -Force -Directory)) {
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($entry.Name -ieq 'screenshot-basic') {
                $dependencyManifest = Join-Path $entry.FullName 'fxmanifest.lua'
                if (Test-Path -LiteralPath $dependencyManifest -PathType Leaf) {
                    Assert-NoReparse $dependencyManifest
                    [pscustomobject]@{ Kind='screenshot'; Path=$entry.FullName }
                }
            }
            if ($entry.Name -ieq 'flecity_camera') {
                [pscustomobject]@{ Kind='camera'; Path=$entry.FullName }
            }
            $pending.Push($entry.FullName)
        }
    }
}

Assert-NoReparse $package
Assert-NoReparse $manifest
if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw 'checksums.json is missing. Extract the complete package first.' }
$json = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if ($null -eq $json -or $json -is [array] -or $json -is [string]) { throw 'Invalid checksums.json object.' }
$properties = @($json.PSObject.Properties)
if ($properties.Count -ne $expected.Count) { throw 'checksums.json must list exactly the ten fixed payload files.' }
foreach ($property in $properties) {
    if ($expected -cnotcontains $property.Name -or $property.Value -isnot [string] -or $property.Value -notmatch '^[a-fA-F0-9]{64}$') {
        throw 'checksums.json contains an unexpected path or invalid SHA256.'
    }
    $hashes[$property.Name] = $property.Value
}
Assert-Payload $source ''

$resources = Full-Path $ResourcesPath
Assert-NoReparse $resources
if (-not (Test-Path -LiteralPath $resources -PathType Container)) { throw "Resources directory does not exist: $resources" }
if ([IO.Path]::GetFileName($resources) -ine 'resources') { throw 'ResourcesPath must point to the existing resources directory itself.' }
$target = Join-Path $resources 'flecity_camera'
if ((Is-Within $source $target) -or (Is-Within $target $source)) { throw 'Package payload and installed camera must not overlap.' }
Assert-NoReparse $target
if ((Test-Path -LiteralPath $target) -and -not (Test-Path -LiteralPath $target -PathType Container)) {
    throw 'flecity_camera exists but is not a directory.'
}
$found = @(Find-Resources $resources)
$dependency = @($found | Where-Object { $_.Kind -eq 'screenshot' })
if ($dependency.Count -eq 0) {
    throw 'screenshot-basic/fxmanifest.lua was not found under resources. Install the dependency separately, then run this installer again. Nothing was changed.'
}
foreach ($camera in @($found | Where-Object { $_.Kind -eq 'camera' })) {
    if (-not (Full-Path $camera.Path).Equals((Full-Path $target), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Another flecity_camera directory exists. Resolve the duplicate before installing: $($camera.Path)"
    }
}
$replacing = Test-Path -LiteralPath $target -PathType Container
$configHash = ''
if ($replacing) {
    $null = @(Tree-Files $target)
    $oldConfig = Join-Path $target 'config.lua'
    if (-not (Test-Path -LiteralPath $oldConfig -PathType Leaf)) { throw 'Existing config.lua is missing; current camera was not changed.' }
    $configHash = (Get-FileHash -LiteralPath $oldConfig -Algorithm SHA256).Hash
}
$serverRoot = Split-Path -Parent $resources
$workRoot = Join-Path $serverRoot '.flecity-camera-install'
$backupRoot = Join-Path $serverRoot 'camera-backups'
foreach ($path in @($workRoot, $backupRoot)) {
    Assert-NoReparse $path
    if ((Test-Path -LiteralPath $path) -and -not (Test-Path -LiteralPath $path -PathType Container)) { throw "Expected a directory: $path" }
}
Write-Host 'Payload checksums: OK (10 files)'
Write-Host "Dependency: $($dependency[0].Path)"
Write-Host "Target: $target"
if ($replacing) { Write-Host 'Existing config.lua: readable; will be preserved.' }
if ($VerifyOnly) { Write-Host 'VERIFY ONLY: no server files or directories were changed.'; return }

$id = [guid]::NewGuid().ToString('N')
$job = Join-Path $workRoot $id
$staged = Join-Path $job 'flecity_camera'
$backup = Join-Path (Join-Path $backupRoot ((Get-Date).ToString('yyyyMMdd_HHmmss') + '_' + $id)) 'flecity_camera'
$priorMoved = $false
$newInstalled = $false
try {
    New-Item -ItemType Directory -Path $staged -Force | Out-Null
    foreach ($relative in $expected) {
        $local = $relative.Substring('flecity_camera/'.Length).Replace('/', [IO.Path]::DirectorySeparatorChar)
        $destination = Join-Path $staged $local
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $source $local) -Destination $destination -Force
    }
    if ($replacing) {
        Copy-Item -LiteralPath (Join-Path $target 'config.lua') -Destination (Join-Path $staged 'config.lua') -Force
    }
    Assert-Payload $staged $configHash
    Assert-NoReparse $target
    if ($replacing) {
        $null = @(Tree-Files $target)
        if ((Get-FileHash -LiteralPath (Join-Path $target 'config.lua') -Algorithm SHA256).Hash -ine $configHash) {
            throw 'Existing config.lua changed during preparation. Installation stopped.'
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force | Out-Null
        [IO.Directory]::Move($target, $backup)
        $priorMoved = $true
    } elseif (Test-Path -LiteralPath $target) { throw 'Target appeared during preparation. Installation stopped.' }
    [IO.Directory]::Move($staged, $target)
    $newInstalled = $true
    Assert-Payload $target $configHash
}
catch {
    $failure = $_.Exception.Message
    if ($priorMoved -or $newInstalled) {
        try {
            if ($newInstalled -and (Test-Path -LiteralPath $target)) {
                Assert-NoReparse $target
                [IO.Directory]::Move($target, (Join-Path $job 'failed-flecity_camera'))
            }
            if ($priorMoved) { [IO.Directory]::Move($backup, $target) }
            Write-Warning 'Installation failed; the previous target state was restored. Failed new files remain outside resources.'
        }
        catch { throw "Installation failed: $failure. Automatic rollback failed. Backup: $backup. Details: $($_.Exception.Message)" }
    }
    throw "Installation failed: $failure. Staging files, if any: $job"
}
if (Test-Path -LiteralPath $job) { Remove-Item -LiteralPath $job -Force }
Write-Host ''
Write-Host 'Camera files installed and verified. No server.cfg edits or server commands were performed.'
if ($priorMoved) { Write-Host "Previous camera backup: $backup" }
Write-Host 'Run in the TEST server txAdmin console:'
Write-Host '    refresh'
Write-Host '    ensure screenshot-basic'
Write-Host '    ensure flecity_camera'
if ($replacing) { Write-Host 'Existing installation replaced: restart flecity_camera is required to reload files if it was already running.' }
Write-Host 'Then open FiveM and use /streetcam.'
