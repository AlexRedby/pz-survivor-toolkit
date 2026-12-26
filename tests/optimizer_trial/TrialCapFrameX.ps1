# CapFrameX CXRemote. See CaptureController, CaptureManager and ProcessList in:
# https://github.com/CXWorld/CapFrameX/tree/46f7632635c42618b958417e90d0a9fd4fa02134/source
# CaptureController selects an OS process BY NAME, not PID. Keep the unique-name
# gate immediately before POST, allowing only a verified native headless Host child
# in Multiplayer. Every exported frame must still belong to the owned client PID.
# Poll only the read-only process list. Never retry a capture, edit settings or synthesize input.
# Dot-source after Record-JFR.ps1; importing this file has no side effects.
function Get-TrialFrameProperty($Object, [string]$Name, $Default = $null) {
    if ($null -eq $Object) { return $Default }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }
    return $property.Value
}

function Assert-TrialFramePath([string]$Path) {
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item -and (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
            throw 'CapFrameX capture paths must not contain symbolic links or junctions.'
        }
        $current = [IO.Path]::GetDirectoryName($current)
    }
}

function Read-TrialFrameStream([IO.FileStream]$Stream) {
    # The caller keeps BOTH output handles open with FileShare.Read through
    # validation. On Windows this refuses any concurrent writable handle.
    $reader = [IO.StreamReader]::new($Stream, [Text.Encoding]::UTF8, $true, 4096, $true)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    $Stream.Position = 0
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { $hash = ([BitConverter]::ToString($hasher.ComputeHash($Stream))).Replace('-', '').ToLowerInvariant() }
    finally { $hasher.Dispose() }
    return [pscustomobject]@{ Text = $text; Sha256 = $hash }
}

function Invoke-TrialFrameRequest($Client, [string]$Method, [string]$Route, $Payload = $null) {
    $base = [Uri]([string]$Client.BaseUri)
    if ($base.Scheme -ne 'http' -or $base.Host -notin @('localhost', '127.0.0.1', '[::1]', '::1') -or
        $base.UserInfo -or $base.Query -or $base.Fragment -or $base.AbsolutePath -ne '/' -or
        $Route -notin @('/api/version', '/api/processes', '/api/capture')) {
        throw 'CapFrameX requests require an uncredentialed localhost HTTP endpoint.'
    }
    Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.UseProxy = $false
    $handler.AllowAutoRedirect = $false
    $http = [Net.Http.HttpClient]::new($handler)
    $http.Timeout = [TimeSpan]::FromSeconds(3)
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), [Uri]::new($base, $Route))
    $response = $null
    try {
        if ($null -ne $Payload) {
            $request.Content = [Net.Http.StringContent]::new(($Payload | ConvertTo-Json -Depth 8 -Compress),
                [Text.Encoding]::UTF8, 'application/json')
        }
        $response = $http.SendAsync($request).GetAwaiter().GetResult()
        $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $response.IsSuccessStatusCode) {
            throw ('CapFrameX returned HTTP ' + [int]$response.StatusCode + '. ' + $body)
        }
        if (-not $body -or $body.Length -gt 1048576) { throw 'Invalid CapFrameX response body.' }
        if ($Route -eq '/api/processes') {
            # Keep zero/one/many names as an array on both Windows PowerShell 5.1 and pwsh.
            $list = ('{"names":' + $body + '}' | ConvertFrom-Json -ErrorAction Stop).names
            if ($list -isnot [array]) { throw 'Expected a CapFrameX process list.' }
            foreach ($name in $list) {
                if ($name -isnot [string]) { throw 'Invalid CapFrameX process name.' }
            }
            return $list
        }
        return ($body | ConvertFrom-Json -ErrorAction Stop)
    } catch {
        # POST may have reached CX even when its response times out. The caller
        # must preserve the directory and never retry or stop an unowned capture.
        $suffix = ''
        if ($Method -eq 'POST') { $suffix = ' Capture start outcome may be unknown; do not retry or stop another capture.' }
        throw ('CapFrameX request failed: ' + $_.Exception.Message + $suffix)
    } finally {
        if ($response) { $response.Dispose() }
        $request.Dispose()
        $http.Dispose()
    }
}

