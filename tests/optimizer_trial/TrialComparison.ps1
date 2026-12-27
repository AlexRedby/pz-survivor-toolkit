# Stable content identities contain no absolute paths or filesystem timestamps.
# Hash outside the timed capture and repeat after exit to detect Steam updates.
function Get-TrialContentDigest($Records) {
    $stream = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter($stream, (New-Object Text.UTF8Encoding($false)))
    try {
        foreach ($record in $Records) { $writer.Write([string]$record) }
        $writer.Flush(); $stream.Position = 0
        $algorithm = [Security.Cryptography.SHA256]::Create()
        try { return [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
        finally { $algorithm.Dispose() }
    } finally { $writer.Dispose(); $stream.Dispose() }
}

# Shared by the launcher and the offline collector. No game or user profile is required.
function Get-ComparisonFileHash([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected a regular comparison input: $Path"
    }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
}

function Read-TrialComparison([string]$PackageRoot) {
    $path = Join-Path $PackageRoot 'comparison.json'
    $receiptPath = Join-Path $PackageRoot 'build-receipt.json'
    $hasPair = Test-Path -LiteralPath $path
    if (-not $hasPair -and ((Test-Path -LiteralPath (Join-Path $PackageRoot 'Control/pack-manifest.json')) -or
                            (Test-Path -LiteralPath (Join-Path $PackageRoot 'Run-Comparison.ps1')))) {
        throw 'Missing comparison declaration. Extract the full archive into a new folder.'
    }
    if (-not (Test-Path -LiteralPath $receiptPath)) {
        if ($hasPair) { throw 'Comparison build receipt is missing.' }
        return
    }
    $null = Get-ComparisonFileHash $receiptPath
    $receipt = [IO.File]::ReadAllText($receiptPath) | ConvertFrom-Json
    $declared = $receipt.PSObject.Properties['comparison_sha256']
    if (-not $hasPair -and -not $declared) { return }
    if (-not $hasPair -or -not $declared) { throw 'Incomplete revision comparison. Extract the full archive into a new folder.' }
    $digest = Get-ComparisonFileHash $path
    if ($declared.Value -cne $digest) { throw 'Comparison declaration differs from its build receipt.' }
    $pair = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    if ($pair.format -ne 1 -or $pair.kind -cne 'RepositoryRevisions' -or
        $pair.Control.revision -ceq $pair.Optimized.revision -or
        $pair.Control.revision -cne $receipt.base_revision -or $pair.Control.revision -cne $receipt.base_ref_revision -or
        $pair.Optimized.revision -cne $receipt.source_revision -or $null -ne $receipt.optimizer_candidate) {
        throw 'Invalid revision comparison or unexpected renderer override.'
    }
    $ids = @($pair.mod_ids)
    if ($ids.Count -lt 3 -or ($ids | Sort-Object -Unique).Count -ne $ids.Count -or
        'PZSurvivorToolkit' -cnotin $ids -or 'PZToolkitJavaPatches' -cnotin $ids -or 'ZombieBuddy' -cnotin $ids) {
        throw 'Invalid comparison mod selection.'
    }
    foreach ($mode in @('Control','Optimized')) {
        $arm = $pair.$mode
        $flags = $arm.PSObject.Properties['required_java_patches']
        if (-not $flags) {
            if ($receipt.PSObject.Properties['diagnostics_revision'] -and [version]$receipt.diagnostics_revision -ge [version]'3.9') {
                throw "Missing required Java patch declaration for $mode."
            }
            # Earlier comparison archives checked general activation only.
            $arm | Add-Member -NotePropertyName required_java_patches -NotePropertyValue @()
        } elseif ($flags.Value -isnot [array] -or @($flags.Value | Where-Object {
            $_ -isnot [string] -or $_ -cnotmatch '^[a-z][A-Za-z0-9]+$'
        }).Count) {
            throw "Invalid required Java patches for $mode."
        }
        $dir = if ($mode -eq 'Control') { Join-Path $PackageRoot 'Control' } else { $PackageRoot }
        $folder = Get-Item -LiteralPath $dir -Force -ErrorAction Stop
        if (-not $folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a regular $mode comparison directory."
        }
        $file = Join-Path $dir 'pack-manifest.json'
        if ($arm.revision -cnotmatch '^[a-f0-9]{40}$' -or $arm.manifest_sha256 -cne (Get-ComparisonFileHash $file)) {
            throw "Wrong $mode pack manifest."
        }
        $pack = [IO.File]::ReadAllText($file) | ConvertFrom-Json
        if ($pack.main_revision -cne $arm.revision -or $pack.source_revision -cne $arm.revision -or
            ($pack.mod_ids -join '|') -cne ($ids -join '|') -or @($arm.packaged.PSObject.Properties).Count -ne 4) {
            throw "Bad $mode selection or revision."
        }
        foreach ($id in @('PZSurvivorToolkit','PZToolkitJavaPatches','PZDrivingBench','PZDrivingOptimizerBridge')) {
            if ($arm.packaged.$id -cnotmatch '^[a-f0-9]{64}$') { throw "Invalid packaged fingerprint for $id." }
        }
    }
    if ($pair.Control.packaged.PZDrivingBench -cne $pair.Optimized.packaged.PZDrivingBench) { throw 'Driving starters differ.' }
    $pair | Add-Member -NotePropertyName Sha256 -NotePropertyValue $digest
    $expectsSteps = $receipt.PSObject.Properties['diagnostics_revision'] -and [version]$receipt.diagnostics_revision -ge [version]'3.10'
    $pair | Add-Member -NotePropertyName ExpectsDriveEvents -NotePropertyValue $expectsSteps
    return $pair
}

function Get-TrialComparisonIdentity($Comparison,
    [ValidateSet('Control','Optimized')][string]$TrialMode,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType, $Snapshot) {
    # Authenticate the real arm first. Only the exact declared private files may differ.
    $all = New-Object 'Collections.Generic.List[string]'
    $shared = New-Object 'Collections.Generic.List[string]'
    $shared.Add($Comparison.Sha256); $shared.Add($SessionType)
    $ids = @($Comparison.mod_ids)
    if ($SessionType -eq 'SinglePlayer') { $ids += 'PZDrivingBench' }
    $ids += 'PZDrivingOptimizerBridge'
    if ($Snapshot.format -ne 1 -or $Snapshot.status -cne 'Complete' -or @($Snapshot.sources).Count -ne $ids.Count) {
        throw 'Incomplete comparison inputs.'
    }
    for ($i=0; $i -lt $ids.Count; $i++) {
        $id = $ids[$i]
        $source = $Snapshot.sources[$i]
        if ($source.Id -cne $id -or $source.sha256 -cnotmatch '^[a-f0-9]{64}$') { throw "Wrong comparison mod or hash at $id." }
        $declared = $Comparison.$TrialMode.packaged.PSObject.Properties[$id]
        if ($declared) {
            if ($source.Kind -cne 'Package' -or $source.sha256 -cne $declared.Value -or $source.WorkshopId) {
                throw "Wrong packaged mod for $TrialMode / $id."
            }
        } elseif (($source.Kind -cne 'Workshop' -or $source.WorkshopId -cnotmatch '^[0-9]+$') -and
                  ($source.Kind -cne 'LocalFallback' -or $source.WorkshopId)) {
            throw "Invalid comparison source for $id."
        }
        foreach ($v in @($id,$source.Kind,$source.WorkshopId,$source.sha256)) {
            $all.Add([string]$v)
            if (-not $declared) { $shared.Add([string]$v) }
        }
    }
    if ($Snapshot.sha256 -cne (Get-TrialContentDigest $all)) { throw 'Inconsistent comparison fingerprint.' }
    return Get-TrialContentDigest $shared
}
