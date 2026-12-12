# Isolated current-build upstream runtime. The legacy B42.21 profile remains readable
# for its original packages; no old class overlay is admitted by this path.
# Both arms read the same installed source. Only the diagnostic client may
# change compiler input, and only for this reviewed Workshop version.
function Get-CurrentFridgeHash([ValidateSet('Control','Optimized')][string]$TrialMode) {
    if ($TrialMode -eq 'Control') { return '25c9d181b0fa17196aba08bd34c7bcd424630adaa60029d910359e636900cc21' }
    return '53b7080fc172be37a6320d588c21a6561d453613a30224e31bc01f7f223809c7'
}

function Assert-CurrentFridgeSource($Sources) {
    $source = @($Sources | Where-Object { $_.Id -ceq 'NicksTurnOffFridges' })
    if ($source.Count -ne 1) { throw 'Expected one selected NicksTurnOffFridges source.' }
    $pins = @{
        'client/TurnOffFridges/TOF_Light.lua' = (Get-CurrentFridgeHash Control)
        'client/TurnOffFridges/TOF_Client.lua' = '2ef79f63c18cff29c7df27401d2dc27f54895866a11decb2baf53d8feacfa9a5'
        'shared/TurnOffFridges/TOF_Core.lua' = '0a41de0450ab0fcd2450ce04d275db53dc535bdbaee0df17e46109cf592dde16'
    }
    foreach ($entry in $pins.GetEnumerator()) {
        $path = Join-Path $source[0].Root ('common/media/lua/' + $entry.Key)
        Assert-NoReparsePoint $path
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
                (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $entry.Value) {
            throw "Unsupported NicksTurnOffFridges source ($($entry.Key)). This comparison requires the reviewed 1.2.0 files. Keep Workshop intact and use a matching trial package."
        }
    }
}

function Read-CurrentTrialManifest([string]$Path) {
    Assert-NoReparsePoint $Path
    $manifest = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
    if ($manifest.format -ne 1 -or $manifest.game_version -cne '42.22.2' -or
        $manifest.upstream_revision -cnotmatch '^fad5786285a0b9c28ed804544ce01ba49fc5f197$') {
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
        $manifest.release_sha256 -cne 'ba125a3f05cc04617c3f49217e1f07e99efe3dfa0ddaa4f34beb5020f35973c4' -or
        $manifest.release_size -ne 35562840) { throw 'Current trial must pin the reviewed official release.' }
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
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType, $Manifest, [string]$Package, $Probe = (Get-CurrentTrialProbe $Package)) {
    # Reuse native launcher/collector shape without ever selecting legacy overlays.
    $plan = New-TrialPlan $Game $Cache Control $Config $null -SessionType $SessionType
    $plan.Mode = $TrialMode
    $vm = @('-javaagent:' + $probe.Path) + @($Config.VmArgs)
    if (@($Config.VmArgs | Where-Object { $_ -match '^(?i)-Duser\.home=' }).Count) { throw 'Native user.home override conflicts with isolated current trial.' }
    $vm += @(('-Dpz.optimizerTrial.arm=' + $TrialMode), ('-Dpz.optimizerTrial.fridge=' + $TrialMode), ('-Dpz.optimizerTrial.mode=' + $SessionType.ToLowerInvariant()),
        ('-Duser.home=' + (Join-Path $Cache 'RuntimeHome')))
    if ($TrialMode -eq 'Optimized') {
        if (-not $Candidate) { throw 'Current optimized runtime was not verified.' }
        $plan.OptimizerArguments = Write-CurrentTrialArguments $Cache $Manifest.runtime.properties
        $vm += '@' + $plan.OptimizerArguments
        $vm = @('-javaagent:' + $Candidate.Agent) + $vm
        $plan.Classpath = @($plan.Classpath) + @($Candidate.Root)
    }
    $arguments = @($vm) + @('-cp', ($plan.Classpath -join ';'), $Config.MainClass, ('-cachedir=' + $Cache), '-novoip')
    $plan.VmArgs = $vm; $plan.Arguments = $arguments
    $plan.CommandLine = (($arguments | ForEach-Object { ConvertTo-WindowsArgument $_ }) -join ' ')
    $plan.OptimizerProfile = if ($TrialMode -eq 'Optimized') { $Manifest.runtime } else { $null }
    $plan | Add-Member -NotePropertyName CurrentRuntime -NotePropertyValue ([pscustomobject]@{
        GameVersion = $Manifest.game_version; UpstreamRevision = $Manifest.upstream_revision;
        FridgeArm = $TrialMode; FridgeSourceSha256 = (Get-CurrentFridgeHash Control)
        FridgeCompilerSha256 = (Get-CurrentFridgeHash $TrialMode)
        Kind = $Manifest.runtime.kind; ProbeSha256 = $probe.Sha256; AgentSha256 = $Manifest.selected_files.PSObject.Properties[$Manifest.runtime.path].Value; Enabled = ($TrialMode -eq 'Optimized')
    })
    return $plan
}

