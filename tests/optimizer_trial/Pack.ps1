# Exact, pinned current-main modpack setup. Dot-sourced by Launch-Trial.ps1.
function Read-TrialModMetadata([string]$Path) {
    Assert-NoReparsePoint $Path
    $values = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*#' -or -not $line.Contains('=')) { continue }
        $parts = $line -split '=', 2
        $values[$parts[0].Trim()] = $parts[1].Trim()
    }
    return $values
}

function Get-TrialModVersion($Metadata) {
    if ($Metadata.ContainsKey('modversion')) { return $Metadata['modversion'] }
    if ($Metadata.ContainsKey('version')) { return $Metadata['version'] }
    return ''
}

function Get-TrialModInfo([string]$Root) {
    Assert-NoReparsePoint $Root
    # B42 ignores legacy root metadata. The engine defaults to 42.0, picks
    # the greatest compatible major/minor, and ignores patch components.
    $selected = Join-Path $Root '42.0'; $minimum = 42000
    $supported = 42021
    if (Get-Variable -Name TrialGameVersion -Scope Script -ErrorAction SilentlyContinue) {
        $supported = $script:TrialGameVersion.Major * 1000 + $script:TrialGameVersion.Minor
    }
    foreach ($child in @(Get-ChildItem -LiteralPath $Root -Directory -Force)) {
        Assert-NoReparsePoint $child.FullName
        if ($child.Name -notmatch '^\d+(?:\.\d+)*$') { continue }
        $parts = $child.Name.Split('.')
        $minor = 0
        if ($parts.Count -gt 1) { $minor = [Math]::Min([int]$parts[1], 999) }
        $value = [int]$parts[0] * 1000 + $minor
        if ($value -ge $minimum -and $value -le $supported) { $selected = $child.FullName; $minimum = $value }
    }
    foreach ($layer in @($selected, (Join-Path $Root 'common'))) {
        $info = Join-Path $layer 'mod.info'
        if (Test-Path -LiteralPath $info -PathType Leaf) {
            $metadata = Read-TrialModMetadata $info
            if ($metadata.ContainsKey('id')) { return [pscustomobject]@{ Root = (Get-FullPath $Root); Info = $info; Metadata = $metadata } }
        }
    }
    return $null
}

function Assert-TrialCurrentModCompatibility($SourceMod) {
    if (-not (Get-Variable -Name TrialGameVersion -Scope Script -ErrorAction SilentlyContinue)) { return }
    $current = $script:TrialGameVersion.Major * 1000 + $script:TrialGameVersion.Minor
    foreach ($key in @('versionMin', 'versionMax')) {
        if ($SourceMod.Metadata.Keys -cnotcontains $key -or -not $SourceMod.Metadata[$key]) { continue }
        $value = $SourceMod.Metadata[$key]
        # GameVersion compares major/minor only; the patch suffix is descriptive.
        if ($value -notmatch '^(\d+)\.(\d+)') { throw "Invalid $key for selected mod $($SourceMod.Id): $value" }
        $bound = [int]$Matches[1] * 1000 + [Math]::Min([int]$Matches[2], 999)
        if (($key -eq 'versionMin' -and $bound -gt $current) -or ($key -eq 'versionMax' -and $bound -lt $current)) {
            throw "Selected mod $($SourceMod.Id) does not support Build $script:TrialGameVersion ($key=$value): $($SourceMod.Info)"
        }
    }
}