function Get-TrialProcessImageSource {
    return @'
using System;
using System.Text;
using System.Runtime.InteropServices;
namespace PZTrialProcessImage {
    public static class Reader {
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inherit, uint processId);
        [DllImport("kernel32.dll", EntryPoint = "QueryFullProcessImageNameW", CharSet = CharSet.Unicode,
            ExactSpelling = true, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder path, ref uint size);
        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CloseHandle(IntPtr handle);
        public static string Read(uint processId) {
            // Limited image queries work across target bitness without enumerating modules.
            IntPtr process = OpenProcess(0x1000, false, processId);
            if (process == IntPtr.Zero) return null;
            try {
                StringBuilder path = new StringBuilder(32768);
                uint size = (uint)path.Capacity;
                if (!QueryFullProcessImageName(process, 0, path, ref size)) return null;
                return path.ToString();
            } finally { CloseHandle(process); }
        }
    }
}
'@
}

function Get-TrialLimitedProcessImage([int]$ProcessId) {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return $null }
    if (-not ('PZTrialProcessImage.Reader' -as [type])) {
        Add-Type -TypeDefinition (Get-TrialProcessImageSource) -ErrorAction Stop
    }
    return [PZTrialProcessImage.Reader]::Read([uint32]$ProcessId)
}

function Get-TrialCapFrameXExecutable($Process) {
    $path = $null
    try { $path = $Process.Path } catch { }
    if (-not $path) {
        # Get-Process.Path can be empty, e.g. 32-bit PowerShell inspecting a 64-bit client.
        # No elevation, process-memory access or module enumeration is requested.
        try { $path = Get-TrialLimitedProcessImage $Process.Id } catch { }
    }
    return $path
}

function Get-TrialJavaIgnoreState([string]$ConfigPath) {
    # CapFrameX 1.9.3.3 ships java (not javaw) ignored. The user list lives beside
    # AppSettings.json. It can lag a UI change, so only the live API proves readiness.
    if (-not $ConfigPath) { return 'Unknown' }
    try {
        $path = Join-Path ([IO.Path]::GetDirectoryName($ConfigPath)) 'Processes.json'
        $text = [IO.File]::ReadAllText($path)
        $entries = $text | ConvertFrom-Json -ErrorAction Stop
        foreach ($entry in $entries) {
            if ((Get-TrialFrameProperty $entry 'Name') -ine 'java') { continue }
            $ignored = Get-TrialFrameProperty $entry 'IsBlacklisted'
            if ($ignored -isnot [bool]) { return 'Unknown' }
            if ($ignored) { return 'Ignored' }
            return 'Allowed'
        }
    } catch { } # Missing or being saved. Never change CapFrameX files.
    return 'Unknown'
}

function Get-TrialJavaCaptureHint {
    return 'In CapFrameX > Capture > Process ignore list, select java and click Remove from ignore list. If java is already allowed, click Reset and rescan processes above Running processes. Return to the game and keep it visible.'
}