function Get-CurrentTrialReadiness([string]$Text, [string]$TrialMode, [string]$PackRevision,
    [int]$ExpectedCount, [string]$SessionType, [string]$ContextId, [switch]$Menu, [switch]$RequireRestored,
    [bool]$PreviousFailure, $Manifest) {
    $missing = @()
    $packPattern = '(?m)^[^\r\n]*\[OptimizerTrial\] pack active revision=' + [regex]::Escape($PackRevision) + ' count=' + $ExpectedCount + '[ \t\r]*$'
    if (-not $PackRevision -or $Text -notmatch $packPattern) { $missing += 'current full modpack activation' }
    if (-not $Text.Contains('[PZToolkitJavaPatches] Experimental B42.22.2 patch:')) { $missing += 'current Toolkit Java patches activation' }
    $markers = @(('[OptimizerTrial] current bridge ready mode=' + $TrialMode), ('[OptimizerTrial] effective classes verified mode=' + $TrialMode))
    $expectedFridge = '[FridgeTrial] verified arm=' + $TrialMode + ' sha256=' + (Get-CurrentFridgeHash $TrialMode)
    $markers += @($expectedFridge, '[TurnOffFridges/Light] loaded')
    # Native menu and connected-world Lua loads may both appear in the log.
    # Require consistent receipts across reloads. A rejection is sticky.
    $fridgeFailed = $Text.Contains('[TurnOffFridges/Light] sweep failed')
    foreach ($match in [regex]::Matches($Text, '(?m)\[FridgeTrial\] [^\r\n]*')) {
        $receipt = $match.Value.TrimEnd()
        if ($receipt -ceq $expectedFridge) { continue }
        # The launcher polls live files. Do not latch a write split across two reads.
        if ($expectedFridge.StartsWith($receipt, [StringComparison]::Ordinal)) {
            $missing += 'complete fridge compiler receipt'
        } else { $fridgeFailed = $true }
    }
    $receipts = [regex]::Matches($Text, [regex]::Escape($expectedFridge)).Count
    $loads = [regex]::Matches($Text, '\[TurnOffFridges/Light\] loaded').Count
    if ($receipts -ne $loads) { $missing += 'compiler receipt for each fridge script load' }
    if ($fridgeFailed) { $missing += 'consistent client fridge activation' }
    if ($TrialMode -eq 'Optimized') { $markers += @($Manifest.runtime.ready_markers) }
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
    $failurePattern = '\[PZDrivingBench\] FAIL |\[OptimizerTrial\] (?:PACK_MISMATCH|current bridge failed|effective classes failed|current runtime disabled:|drive telemetry disabled|telemetry flush failed)|(?im)^.*(?:PZDrivingOptimizerBridge|PZToolkitJavaPatches).*(?:blocked|denied)|^.*(?:blocked|denied).*(?:PZDrivingOptimizerBridge|PZToolkitJavaPatches)'
    return [pscustomobject]@{ Ready = ($missing.Count -eq 0 -and -not $fridgeFailed -and -not $PreviousFailure -and $Text -notmatch $failurePattern);
        Failed = ($PreviousFailure -or $fridgeFailed -or $Text -match $failurePattern); Missing = @($missing); ActionGroups = $null; HandedOff = $null }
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
    $identity = [ordered]@{format=1;sha256=$digest;game=$Plan.CurrentRuntime.GameVersion;manifest=$Plan.Pack.ManifestSha256;content=$Plan.Pack.ContentBefore.sha256}
    [IO.File]::WriteAllText((Join-Path $stage 'starter.json'), ($identity | ConvertTo-Json), $script:Utf8)
    [IO.Directory]::Move($stage, $Seed)
}

function Get-TrialStarter([string]$Seed, $Plan) {
    $file = Join-Path $Seed 'starter.json'
    Assert-NoReparsePoint $file
    if (-not (Test-Path -LiteralPath $Seed)) { return }
    $identity = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    if ($identity.format -ne 1 -or $identity.game -cne $Plan.CurrentRuntime.GameVersion -or
        $identity.manifest -cne $Plan.Pack.ManifestSha256 -or $identity.content -cne $Plan.Pack.ContentBefore.sha256 -or
        $identity.sha256 -cnotmatch '^[a-f0-9]{64}$' -or (Get-TrialWorldHash (Join-Path $Seed 'World')) -cne $identity.sha256) {
        throw 'Starter or modpack changed. Move aside Profiles/OptimizerTrial/Starter and prepare a new world.'
    }
    return $identity.sha256
}