function Get-TrialTreeFiles([string]$Root, [switch]$AsMap) {
    Assert-NoReparsePoint $Root
    $base = Get-FullPath $Root
    if (-not [IO.Directory]::Exists($base)) { throw "Missing packaged/private mod directory: $Root" }
    # Walk one directory at a time so a junction is rejected before descent.
    # Avoid a PowerShell command pipeline and a crypto provider per Workshop file.
    $files = [ordered]@{}
    $pending = New-Object 'Collections.Generic.Stack[IO.DirectoryInfo]'
    $pending.Push([IO.DirectoryInfo]::new($base))
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        while ($pending.Count) {
            foreach ($item in $pending.Pop().EnumerateFileSystemInfos()) {
                if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Linked mod content: $($item.FullName)" }
                if ($item -is [IO.DirectoryInfo]) { $pending.Push($item); continue }
                $name = $item.FullName.Substring($base.Length + 1).Replace('\', '/')
                if ($files.Contains($name)) { throw "Case collision in trial content: $name" }
                $stream = $item.OpenRead()
                try { $files[$name] = [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
                finally { $stream.Dispose() }
            }
        }
    } finally { $algorithm.Dispose() }
    # Large Workshop trees need only a digest. Expanding one PowerShell property
    # per file is useful for the private-mod receipt, but expensive for these.
    if ($AsMap) { return $files }
    return [pscustomobject]$files
}

# Stable content identities contain no absolute paths or filesystem timestamps.
# Hash outside the timed capture and repeat after exit to detect Steam updates.
function Get-TrialContentDigest($Records) {
    $stream = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter($stream, (New-Object Text.UTF8Encoding($false)))
    try {
        foreach ($record in $Records) { $writer.Write([string]$record) }
        $writer.Flush(); $stream.Position = 0
        return Get-TrialHash $stream
    } finally { $writer.Dispose(); $stream.Dispose() }
}

function Get-TrialFilesDigest($files) {
    [string[]]$names = @($files.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $records = New-Object 'Collections.Generic.List[string]'
    foreach ($name in $names) { $records.Add($name); $records.Add([string]$files[$name]) }
    return Get-TrialContentDigest $records
}

function Get-TrialPackContent($Resolved, [string]$Cache) {
    $sources = @(); $combined = New-Object 'Collections.Generic.List[string]'
    foreach ($id in $Resolved.Ids) {
        Write-Progress -Activity 'Verifying selected mod files' -Status $id -PercentComplete ([int](100 * $sources.Count / $Resolved.Ids.Count))
        $source = @($Resolved.Sources | Where-Object { $_.Id -ceq $id })
        if ($source.Count -ne 1) { throw "Missing/ambiguous content source: $id" }
        # The game reads private mods from the initialized profile, Workshop mods in place.
        $root = if ($source[0].Kind -eq 'Workshop') { $source[0].Root } else { Join-Path $Cache ('mods/' + $id) }
        $files = Get-TrialTreeFiles $root -AsMap
        $hash = Get-TrialFilesDigest $files
        $sources += [pscustomobject]@{Id=$id;Kind=$source[0].Kind;WorkshopId=$source[0].WorkshopId;sha256=$hash;files=$files.Count}
        foreach ($value in @($id,$source[0].Kind,$source[0].WorkshopId,$hash)) { $combined.Add([string]$value) }
    }
    Write-Progress -Activity 'Verifying selected mod files' -Completed
    return [pscustomobject]@{format=1;status='Complete';sha256=(Get-TrialContentDigest $combined);sources=@($sources)}
}

function Assert-TrialTreeFiles([string]$Root, $Expected) {
    $actual = Get-TrialTreeFiles $Root
    $names = @($actual.PSObject.Properties.Name)
    if ($names.Count -ne @($Expected.PSObject.Properties).Count) { throw "Changed mod file set: $Root" }
    foreach ($entry in $Expected.PSObject.Properties) {
        Assert-TrialEntryName $entry.Name
        if ($entry.Value -isnot [string] -or $entry.Value -cnotmatch '^[a-f0-9]{64}$') { throw "Invalid mod hash: $($entry.Name)" }
        $found = $actual.PSObject.Properties[$entry.Name]
        if (-not $found -or $found.Name -cne $entry.Name -or $found.Value -cne $entry.Value) { throw "Changed mod file: $Root/$($entry.Name)" }
    }
}

function Read-TrialPack([string]$Package) {
    $path = Join-Path $Package 'pack-manifest.json'
    Assert-NoReparsePoint $path
    $pack = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    if ($pack.format -ne 1 -or $pack.main_revision -cnotmatch '^[a-f0-9]{40}$') { throw 'Invalid current-main pack manifest.' }
    Assert-TrialStrings $pack.mod_ids 'pack mod_ids'
    Assert-TrialStrings $pack.workshop_ids 'pack workshop_ids'
    $seen = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($id in $pack.mod_ids) {
        if ($id -cnotmatch '^[A-Za-z0-9_.-]+$' -or $id -in @('.', '..', 'PZDrivingBench', 'PZDrivingOptimizerBridge') -or -not $seen.Add($id)) { throw "Invalid/duplicate pack Mod ID: $id" }
    }
    foreach ($id in @('ZombieBuddy', 'PZSurvivorToolkit', 'PZToolkitJavaPatches')) {
        if ($id -cnotin $pack.mod_ids) { throw "Current-main pack lacks $id" }
    }
    $seen.Clear()
    foreach ($id in $pack.workshop_ids) { if ($id -cnotmatch '^\d+$' -or -not $seen.Add($id)) { throw "Invalid/duplicate Workshop item ID: $id" } }
    if (@($pack.repository_mods.PSObject.Properties.Name).Count -ne 2) { throw 'Pack must pin exactly the two repository mods.' }
    foreach ($id in @('PZSurvivorToolkit', 'PZToolkitJavaPatches')) {
        $entry = $pack.repository_mods.PSObject.Properties[$id]
        if (-not $entry -or -not $entry.Value.PSObject.Properties['files'] -or @($entry.Value.files.PSObject.Properties).Count -eq 0) { throw "Pack lacks file hashes for $id" }
        $root = Join-Path $Package ('mods/' + $id)
        Assert-TrialTreeFiles $root $entry.Value.files
        $info = Get-TrialModInfo $root
        if (-not $info -or $info.Metadata['id'] -cne $id -or (Get-TrialModVersion $info.Metadata) -cne $entry.Value.version) { throw "Packaged repository mod identity/version mismatch: $id" }
    }
    return $pack
}

function Get-TrialModCandidates([string]$Directory, [string]$Kind, [string]$ItemId = '') {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return }
    Assert-NoReparsePoint $Directory
    foreach ($root in @(Get-ChildItem -LiteralPath $Directory -Directory -Force)) {
        $info = Get-TrialModInfo $root.FullName
        if ($info) {
            $version = Get-TrialModVersion $info.Metadata
            [pscustomobject]@{ Id = $info.Metadata['id']; Root = $info.Root; Info = $info.Info; Kind = $Kind; WorkshopId = $ItemId; Version = $version; Metadata = $info.Metadata }
        }
    }
}

function Resolve-TrialPack([string]$Package, [string]$Source, [string]$Workshop,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType = 'SinglePlayer') {
    $pack = Read-TrialPack $Package
    $workshopMods = @(); $localMods = @(Get-TrialModCandidates (Join-Path $Source 'mods') 'LocalFallback')
    $absentItems = @()
    if ($Workshop) {
        Assert-NoReparsePoint $Workshop
        if (Test-Path -LiteralPath $Workshop -PathType Container) {
            foreach ($item in @(Get-ChildItem -LiteralPath $Workshop -Directory -Force)) {
                if ($item.Name -match '^\d+$') { $workshopMods += @(Get-TrialModCandidates (Join-Path $item.FullName 'mods') 'Workshop' $item.Name) }
            }
        }
    }
    foreach ($id in $pack.workshop_ids) { if (-not $Workshop -or -not (Test-Path -LiteralPath (Join-Path $Workshop $id) -PathType Container)) { $absentItems += $id } }
    $sources = @(); $missing = @()
    $sourceIds = @($pack.mod_ids) + @('PZDrivingBench', 'PZDrivingOptimizerBridge')
    $ids = @($sourceIds | Where-Object { $SessionType -eq 'SinglePlayer' -or $_ -cne 'PZDrivingBench' })
    # Keep the complete private source inventory: Initialize-Profile copies the
    # packaged starter directory even when its callbacks must remain inactive.
    foreach ($id in $sourceIds) {
        if ($id -cin @('PZSurvivorToolkit', 'PZToolkitJavaPatches', 'PZDrivingBench', 'PZDrivingOptimizerBridge')) {
            $matches = @(Get-TrialModCandidates (Join-Path $Package 'mods') 'Package' | Where-Object { $_.Id -ceq $id })
        } else {
            $matches = @($workshopMods | Where-Object { $_.Id -ceq $id })
            if (-not $matches.Count) { $matches = @($localMods | Where-Object { $_.Id -ceq $id }) }
        }
        if ($matches.Count -gt 1) { throw "Ambiguous compatible mod roots for ${id}: $($matches.Root -join '; ')" }
        if (-not $matches.Count) { $missing += $id; continue }
        $sources += $matches[0]
    }
    if ($missing.Count) {
        $links = @($absentItems | ForEach-Object { "https://steamcommunity.com/sharedfiles/filedetails/?id=$_" })
        throw "Missing compatible current-build Mod IDs: $($missing -join ', '). Missing Workshop item IDs: $($absentItems -join ', '). Install/update the required items through Steam, or supply their local sources. Workshop links: $($links -join ' ')"
    }
    foreach ($sourceMod in $sources) {
        Assert-TrialCurrentModCompatibility $sourceMod
        if ($sourceMod.Id -cnotin $ids) { continue }
        if (-not $sourceMod.Metadata.ContainsKey('require')) { continue }
        foreach ($dependency in $sourceMod.Metadata['require'].Split(',')) {
            # B42.21 ChooseGameInfo.readModInfo removes backslashes before
            # splitting require=; native metadata uses require=\ZombieBuddy.
            $dependency = $dependency.Replace('\', '').Trim()
            if ($dependency -and $dependency -cnotin $ids) { throw "Selected mod $($sourceMod.Id) requires unselected Mod ID $dependency" }
        }
    }
    $private = @()
    foreach ($sourceMod in $sources) {
        if ($sourceMod.Kind -eq 'Workshop') { continue }
        $private += [pscustomobject]@{ Id = $sourceMod.Id; Files = (Get-TrialTreeFiles $sourceMod.Root) }
    }
    return [pscustomobject]@{ Pack = $pack; ManifestHash = (Get-FileHash -LiteralPath (Join-Path $Package 'pack-manifest.json') -Algorithm SHA256).Hash.ToLowerInvariant(); Session = $SessionType; Ids = $ids; Sources = $sources; Private = $private }
}

function Get-TrialSelectionText($Ids) {
    return "VERSION = 1,`nmods`n{`n" + (($Ids | ForEach-Object { "    mod = $_,`n" }) -join '') + "}`nmaps`n{`n}`n"
}

function Initialize-TrialProfile([string]$Cache, [string]$Source, [string]$Package, $Resolved) {
    if (-not $Resolved) { throw 'Resolve the current-main pack before initializing its profile.' }
    Assert-SeparatePaths $Source $Cache
    Assert-NoReparsePoint $Cache
    $receiptPath = Join-Path $Cache '.pz-optimizer-pack.json'
    $selection = Join-Path $Cache 'mods/default.txt'
    $content = Get-TrialSelectionText $Resolved.Ids
    foreach ($item in @(Get-ChildItem -LiteralPath $Cache -Recurse -Force -ErrorAction SilentlyContinue)) {
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Linked profile content: $($item.FullName)" }
    }
    if (Test-Path -LiteralPath $receiptPath -PathType Leaf) {
        $receipt = [IO.File]::ReadAllText($receiptPath) | ConvertFrom-Json
        if ($receipt.format -ne 1 -or $receipt.manifest_sha256 -cne $Resolved.ManifestHash) { throw "Existing profile belongs to a different pack. Extract the new package into a new folder: $Cache" }
        if (-not (Test-Path -LiteralPath $selection -PathType Leaf) -or [IO.File]::ReadAllText($selection) -cne $content) { throw "Modified exact pack selection; refusing to overwrite: $selection" }
        if (-not (Test-Path -LiteralPath (Join-Path $Cache 'mods/reset-mods-42_00.txt') -PathType Leaf)) { throw 'Pack release-reset marker is missing; refusing to change existing profile.' }
        if (@($receipt.private_mods).Count -ne @($Resolved.Private).Count) { throw 'Private pack source set changed; use a new package folder.' }
        foreach ($privateMod in $Resolved.Private) {
            $saved = @($receipt.private_mods | Where-Object { $_.Id -ceq $privateMod.Id })
            if ($saved.Count -ne 1) { throw "Private pack source changed: $($privateMod.Id)" }
            Assert-TrialTreeFiles (Join-Path $Cache ('mods/' + $privateMod.Id)) $privateMod.Files
            Assert-TrialTreeFiles (Join-Path $Cache ('mods/' + $privateMod.Id)) $saved[0].Files
        }
        $expected = @($Resolved.Private | ForEach-Object { $_.Id })
        foreach ($directory in @(Get-ChildItem -LiteralPath (Join-Path $Cache 'mods') -Directory -Force)) {
            if ($directory.Name -cnotin $expected) { throw "Unexpected local mod could shadow Workshop: $($directory.FullName)" }
        }
        return
    }
    # Never upgrade or rewrite a previous trial in place, including partial imports.
    if (Test-Path -LiteralPath (Join-Path $Cache '.pz-driving-bench-initialized')) { throw "Existing initialized trial has no current-main pack receipt. Extract into a new folder: $Cache" }
    foreach ($relative in @('mods', 'Lua', 'Server', 'Saves', 'TrialRuns')) {
        if (Test-Path -LiteralPath (Join-Path $Cache $relative)) { throw "Existing trial content has no pack receipt; use a new folder: $Cache/$relative" }
    }
    # This copies settings and the starter, never the stale source selection/mods.
    Initialize-Profile $Cache $Source 'Vanilla' $Package -PendingTrialSelection
    foreach ($sourceMod in $Resolved.Sources) {
        if ($sourceMod.Kind -ne 'Workshop') { Copy-SafeTree $sourceMod.Root (Join-Path $Cache ('mods/' + $sourceMod.Id)) }
    }
    foreach ($privateMod in $Resolved.Private) { Assert-TrialTreeFiles (Join-Path $Cache ('mods/' + $privateMod.Id)) $privateMod.Files }
    [IO.File]::WriteAllText($selection, $content, $script:Utf8)
    $receipt = [pscustomobject]@{ format = 1; main_revision = $Resolved.Pack.main_revision; manifest_sha256 = $Resolved.ManifestHash; mod_ids = $Resolved.Ids; sources = @($Resolved.Sources | Select-Object Id, Kind, Root, Info, Version, WorkshopId); private_mods = $Resolved.Private }
    [IO.File]::WriteAllText($receiptPath, ($receipt | ConvertTo-Json -Depth 12), $script:Utf8)
}
