# Isolated current-build upstream runtime. The legacy B42.21 profile remains readable
# for its original packages; no old class overlay is admitted by this path.

function Read-CurrentTrialManifest([string]$Path) {
    Assert-NoReparsePoint $Path
    # Pin the entire reviewed selection, including disabled defaults and the three VBO overrides.
    # Git may check out the manifest with CRLF on Windows.
    $text = [IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
    $stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($text))
    try { $digest = Get-TrialHash $stream } finally { $stream.Dispose() }
    if ($digest -cne '7c4cc0b83beaaa39759d1dbf349229d3acf67299d7827856e797939526fddec3') {
        throw 'The current VBO trial profile differs from its reviewed selection.'
    }
    $manifest = $text | ConvertFrom-Json
    if ($manifest.format -ne 1 -or $manifest.game_version -cne '42.23.0' -or
        $manifest.upstream_revision -cnotmatch '^a2c716a15209d87ed5580ac60c3fb8820564219b$') {
        throw 'Unsupported current upstream trial manifest.'
    }
    if ($manifest.native_guards -isnot [pscustomobject] -or @($manifest.native_guards.PSObject.Properties).Count -eq 0) {
        throw 'Current upstream trial requires native bytecode guards.'
    }
    foreach ($entry in $manifest.native_guards.PSObject.Properties) {
        Assert-TrialEntryName $entry.Name
        if ($entry.Name -cnotmatch '\.class$' -or $entry.Value -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid current native guard.' }
    }
    if ($manifest.release_url -notmatch '^https://github\.com/xD3I/PZ_Optimization/releases/download/[^/]+/[^/]+$' -or
        $manifest.release_sha256 -cne 'f5d394a2670968d0c1ae61a5b54346c790bf910b3739fc335f9a2c2343538551' -or
        $manifest.release_size -ne 36240451) { throw 'Current trial must pin the reviewed official release.' }
    if ($manifest.selected_files -isnot [pscustomobject] -or @($manifest.selected_files.PSObject.Properties).Count -eq 0) { throw 'Missing current runtime files.' }
    foreach ($entry in $manifest.selected_files.PSObject.Properties) {
        Assert-TrialEntryName $entry.Name
        if ($entry.Name -cnotmatch '^pzopt/.+\.(class|jar|properties)$' -or $entry.Value -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid current runtime file.' }
    }
    $runtime = $manifest.runtime
    if ($runtime.kind -cne 'javaagent' -or $runtime.path -cne 'pzopt/agent/pzopt-agent.jar' -or
        -not $manifest.selected_files.PSObject.Properties[$runtime.path] -or $runtime.properties -isnot [pscustomobject]) {
        throw 'Current upstream runtime must pin an isolated Java agent.'
    }
    foreach ($entry in $runtime.properties.PSObject.Properties) {
        if ($entry.Name -cnotmatch '^[A-Za-z][A-Za-z0-9]*$' -or $entry.Value -isnot [string] -or
            $entry.Value -cnotmatch '^[A-Za-z0-9.,_/-]*$') { throw 'Unsafe upstream runtime property.' }
    }
    Assert-TrialStrings $runtime.ready_markers 'current runtime ready_markers'
    if ($runtime.ready_markers.Count -eq 0) { throw 'Missing current runtime activation evidence.' }
    $script:TrialGameVersion = [version]$manifest.game_version
    return $manifest
}

function Get-CurrentTrialCandidate([string]$Package, $Manifest, [string]$SourceZip) {
    # Reuse the verified download/extraction transport, never its legacy launch plan.
    $transport = [pscustomobject]@{ release_url = $Manifest.release_url; release_sha256 = $Manifest.release_sha256;
        release_bytes = $Manifest.release_size; selected_files = $Manifest.selected_files; profile = $null }
    $candidate = Get-TrialCandidate $Package $transport -SourceZip $SourceZip
    return [pscustomobject]@{ Agent = (Join-Path $candidate.Overlay $Manifest.runtime.path);
        Root = $candidate.Overlay; Zip = $candidate.Zip; Manifest = $Manifest }
}

function Get-CurrentTrialProbe([string]$Package) {
    $path = Join-Path $Package 'TrialProbe.jar'
    $receiptPath = Join-Path $Package 'build-receipt.json'
    Assert-NoReparsePoint $path; Assert-NoReparsePoint $receiptPath
    $receipt = [IO.File]::ReadAllText($receiptPath) | ConvertFrom-Json
    $manifestPath = Join-Path $Package 'current-trial-manifest.json'
    Assert-NoReparsePoint $manifestPath
    if ($receipt.candidate_manifest_sha256 -cnotmatch '^[a-f0-9]{64}$' -or
        (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $receipt.candidate_manifest_sha256) {
        throw 'Current runtime manifest differs from its build receipt.'
    }
    if ($receipt.trial_probe_sha256 -cnotmatch '^[a-f0-9]{64}$' -or
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $receipt.trial_probe_sha256) {
        throw 'Current runtime observation agent is missing or has changed.'
    }
    return [pscustomobject]@{ Path = (Get-FullPath $path); Sha256 = $receipt.trial_probe_sha256 }
}

function Get-CurrentTrialCache([string]$Root, [ValidateSet('Optimized','Control')][string]$TrialMode,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType = 'SinglePlayer') {
    # The starter is active only in SP. Keep each exact selection and save scope stable.
    return Join-Path (Join-Path $Root $SessionType) $TrialMode
}

function Write-CurrentTrialArguments([string]$Cache, $Properties) {
    $path = Join-Path $Cache 'current-optimizer.args'
    Assert-NoReparsePoint $path
    [IO.Directory]::CreateDirectory($Cache) | Out-Null
    $lines = @($Properties.PSObject.Properties | ForEach-Object { '-Dpzopt.' + $_.Name + '=' + $_.Value })
    [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $script:Utf8)
    return $path
}

function New-CurrentTrialPlan([string]$Game, [string]$Cache, [string]$TrialMode, $Config, $Candidate,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType, $Manifest, [string]$Package, $Probe = (Get-CurrentTrialProbe $Package),
    [switch]$CompareRevisions) {
    # Reuse native launcher/collector shape without ever selecting legacy overlays.
    $plan = New-TrialPlan $Game $Cache Control $Config $null -SessionType $SessionType
    $plan.Mode = $TrialMode
    $useAgent = $TrialMode -eq 'Optimized' -and -not $CompareRevisions
    if ($CompareRevisions -and $null -ne $Candidate) { throw 'Revision comparison requires the native renderer.' }
    $vm = @('-javaagent:' + $probe.Path) + @($Config.VmArgs)
    if (@($Config.VmArgs | Where-Object { $_ -match '^(?i)-Duser\.home=' }).Count) { throw 'Native user.home override conflicts with isolated current trial.' }
    $vm += @(('-Dpz.optimizerTrial.arm=' + $TrialMode), ('-Dpz.optimizerTrial.mode=' + $SessionType.ToLowerInvariant()),
        ('-Duser.home=' + (Join-Path $Cache 'RuntimeHome')))
    if ($useAgent) {
        if (-not $Candidate) { throw 'Current optimized runtime was not verified.' }
        $plan.OptimizerArguments = Write-CurrentTrialArguments $Cache $Manifest.runtime.properties
        $vm += '@' + $plan.OptimizerArguments
        $vm = @('-javaagent:' + $Candidate.Agent) + $vm
        $plan.Classpath = @($plan.Classpath) + @($Candidate.Root)
    }
    $arguments = @($vm) + @('-cp', ($plan.Classpath -join ';'), $Config.MainClass, ('-cachedir=' + $Cache), '-novoip')
    $plan.VmArgs = $vm; $plan.Arguments = $arguments
    $plan.CommandLine = (($arguments | ForEach-Object { ConvertTo-WindowsArgument $_ }) -join ' ')
    $plan.OptimizerProfile = if ($useAgent) { $Manifest.runtime } else { $null }
    # Keep conditional statements outside hash literals for Windows PowerShell 5.1.
    $runtime = [pscustomobject]@{
        GameVersion = $Manifest.game_version; ProbeSha256 = $probe.Sha256; Enabled = $useAgent
        Kind = 'RepositoryRevisions'
        UpstreamRevision = $null
        AgentSha256 = $null
    }
    if (-not $CompareRevisions) {
        $runtime.Kind = $Manifest.runtime.kind
        $runtime.UpstreamRevision = $Manifest.upstream_revision
        $runtime.AgentSha256 = $Manifest.selected_files.PSObject.Properties[$Manifest.runtime.path].Value
    }
    $plan | Add-Member -NotePropertyName CurrentRuntime -NotePropertyValue $runtime
    return $plan
}

function Get-CurrentTrialReadiness([string]$Text, [string]$TrialMode, [string]$PackRevision,
    [int]$ExpectedCount, [string]$SessionType, [string]$ContextId, [switch]$Menu, [switch]$RequireRestored,
    [bool]$PreviousFailure, $Manifest, [switch]$CompareRevisions, [string[]]$RequiredJavaPatches = @()) {
    $missing = @()
    $packPattern = '(?m)^[^\r\n]*\[OptimizerTrial\] pack active revision=' + [regex]::Escape($PackRevision) + ' count=' + $ExpectedCount + '[ \t\r]*$'
    if (-not $PackRevision -or $Text -notmatch $packPattern) { $missing += 'current full modpack activation' }
    if (-not $Text.Contains('[PZToolkitJavaPatches] Experimental B42.23.0 patch:')) { $missing += 'current Toolkit Java patches activation' }
    $markers = @(('[OptimizerTrial] current bridge ready mode=' + $TrialMode), ('[OptimizerTrial] effective classes verified mode=' + $TrialMode))
    if ($CompareRevisions) {
        foreach ($marker in $Manifest.runtime.ready_markers) {
            if ($Text.Contains($marker)) { $PreviousFailure = $true; $missing += 'unexpected external optimizer' }
        }
    } elseif ($TrialMode -eq 'Optimized') { $markers += @($Manifest.runtime.ready_markers) }
    foreach ($marker in $markers) {
        if ($Text -notmatch ('(?m)^[^\r\n]*' + [regex]::Escape($marker) + '[ \t\r]*$')) { $missing += $marker }
    }
    if ($SessionType -eq 'Multiplayer') {
        $contextPattern = '(?m)^[^\r\n]*\[OptimizerTrial\] multiplayer context ready world=' + [regex]::Escape($ContextId) + '[ \t\r]*$'
        if (-not $ContextId -or $Text -notmatch $contextPattern) { $missing += 'connected multiplayer context observer' }
    } elseif (-not $Menu) {
        if (-not (Test-TrialWorldReady $Text)) { $missing += 'single-player starter world and car readiness' }
        if ($ContextId) {
            $reuse = if ($RequireRestored) { 'true' } else { '(true|false)' }
            $identity = '(?m)\[PZDrivingBench\] READY driver=true engine=true [^\r\n]* world=' + [regex]::Escape($ContextId) + ' reused=' + $reuse + '[ \t\r]*$'
            if ($Text -notmatch $identity) { $missing += 'starter world identity and saved car' }
        }
    }
    $activeJavaPatches = @()
    if ($CompareRevisions -and $RequiredJavaPatches.Count -and -not $missing.Count) {
        # The same session can appear in both stdout and console.txt. Never combine flags from different lines.
        $inactive = $RequiredJavaPatches
        $pattern = '(?m)^([^\r\n]*)\[PZToolkitJavaPatches\] Experimental B42\.23\.0 patch:([^\r\n]*)'
        foreach ($line in [regex]::Matches($Text, $pattern)) {
            if ($line.Groups[1].Value -match '\[CoopMaster\]|\bSERVER:') { continue }
            $fields = $line.Groups[2].Value.Trim() -split '[ \t]*,[ \t]*'
            $disabled = @($RequiredJavaPatches | Where-Object { $fields -ccontains ($_ + '=false') })
            $absent = @($RequiredJavaPatches | Where-Object { $fields -cnotcontains ($_ + '=true') })
            # Reject an explicit failure even if another stream already supplied a positive report.
            # hostLoader ends the client report. A shorter snapshot may just be catching up.
            if ($disabled.Count -or ($absent.Count -and $fields[-1] -cmatch '^hostLoader=(true|false)$')) {
                $PreviousFailure = $true
                $inactive = $absent
                if ($disabled.Count) { $inactive = $disabled }
                break
            }
            if ($absent.Count -lt $inactive.Count) { $inactive = $absent }
        }
        if ($inactive.Count) {
            # No READY until a complete report arrives. Missing evidence still fails verification after drain.
            $missing += 'active Java patches on one startup line (' + ($inactive -join ', ') + ')'
        } else {
            $activeJavaPatches = $RequiredJavaPatches
        }
    }
    $failurePattern = '\[PZDrivingBench\] FAIL |\[OptimizerTrial\] (?:PACK_MISMATCH|current bridge failed|effective classes failed|current runtime disabled:|drive telemetry disabled|telemetry flush failed)|(?im)^.*(?:PZDrivingOptimizerBridge|PZToolkitJavaPatches).*(?:blocked|denied)|^.*(?:blocked|denied).*(?:PZDrivingOptimizerBridge|PZToolkitJavaPatches)'
    return [pscustomobject]@{ Ready = ($missing.Count -eq 0 -and -not $PreviousFailure -and $Text -notmatch $failurePattern);
        Failed = ($PreviousFailure -or $Text -match $failurePattern); Missing = @($missing); ActiveJavaPatches = $activeJavaPatches; ActionGroups = $null; HandedOff = $null }
}

# Only a stopped, verified Control session can publish a template. Never pass its path to the game.
function Get-TrialWorldHash([string]$Root) {
    $files = Get-TrialTreeFiles $Root -AsMap
    foreach ($required in @('players.db','vehicles.db','map_ver.bin')) {
        if (-not $files.Contains($required)) { throw "Incomplete starter save: $required missing" }
    }
    return Get-TrialFilesDigest $files
}

function Copy-TrialWorld([string]$Source, [string]$Destination, [string]$Digest) {
    Assert-NoReparsePoint $Destination
    Assert-SeparatePaths $Source $Destination
    if (Test-Path -LiteralPath $Destination) { throw 'Refusing to overwrite an existing trial world.' }
    $stage = $Destination + '.partial-' + [Guid]::NewGuid().ToString('N')
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    foreach ($entry in (Get-TrialTreeFiles $Source).PSObject.Properties) {
        Assert-TrialEntryName $entry.Name
        $target = Join-Path $stage $entry.Name
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        [IO.File]::Copy((Join-Path $Source $entry.Name), $target, $false)
    }
    if ((Get-TrialWorldHash $stage) -cne $Digest) { throw 'Trial world changed during copy.' }
    [IO.Directory]::Move($stage, $Destination)
}

function Get-TrialStarterInputs($Plan) {
    if ($Plan.Pack.PSObject.Properties['ComparisonSha256']) {
        $manifest = $Plan.Pack.ComparisonSha256
        $content = $Plan.Pack.SharedContentSha256
        if ($manifest -cnotmatch '^[a-f0-9]{64}$' -or $content -cnotmatch '^[a-f0-9]{64}$') {
            throw 'Invalid revision comparison identity.'
        }
        return @{format=2;manifest=$manifest;content=$content}
    }
    return @{format=1;manifest=$Plan.Pack.ManifestSha256;content=$Plan.Pack.ContentBefore.sha256}
}

function Save-TrialStarter([string]$Seed, [string]$World, $Plan) {
    if ($Plan.JavaExitCode -ne 0 -or $Plan.Activation -cne 'ControlVerified' -or
        $Plan.LogCapture.Status -cne 'Complete' -or $Plan.Pack.ContentAfter.status -cne 'Complete' -or
        $Plan.Pack.ContentBefore.sha256 -cne $Plan.Pack.ContentAfter.sha256) {
        throw 'Cannot prepare starter from an incomplete or changed Control run.'
    }
    Assert-NoReparsePoint $Seed
    if (Test-Path -LiteralPath $Seed) { throw 'A starter already exists. Move it aside before preparing another.' }
    $stage = $Seed + '.partial-' + [Guid]::NewGuid().ToString('N')
    $digest = Get-TrialWorldHash $World
    Copy-TrialWorld $World (Join-Path $stage 'World') $digest
    $identity = Get-TrialStarterInputs $Plan
    $identity.sha256 = $digest
    $identity.game = $Plan.CurrentRuntime.GameVersion
    [IO.File]::WriteAllText((Join-Path $stage 'starter.json'), ($identity | ConvertTo-Json), $script:Utf8)
    [IO.Directory]::Move($stage, $Seed)
}

function Get-TrialStarter([string]$Seed, $Plan) {
    $file = Join-Path $Seed 'starter.json'
    Assert-NoReparsePoint $file
    if (-not (Test-Path -LiteralPath $Seed)) { return }
    $identity = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    $expected = Get-TrialStarterInputs $Plan
    if ($identity.format -ne $expected.format -or $identity.game -cne $Plan.CurrentRuntime.GameVersion -or
        $identity.manifest -cne $expected.manifest -or $identity.content -cne $expected.content -or
        $identity.sha256 -cnotmatch '^[a-f0-9]{64}$' -or (Get-TrialWorldHash (Join-Path $Seed 'World')) -cne $identity.sha256) {
        throw 'Starter or modpack changed. Move aside Profiles/OptimizerTrial/Starter and prepare a new world.'
    }
    return $identity.sha256
}
