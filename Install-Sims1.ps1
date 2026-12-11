<#
.SYNOPSIS
    Starts the installer of the original The Sims (2000) CD on 64-bit Windows 10/11.

.DESCRIPTION
    The installer on the original disc cannot run on 64-bit Windows:

      1. Setup\<Language>\_s327.exe is a 16-bit InstallShield 5 stub.
      2. The setup script refuses to run without the argument the disc launcher
         passes ("Please use the launcher to install.").
      3. The 32-bit InstallShield engine can hang invisibly because another
         program does not answer its window messages.

    This script works around all three: it downloads the open-source 16-bit
    emulator otvdm (winevdm), starts the stub through it with the launcher
    argument, and watches the engine for a blocked SendMessage call.

    It does not contain or download any game files and does not touch the
    copy protection. You need your own original disc and serial number.

.PARAMETER Drive
    Drive letter of the disc (e.g. D). Detected automatically if omitted.

.PARAMETER Language
    Name of the folder below <Drive>:\Setup to install from (e.g. German).
    Only needed if the disc contains more than one language.

.PARAMETER LauncherArgument
    Number passed to the setup stub. Defaults to the SKU value in MAXIS.INI.

.PARAMETER KillBlockers
    End a process that blocks the setup engine without asking first.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install-Sims1.ps1
#>
[CmdletBinding()]
param(
    [string]$Drive,
    [string]$Language,
    [string]$LauncherArgument,
    [switch]$KillBlockers
)

$ErrorActionPreference = 'Stop'

$OtvdmVersion = 'v0.9.0'
$OtvdmUrl     = "https://github.com/otya128/winevdm/releases/download/$OtvdmVersion/otvdm-$OtvdmVersion.zip"
$OtvdmSha256  = '842B11AED5FA81F3E1D4272E0EE7D37F1A5A8F936DE825309DDA672835E16FD4'
$ToolDir      = Join-Path $env:LOCALAPPDATA 'Sims1DiscInstaller'

function Find-SimsDisc {
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        if (-not $d.IsReady) { continue }
        $root = $d.RootDirectory.FullName
        if ((Test-Path (Join-Path $root 'MAXIS.INI')) -and
            (Get-ChildItem (Join-Path $root 'Setup') -Filter '_s327.exe' -Recurse -ErrorAction SilentlyContinue)) {
            return $root
        }
    }
}

function Get-Otvdm {
    $exe = Join-Path $ToolDir "otvdm-$OtvdmVersion\otvdmw.exe"
    if (Test-Path $exe) { return $exe }

    New-Item -ItemType Directory -Force $ToolDir | Out-Null
    $zip = Join-Path $ToolDir 'otvdm.zip'
    Write-Host "Downloading otvdm $OtvdmVersion ..."
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $OtvdmUrl -OutFile $zip -UseBasicParsing

    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    if ($hash -ne $OtvdmSha256) {
        Remove-Item $zip -Force
        throw "otvdm download has an unexpected checksum ($hash). Nothing was run."
    }
    Expand-Archive $zip -DestinationPath $ToolDir -Force
    Remove-Item $zip -Force
    if (-not (Test-Path $exe)) { throw "otvdmw.exe not found after unpacking to $ToolDir." }
    return $exe
}

# Wait Chain Traversal: tells us which process a blocked thread is waiting for.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class SimsWaitChain
{
    const int NodeSize = 280;          // sizeof(WAITCHAIN_NODE_INFO)
    const int WctThreadType = 8;
    const int WctStatusBlocked = 3;

    [DllImport("advapi32.dll", SetLastError = true)]
    static extern IntPtr OpenThreadWaitChainSession(int flags, IntPtr callback);

    [DllImport("advapi32.dll")]
    static extern void CloseThreadWaitChainSession(IntPtr handle);

    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool GetThreadWaitChain(IntPtr handle, IntPtr context, int flags, int threadId,
                                          ref int nodeCount, IntPtr nodes, out bool isCycle);

    // Returns the ids of other processes that the given thread is blocked on.
    public static int[] BlockingProcesses(int threadId, int ownProcessId)
    {
        var result = new List<int>();
        IntPtr session = OpenThreadWaitChainSession(0, IntPtr.Zero);
        if (session == IntPtr.Zero) return result.ToArray();
        int count = 16;
        IntPtr buffer = Marshal.AllocHGlobal(NodeSize * count);
        try
        {
            bool cycle;
            if (GetThreadWaitChain(session, IntPtr.Zero, 7, threadId, ref count, buffer, out cycle))
            {
                for (int i = 0; i < Math.Min(count, 16); i++)
                {
                    IntPtr node = IntPtr.Add(buffer, i * NodeSize);
                    if (Marshal.ReadInt32(node, 0) != WctThreadType) continue;
                    int pid = Marshal.ReadInt32(node, 8);
                    if (pid != ownProcessId && pid != 0 && !result.Contains(pid)) result.Add(pid);
                }
            }
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
            CloseThreadWaitChainSession(session);
        }
        return result.ToArray();
    }
}
'@

