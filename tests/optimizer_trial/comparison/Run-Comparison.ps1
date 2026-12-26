[CmdletBinding()]
param(
    [string]$GameDir,
    [string]$JdkDir,
    [string]$CapFrameXDir,
    [ValidateRange(0, 65535)][int]$CapFrameXPort
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

function ConvertTo-ComparisonCommandArgument([string]$Value) {
    # ProcessStartInfo.Arguments is a single string in Windows PowerShell 5.1.
    # A backslash before a quote (including the closing quote) must be doubled.
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    return '"' + [regex]::Replace($escaped, '(\\+)$', '$1$1') + '"'
}

function Invoke-ComparisonChild([string]$Shell, [string]$Script, [string[]]$Arguments, [string]$Step) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $Shell
    $start.Arguments = (@('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Script) + $Arguments |
        ForEach-Object { ConvertTo-ComparisonCommandArgument $_ }) -join ' '
    $start.UseShellExecute = $false
    $process = [Diagnostics.Process]::Start($start)
    try {
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) {
            $failure = [InvalidOperationException]::new("$Step stopped with exit code $($process.ExitCode).")
            $failure.Data['ExitCode'] = $process.ExitCode
            throw $failure
        }
    } finally { $process.Dispose() }
}

function Read-ComparisonJson([string]$Path) {
    return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json)
}

function Get-ComparisonRunDirectories([string]$Root) {
    $runs = Join-Path $Root 'Profiles/OptimizerTrial/TrialRuns'
    if (Test-Path -LiteralPath $runs -PathType Container) {
        Get-ChildItem -LiteralPath $runs -Directory -Force
    }
}

function Get-ComparisonRun([string]$Root, [string]$Mode) {
    # Match the collector's ordering, including an unstarted attempt with a receipt.
    $matches = foreach ($directory in @(Get-ComparisonRunDirectories $Root)) {
        $path = Join-Path $directory.FullName 'launch.json'
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $receipt = Read-ComparisonJson $path
        if ($receipt.Mode -cne $Mode) { continue }
        $time = $directory.CreationTimeUtc
        if ($receipt.ProcessStartUtc) { $time = ([DateTimeOffset]$receipt.ProcessStartUtc).UtcDateTime }
        [pscustomobject]@{ Directory = $directory; Name = $directory.Name; Time = $time; Receipt = $receipt }
    }
    return ($matches | Sort-Object Time, Name -Descending | Select-Object -First 1)
}

function Get-ComparisonStarter([string]$Root) {
    $starter = Join-Path $Root 'Profiles/OptimizerTrial/Starter'
    if (-not (Test-Path -LiteralPath $starter)) { return }
    $identity = Read-ComparisonJson (Join-Path $starter 'starter.json')
    if ($identity.format -ne 2 -or $identity.sha256 -cnotmatch '^[a-f0-9]{64}$' -or
        -not (Test-Path -LiteralPath (Join-Path $starter 'World') -PathType Container)) {
        throw 'The starter is incomplete. Keep its folder for diagnosis before preparing a replacement.'
    }
    return $identity.sha256
}

function Assert-ComparisonRun($Run, [string]$Mode, [string]$Revision, [string]$Starter) {
    if (-not $Run) { throw "No $Mode recording is available in this package." }
    $receipt = $Run.Receipt
    $activation = if ($Mode -eq 'Control') { 'ControlVerified' } else { 'Verified' }
    if ($receipt.Mode -cne $Mode -or $receipt.Session -cne 'SinglePlayer' -or
        -not $receipt.FinishedUtc -or $null -eq $receipt.JavaExitCode -or $receipt.JavaExitCode -ne 0 -or
        $receipt.Activation -cne $activation -or $receipt.Pack.MainRevision -cne $Revision -or
        $receipt.CurrentRuntime.Kind -cne 'RepositoryRevisions' -or
        $receipt.CurrentRuntime.Enabled -isnot [bool] -or $receipt.CurrentRuntime.Enabled -or
        $receipt.WorldInput.kind -cne 'Clone' -or $receipt.WorldInput.sha256 -cne $Starter -or
        $receipt.Diagnostics.status -cne 'Complete' -or $receipt.Diagnostics.mode -cne $Mode -or
        $receipt.Diagnostics.targetPid -ne $receipt.Pid -or
        $receipt.Diagnostics.wprRequested -isnot [bool] -or $receipt.Diagnostics.wprRequested) {
        throw "The latest $Mode attempt does not establish a completed comparison capture. Keep $($Run.Directory.FullName)."
    }
}

function Confirm-ComparisonStep([string]$Action) {
    while ($true) {
        $answer = Read-Host "Press Enter to $Action, or type Q to quit"
        if ($null -eq $answer) { return $false }
        if (-not $answer) { return $true }
        if ($answer.Trim() -ieq 'q') { return $false }
    }
}

function Invoke-ComparisonDrive([string]$Shell, [string]$Launcher, [string]$Root, [string]$Mode,
    [string]$Revision, [string]$Starter, [string[]]$Options) {
    $before = @(Get-ComparisonRunDirectories $Root | ForEach-Object FullName)
    Invoke-ComparisonChild $Shell $Launcher (@('-Mode', $Mode, '-Session', 'SinglePlayer') + $Options) "$Mode recording"
    $run = Get-ComparisonRun $Root $Mode
    if (-not $run -or $run.Directory.FullName -in $before) {
        throw "The $Mode launcher returned without saving a new $Mode recording."
    }
    Assert-ComparisonRun $run $Mode $Revision $Starter
}