function Get-TrialCapFrameX([ValidateRange(0, 65535)][int]$Port = 0, [string]$Directory) {
    $running = @(Get-Process -Name CapFrameX -ErrorAction SilentlyContinue)
    if ($running.Count -ne 1) { throw 'Start exactly one CapFrameX instance before launching the trial.' }
    $configPath = $null
    $config = $null
    $executable = Get-TrialCapFrameXExecutable $running[0]
    $executableDirectory = $null
    if ($executable) { $executableDirectory = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($executable)) }
    if ($Directory) {
        $Directory = [IO.Path]::GetFullPath($Directory.Trim().Trim('"')).TrimEnd([char[]]@('/', '\'))
        if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { throw 'The supplied -CapFrameXDir folder does not exist.' }
        $comparison = [StringComparison]::Ordinal
        if ([Environment]::OSVersion.Platform -eq 'Win32NT') { $comparison = [StringComparison]::OrdinalIgnoreCase }
        if ($executableDirectory -and -not [string]::Equals($Directory, $executableDirectory.TrimEnd([char[]]@('/', '\')), $comparison)) {
            throw 'The supplied -CapFrameXDir differs from the running CapFrameX folder.'
        }
        $executableDirectory = $Directory
    }
    if ($executableDirectory) {
        $appData = $env:APPDATA
        if (-not $appData) { $appData = [Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData) }
        if ($appData) { $configPath = Join-Path $appData 'CapFrameX/Configuration/AppSettings.json' }
        $portablePath = Join-Path $executableDirectory 'portable.json'
        if (Test-Path -LiteralPath $portablePath -PathType Leaf) {
            try { $portable = Get-Content -LiteralPath $portablePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
            catch { throw 'Cannot read CapFrameX portable.json safely; fix the configuration before capturing.' }
            if ($null -ne $portable -and (Get-TrialFrameProperty $portable 'portable' $true)) {
                $portableDirectory = [string](Get-TrialFrameProperty (Get-TrialFrameProperty $portable 'paths') 'config' './Portable/Config')
                if ([string]::IsNullOrWhiteSpace($portableDirectory)) { $portableDirectory = './Config' }
                if (-not [IO.Path]::IsPathRooted($portableDirectory)) {
                    $portableDirectory = Join-Path $executableDirectory $portableDirectory
                }
                $configPath = Join-Path ([IO.Path]::GetFullPath($portableDirectory)) 'AppSettings.json'
            }
        }
    }
    # A missing image path does not mean the running application/API is absent.
    # Without a known directory, do not consume a possibly stale installed config.
    # Probe only the explicit port or the documented default; never scan ports.
    if ($configPath -and (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        try { $config = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
        catch { throw 'Cannot read CapFrameX AppSettings.json safely; fix it before capturing.' }
        if (Get-TrialFrameProperty $config 'UseAggregation' $false) {
            # SaveAggregationOnly defaults to true in 1.9.3.3. Even with it off,
            # a completed run history can add a second, untagged JSON to our folder.
            if (Get-TrialFrameProperty $config 'SaveAggregationOnly' $true) {
                throw 'CapFrameX SaveAggregationOnly prevents individual recordings. Disable aggregation before this trial.'
            }
            if (Get-TrialFrameProperty $config 'UseRunHistory' $false) {
                Write-Warning 'Disable CapFrameX aggregation before capture. Run history can add a second JSON and invalidate the recording.'
            }
        }
    } else { $configPath = $null }
    if ($Port -eq 0) {
        $configuredPort = [string](Get-TrialFrameProperty $config 'WebservicePort' '1337')
        $parsedPort = 0
        if (-not [int]::TryParse($configuredPort, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
            throw 'Invalid CapFrameX WebservicePort. Supply -CapFrameXPort explicitly.'
        }
        $Port = $parsedPort
    }
    $client = [pscustomobject]@{ BaseUri = 'http://localhost:' + $Port; Version = $null; ConfigPath = $configPath }
    try { $versionResponse = Invoke-TrialFrameRequest $client 'GET' '/api/version' }
    catch {
        if (-not $executableDirectory) {
            throw ('CapFrameX is running, but its EXE path is unavailable and the local API at port ' + $Port + ' could not be reached. Supply -CapFrameXDir with the portable folder, or -CapFrameXPort with its configured port. ' + $_.Exception.Message)
        }
        throw
    }
    $versionText = [string](Get-TrialFrameProperty $versionResponse 'Version')
    $version = $null
    if (-not [Version]::TryParse($versionText, [ref]$version) -or $version -lt [Version]'1.5.6') {
        throw 'The selected endpoint is not a supported CapFrameX CXRemote API (1.5.6 or newer required).'
    }
    $client.Version = $versionText
    $client | Add-Member -NotePropertyName SavedJavaFilter -NotePropertyValue (Get-TrialJavaIgnoreState $configPath)
    return $client
}

function Split-TrialWindowsCommandLine([string]$Text) {
    # Windows argv quoting, including escaped quotes/backslashes and empty values.
    # Parse locally: the native Host command contains credentials; never log it.
    if (-not $Text -or $Text.Contains([char]0) -or $Text.Contains("`r") -or $Text.Contains("`n")) { throw 'Unavailable Host command line.' }
    $parts = New-Object 'Collections.Generic.List[string]'
    $token = New-Object Text.StringBuilder
    $quoted = $false; $started = $false; $index = 0
    while ($index -lt $Text.Length) {
        $character = $Text[$index]
        if (($character -eq ' ' -or $character -eq [char]9) -and -not $quoted) {
            if ($started) { $parts.Add($token.ToString()); [void]$token.Clear(); $started = $false }
            $index++; continue
        }
        $started = $true
        if ($character -eq '\') {
            $slashes = 0
            while ($index -lt $Text.Length -and $Text[$index] -eq '\') { $slashes++; $index++ }
            if ($index -lt $Text.Length -and $Text[$index] -eq '"') {
                [void]$token.Append(('\' * [int][Math]::Floor($slashes / 2)))
                if ($slashes % 2) { [void]$token.Append('"'); $index++; continue }
            } else { [void]$token.Append(('\' * $slashes)); continue }
        }
        if ($Text[$index] -eq '"') {
            if ($quoted -and $index + 1 -lt $Text.Length -and $Text[$index + 1] -eq '"') {
                [void]$token.Append('"'); $index += 2; continue
            }
            $quoted = -not $quoted; $index++; continue
        }
        [void]$token.Append($Text[$index]); $index++
    }
    if ($quoted) { throw 'Malformed Host command line.' }
    if ($started) { $parts.Add($token.ToString()) }
    return $parts.ToArray()
}

function Test-TrialNativeHostArguments([string]$CommandLine, [string]$ExpectedExecutablePath) {
    $arguments = @(Split-TrialWindowsCommandLine $CommandLine)
    if ($arguments.Count -lt 20) { return $false }
    # CoopMaster uses java.home/bin/java; CreateProcess resolves its .exe suffix.
    $expected = [IO.Path]::GetFullPath($ExpectedExecutablePath)
    $image = [IO.Path]::GetFullPath($arguments[0])
    if ($image -ine $expected -and ($image + '.exe') -ine $expected) { return $false }
    $patterns = @('^-Xms([1-9][0-9]*)m$', '^-Xmx([1-9][0-9]*)m$', '^-Djava\.library\.path=.+$',
        '^-Djava\.class\.path=.+$', '^-Duser\.dir=.+$', '^-Duser\.home=.+$',
        '^-Dzomboid\.steam=[01]$', '^-Djava\.awt\.headless=true$', '^-XX:-OmitStackTraceInFastThrow$')
    $index = 1
    foreach ($pattern in $patterns) {
        if ($arguments[$index] -cnotmatch $pattern) { return $false }
        $index++
    }
    if ($arguments[1].Substring(4) -cne $arguments[2].Substring(4)) { return $false }
    if ($arguments[$index] -cin @('-XX:+UseZGC', '-XX:+UseG1GC')) { $index++ }
    if ($arguments[$index] -ceq '-Dsoftreset') { $index++ }
    if ($arguments[$index] -ceq '-Ddebug') { $index++ }
    if ($arguments[$index].StartsWith('-javaagent:', [StringComparison]::Ordinal)) {
        $loader = $arguments[$index].Substring(11).Split('=')[0]
        $game = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($expected)))
        if ([IO.Path]::GetFullPath($loader) -ine (Join-Path $game 'ZombieBuddy.jar')) { return $false }
        $index++
    }
    if ($arguments[$index] -cne 'zombie.network.GameServer' -or $arguments[$index + 1] -cne '-coop') { return $false }
    $index += 2
    if ($arguments[$index] -ceq '-anti-cheats') { $index++ }
    foreach ($flag in @('-servername', '-adminusername', '-adminpassword')) {
        if ($index + 1 -ge $arguments.Count -or $arguments[$index] -cne $flag) { return $false }
        $index += 2
    }
    if ($index + 3 -ne $arguments.Count) { return $false }
    return $arguments[$index] -cmatch '^-cachedir=.+$' -and
        $arguments[$index + 1] -cmatch '^-useTimeStampedLogFileNames=[01]$' -and
        $arguments[$index + 2] -cmatch '^-debugLogFile=.*$'
}

function Assert-TrialJavaCaptureInventory($Process, [string]$ExpectedExecutablePath, [DateTime]$ExpectedStartUtc,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType = 'SinglePlayer') {
    $javaProcesses = @(Get-Process -Name java -ErrorAction SilentlyContinue)
    $metadata = @()
    try {
        $owned = @($javaProcesses | Where-Object { $_.Id -eq $Process.Id })
        if ($owned.Count -ne 1) { throw 'CapFrameX requires the owned trial client in the java process inventory.' }
        if ($javaProcesses.Count -eq 1) { return }
        if ($SessionType -ne 'Multiplayer' -or $javaProcesses.Count -ne 2) {
            throw 'CapFrameX captures by name: exactly one java process must exist, apart from a verified native Host child in Multiplayer.'
        }
        $child = @($javaProcesses | Where-Object { $_.Id -ne $Process.Id })[0]
        # Retain a process handle through CIM verification; an exited PID cannot be
        # reused while this handle exists. Dispose inventory handles in every outcome.
        $null = $child.Handle
        $child.Refresh()
        $started = $child.StartTime.ToUniversalTime()
        if ($child.HasExited -or $started -le $ExpectedStartUtc.ToUniversalTime()) { throw 'Unverified java process beside the trial client.' }
        $image = Get-TrialCapFrameXExecutable $child
        $metadata = @(Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId = ' + [int]$child.Id) -OperationTimeoutSec 5 -ErrorAction Stop)
        if ($metadata.Count -ne 1 -or [int]$metadata[0].ProcessId -ne $child.Id -or
            [int]$metadata[0].ParentProcessId -ne $Process.Id -or -not $image -or
            [IO.Path]::GetFullPath($image) -ine [IO.Path]::GetFullPath($ExpectedExecutablePath) -or
            -not $metadata[0].ExecutablePath -or
            [IO.Path]::GetFullPath($metadata[0].ExecutablePath) -ine [IO.Path]::GetFullPath($ExpectedExecutablePath) -or
            -not (Test-TrialNativeHostArguments $metadata[0].CommandLine $ExpectedExecutablePath)) {
            throw 'An additional java process is not the verified native headless Host child.'
        }
        $child.Refresh()
        if ($child.HasExited -or $child.StartTime.ToUniversalTime() -ne $started) { throw 'Host child identity changed during capture preflight.' }
    } finally {
        foreach ($entry in $metadata) {
            if ($entry -is [IDisposable]) { try { $entry.Dispose() } catch { } }
        }
        foreach ($item in $javaProcesses) {
            if (-not [Object]::ReferenceEquals($item, $Process) -and $item.PSObject.Methods['Dispose']) {
                try { $item.Dispose() } catch { }
            }
        }
    }
}

function Assert-TrialCapFrameXTarget($Client, $Process, [string]$ExpectedExecutablePath, [DateTime]$ExpectedStartUtc,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType = 'SinglePlayer',
    [switch]$AllowPending, [Collections.IDictionary]$Evidence) {
    $identity = Assert-JfrTargetProcess $Process $ExpectedExecutablePath $ExpectedStartUtc
    Assert-TrialJavaCaptureInventory $Process $ExpectedExecutablePath $ExpectedStartUtc -SessionType $SessionType
    $eligible = @(Invoke-TrialFrameRequest $Client 'GET' '/api/processes')
    $visible = $eligible -ccontains 'java'
    if ($null -ne $Evidence) {
        # No names of unrelated applications in the shared diagnostics.
        $Evidence['checks'] += 1
        $Evidence['listedCount'] = $eligible.Count
        $Evidence['javaVisible'] = $visible
        $Evidence['checkedUtc'] = [DateTime]::UtcNow.ToString('o')
    }
    if (-not $visible) {
        if ($AllowPending) { return $null }
        throw ('The owned java process is not capture-eligible in CapFrameX. ' + (Get-TrialJavaCaptureHint))
    }
    # Recheck identity and uniqueness after the HTTP read, immediately before POST.
    $null = Assert-JfrTargetProcess $Process $ExpectedExecutablePath $ExpectedStartUtc
    Assert-TrialJavaCaptureInventory $Process $ExpectedExecutablePath $ExpectedStartUtc -SessionType $SessionType
    return $identity
}

function Start-TrialFrameCapture($Client, $Process, [string]$ExpectedExecutablePath, [DateTime]$ExpectedStartUtc,
    [string]$Directory, [ValidateRange(1, 300)][int]$Seconds, [string]$Token,
    [ValidateSet('SinglePlayer','Multiplayer')][string]$SessionType = 'SinglePlayer') {
    if ([string]::IsNullOrWhiteSpace($Token) -or [string]::IsNullOrWhiteSpace($Directory)) {
        throw 'A unique capture token and new capture directory are required.'
    }
    $directoryPath = [IO.Path]::GetFullPath($Directory)
    Assert-TrialFramePath $directoryPath
    if (Test-Path -LiteralPath $directoryPath) { throw 'CapFrameX capture directory must be new; existing captures are preserved.' }
    $null = Assert-TrialCapFrameXTarget $Client $Process $ExpectedExecutablePath $ExpectedStartUtc -SessionType $SessionType
    $null = New-Item -ItemType Directory -Path $directoryPath -ErrorAction Stop
    # REST builds new CaptureOptions: CaptureDelay defaults to zero. GUI delay
    # settings are not copied. JsonCsv is the enum NAME, not the UI's JSON + CSV.
    $requestedUtc = [DateTime]::UtcNow.ToString('o')
    $answer = Invoke-TrialFrameRequest $Client 'POST' '/api/capture' ([ordered]@{
        ProcessName = 'java'; CaptureTime = $Seconds; CaptureFileMode = 'JsonCsv';
        RecordDirectory = $directoryPath; Comment = $Token
    })
    if ((Get-TrialFrameProperty $answer 'Message') -cne 'Capture started') {
        throw 'CapFrameX did not acknowledge capture start. Outcome may be unknown; preserve the capture directory and do not retry.'
    }
    return [pscustomobject][ordered]@{ directory = $directoryPath; token = $Token; targetPid = [int]$Process.Id;
        processName = 'java'; seconds = $Seconds; requestedUtc = $requestedUtc; acknowledgedUtc = [DateTime]::UtcNow.ToString('o') }
}

function Complete-TrialFrameCapture($Receipt) {
    # Nonblocking: no sleeps, network calls, capture stops, renames or deletions.
    # REST acknowledgements do not prove frames were written. JSON contains no
    # PID; the accompanying raw CSV's ProcessID is the authoritative frame PID.
    Assert-TrialFramePath $Receipt.directory
    if (-not (Test-Path -LiteralPath $Receipt.directory -PathType Container)) { return $null }
    $jsonFiles = @(Get-ChildItem -LiteralPath $Receipt.directory -Filter '*.json' -File -ErrorAction Stop)
    $csvFiles = @(Get-ChildItem -LiteralPath $Receipt.directory -Filter '*.csv' -File -ErrorAction Stop)
    if ($jsonFiles.Count -gt 1 -or $csvFiles.Count -gt 1) { throw 'Multiple CapFrameX output files found in the owned capture directory.' }
    if ($jsonFiles.Count -ne 1 -or $csvFiles.Count -ne 1) { return $null }
    Assert-TrialFramePath $jsonFiles[0].FullName
    Assert-TrialFramePath $csvFiles[0].FullName
    $jsonStream = $null
    $csvStream = $null
    try {
        try {
            $jsonStream = [IO.FileStream]::new($jsonFiles[0].FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $csvStream = [IO.FileStream]::new($csvFiles[0].FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $jsonSnapshot = Read-TrialFrameStream $jsonStream
            $csvSnapshot = Read-TrialFrameStream $csvStream
        } catch { return $null } # Writer may still hold or be filling an output.
        try { $session = $jsonSnapshot.Text | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
        $info = Get-TrialFrameProperty $session 'Info'
        if ((Get-TrialFrameProperty $info 'Comment') -cne $Receipt.token) { throw 'CapFrameX output token does not match this capture.' }
        $expectedName = $Receipt.processName + '.exe'
        if ((Get-TrialFrameProperty $info 'ProcessName') -ine $expectedName) { throw 'CapFrameX JSON process name does not match the owned capture.' }
        $runs = @(Get-TrialFrameProperty $session 'Runs')
        if ($runs.Count -gt 1) { throw 'Unexpected multiple runs in the CapFrameX output.' }
        if ($runs.Count -ne 1) { return $null }
        $data = Get-TrialFrameProperty $runs[0] 'CaptureData'
        $frames = @(Get-TrialFrameProperty $data 'MsBetweenPresents')
        $times = @(Get-TrialFrameProperty $data 'TimeInSeconds')
        if (-not $frames.Count -or $times.Count -ne $frames.Count) { return $null }
        $durationMs = 0.0
        foreach ($frame in $frames) {
            $number = 0.0
            if ($null -eq $frame -or -not [double]::TryParse([string]$frame, [Globalization.NumberStyles]::Float,
                [Globalization.CultureInfo]::InvariantCulture, [ref]$number) -or [double]::IsNaN($number) -or
                [double]::IsInfinity($number) -or $number -lt 0) { throw 'Invalid CapFrameX frametime data.' }
            $durationMs += $number
        }
        $duration = $durationMs / 1000.0
        if ($duration -le 0 -or $duration -lt ([double]$Receipt.seconds - 1.0)) { return $null }
        if ($duration -gt ([double]$Receipt.seconds + 5.0)) { throw 'CapFrameX capture duration exceeds this session window.' }
        $lines = @($csvSnapshot.Text -split '\r?\n' | Where-Object { $_.Trim() })
        if ($lines.Count -and $lines[0] -eq '//Ignore=true') { $lines = @($lines | Select-Object -Skip 1) }
        if ($lines.Count -lt 2) { return $null }
        try { $rows = @($lines | ConvertFrom-Csv -ErrorAction Stop) } catch { return $null }
        if (-not $rows.Count) { return $null }
        if ($null -eq $rows[0].PSObject.Properties['ProcessID']) { throw 'CapFrameX raw CSV has no ProcessID column.' }
        foreach ($row in $rows) {
            $framePid = 0
            if (-not [int]::TryParse([string](Get-TrialFrameProperty $row 'ProcessID'), [ref]$framePid)) { return $null }
            if ($framePid -ne [int]$Receipt.targetPid) { throw 'CapFrameX raw CSV contains frames from the wrong PID.' }
            $application = Get-TrialFrameProperty $row 'Application'
            if ($null -ne $application -and ([string]$application).Trim() -ine $expectedName) {
                throw 'CapFrameX raw CSV process name does not match the owned capture.'
            }
        }
        if ($rows.Count -lt $frames.Count) { return $null } # A partially written CSV is not a completed capture.
        return [pscustomobject][ordered]@{ Json = $jsonFiles[0].FullName; Csv = $csvFiles[0].FullName;
            Token = $Receipt.token; TargetPid = [int]$Receipt.targetPid; ProcessName = $Receipt.processName;
            DurationSeconds = $duration; FrameCount = $frames.Count; CsvFrameCount = $rows.Count;
            JsonSha256 = $jsonSnapshot.Sha256; CsvSha256 = $csvSnapshot.Sha256 }
    } finally {
        if ($csvStream) { $csvStream.Dispose() }
        if ($jsonStream) { $jsonStream.Dispose() }
    }
}