function Get-SetupEngine {
    # The 16-bit stub unpacks the 32-bit engine to %TEMP% as _INSxxxx._MP
    Get-Process | Where-Object { $_.ProcessName -like '_INS*' }
}

# --- locate the disc ---------------------------------------------------------
if ($Drive) {
    $root = ($Drive.TrimEnd(':', '\') + ':\')
} else {
    $root = Find-SimsDisc
}
if (-not $root -or -not (Test-Path (Join-Path $root 'Setup'))) {
    throw 'No The Sims disc found. Insert the disc or pass -Drive <letter>.'
}

$stubs = @(Get-ChildItem (Join-Path $root 'Setup') -Filter '_s327.exe' -Recurse)
if ($Language) { $stubs = @($stubs | Where-Object { $_.Directory.Name -eq $Language }) }
if ($stubs.Count -eq 0) { throw "No setup stub (_s327.exe) found below $root`Setup." }
if ($stubs.Count -gt 1) {
    $names = ($stubs | ForEach-Object { $_.Directory.Name }) -join ', '
    throw "The disc contains several languages ($names). Pass -Language <name>."
}
$stub = $stubs[0]

if (-not $LauncherArgument) {
    $ini = Get-Content (Join-Path $root 'MAXIS.INI') -ErrorAction SilentlyContinue
    $LauncherArgument = ($ini | Where-Object { $_ -match '^\s*SKU\s*=\s*(\d+)' } |
                         ForEach-Object { $Matches[1] } | Select-Object -First 1)
    if (-not $LauncherArgument) { throw 'Could not read SKU from MAXIS.INI. Pass -LauncherArgument <number>.' }
}

Write-Host "Disc:      $root"
Write-Host "Language:  $($stub.Directory.Name)"
Write-Host "Argument:  $LauncherArgument"

# --- start the setup ---------------------------------------------------------
$otvdm = Get-Otvdm
Start-Process -FilePath $otvdm -ArgumentList "`"$($stub.FullName)`" $LauncherArgument" -WorkingDirectory $stub.DirectoryName

Write-Host 'Setup started. Waiting for its window ...'
$deadline = (Get-Date).AddSeconds(120)
$refused  = @{}
$shown    = $false

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 5
    $engine = Get-SetupEngine | Select-Object -First 1
    if (-not $engine) { continue }

    $engine.Refresh()
    if ($engine.MainWindowHandle -ne [IntPtr]::Zero) { $shown = $true; break }

    # No window yet: check whether another process is blocking the engine.
    $blockers = @()
    foreach ($t in $engine.Threads) {
        $blockers += [SimsWaitChain]::BlockingProcesses($t.Id, $engine.Id)
    }
    foreach ($blockerId in ($blockers | Select-Object -Unique)) {
        if ($refused[$blockerId]) { continue }
        $bp = Get-Process -Id $blockerId -ErrorAction SilentlyContinue
        if (-not $bp -or $bp.ProcessName -like 'otvdm*') { continue }

        Write-Warning "The setup is blocked by '$($bp.ProcessName)' (PID $blockerId)."
        $kill = $KillBlockers
        if (-not $kill) {
            $answer = Read-Host "End '$($bp.ProcessName)' so the setup can continue? [y/N]"
            $kill = $answer -match '^[yYjJ]'
        }
        if ($kill) {
            try { Stop-Process -Id $blockerId -Force; Write-Host "Ended $($bp.ProcessName)." }
            catch { Write-Warning "Could not end $($bp.ProcessName): $($_.Exception.Message). Try an elevated PowerShell." }
        } else {
            $refused[$blockerId] = $true
        }
    }
}

if ($shown) {
    Write-Host 'The setup window is open. Enter your serial number and follow the wizard.'
} else {
    Write-Warning 'The setup window did not appear within two minutes. See "Troubleshooting" in the README.'
}