function Invoke-DrivingComparison {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$Root,
        [Parameter(Mandatory=$true)][string]$Shell,
        [string]$GameDir,
        [string]$JdkDir,
        [string]$CapFrameXDir,
        [ValidateRange(0, 65535)][int]$CapFrameXPort
    )
    try {
        $spec = Read-ComparisonJson (Join-Path $Root 'comparison.json')
        if ($spec.format -ne 1 -or $spec.kind -cne 'RepositoryRevisions' -or
            $spec.Control.revision -cnotmatch '^[a-f0-9]{40}$' -or $spec.Optimized.revision -cnotmatch '^[a-f0-9]{40}$' -or
            $spec.Control.revision -ceq $spec.Optimized.revision) {
            throw 'Open Start.cmd from the extracted driving comparison ZIP.'
        }
        $launcher = Join-Path $Root 'Launch-Trial.ps1'
        $collector = Join-Path $Root 'Collect-TrialResults.ps1'
        foreach ($script in @($launcher, $collector)) {
            if (-not (Test-Path -LiteralPath $script -PathType Leaf)) {
                throw 'Extract the entire driving comparison ZIP before opening Start.cmd.'
            }
        }

        Write-Host 'Project Zomboid driving comparison'
        Write-Host '1. Run Main and Driving Benchmark, then collect (default)'
        Write-Host '2. Resume with Driving Benchmark, then collect'
        Write-Host '3. Collect the two completed recordings'
        Write-Host '0. Exit'
        do {
            $choice = (Read-Host 'Choose a step').Trim()
            if (-not $choice) { $choice = '1' }
        } until ($choice -in @('0', '1', '2', '3'))
        if ($choice -eq '0') { return 0 }

        $starter = Get-ComparisonStarter $Root
        if ($choice -ne '1') {
            if (-not $starter) { throw 'Choose 1 to prepare the common starter and record Main first.' }
            Assert-ComparisonRun (Get-ComparisonRun $Root 'Control') 'Control' $spec.Control.revision $starter
        }

        if ($choice -ne '3') {
            Write-Host 'Close other Project Zomboid and Java processes. Keep Steam and one CapFrameX instance running with its HTTP API enabled.'
            Write-Host 'CapFrameX > Capture > Process ignore list: remove java if listed. Avoid F8: it can toggle Peek a View and Toolkit.'
            Write-Host 'Keep the same route, speed, zoom, and graphics settings for both recordings.'
            Write-Host 'Wait for READY FOR CAPTURE and press Ctrl+Shift+End in the game. Drive for 90 seconds from the high tone or CAPTURING.'
            Write-Host 'Stop at the two low tones or FRAMES SAVED. Keep the game open until JFR finishes (about two minutes total). After DIAGNOSTICS DONE, exit normally and wait for RUN SAVED.'
            if (-not $PSBoundParameters.ContainsKey('CapFrameXPort')) {
                do {
                    $port = (Read-Host 'CapFrameX HTTP API port (Enter for automatic detection)').Trim()
                    if (-not $port) { break }
                    $parsedPort = 0
                    if ([int]::TryParse($port, [ref]$parsedPort) -and $parsedPort -ge 1 -and $parsedPort -le 65535) {
                        $CapFrameXPort = $parsedPort
                        break
                    }
                    Write-Host 'Enter a port between 1 and 65535, or leave it blank.'
                } while ($true)
            }
            $gameOptions = @()
            if ($GameDir) { $gameOptions += @('-GameDir', $GameDir) }
            $captureOptions = @($gameOptions)
            if ($JdkDir) { $captureOptions += @('-JdkDir', $JdkDir) }
            if ($CapFrameXDir) { $captureOptions += @('-CapFrameXDir', $CapFrameXDir) }
            if ($CapFrameXPort) { $captureOptions += @('-CapFrameXPort', [string]$CapFrameXPort) }

            if (-not $starter) {
                Write-Host 'For starter setup, wait for STARTER READY, exit normally without driving, then wait for STARTER SAVED.'
                if (-not (Confirm-ComparisonStep 'prepare the common starter')) { return 0 }
                Invoke-ComparisonChild $Shell $launcher (@('-Mode', 'Control', '-Session', 'SinglePlayer', '-PrepareWorld') + $gameOptions) 'Starter preparation'
                $starter = Get-ComparisonStarter $Root
                if (-not $starter) { throw 'The launcher returned without saving the common starter.' }
            }
            if ($choice -eq '1') {
                if (-not (Confirm-ComparisonStep 'launch Main')) { return 0 }
                Invoke-ComparisonDrive $Shell $launcher $Root 'Control' $spec.Control.revision $starter $captureOptions
            }
            if (-not (Confirm-ComparisonStep 'launch Driving Benchmark')) { return 0 }
            Invoke-ComparisonDrive $Shell $launcher $Root 'Optimized' $spec.Optimized.revision $starter $captureOptions
        }

        Assert-ComparisonRun (Get-ComparisonRun $Root 'Control') 'Control' $spec.Control.revision $starter
        Assert-ComparisonRun (Get-ComparisonRun $Root 'Optimized') 'Optimized' $spec.Optimized.revision $starter
        Invoke-ComparisonChild $Shell $collector @('-PackageRoot', $Root, '-RunMode', 'Comparison') 'Result collection'
        return 0
    } catch {
        [Console]::Error.WriteLine($_.Exception.Message)
        Write-Host 'Keep this trial folder and its logs. After fixing the issue, reopen Start.cmd and choose the appropriate step.'
        if ($_.Exception.Data.Contains('ExitCode')) { return [int]$_.Exception.Data['ExitCode'] }
        return 1
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $powerShell = Join-Path $PSHOME 'powershell.exe'
    exit (Invoke-DrivingComparison -Root $PSScriptRoot -Shell $powerShell @PSBoundParameters)
}
