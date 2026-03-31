param(
    [Parameter(Position = 0)]
    [ValidateSet("list", "get", "set", "hdmi", "dp")]
    [string]$Command = "list",

    [Parameter(Position = 1)]
    [string]$Input,

    [string]$Monitor,

    [int]$Index = -1,

    [switch]$All,

    [double]$DelaySeconds = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class MonitorControl
{
    public delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdcMonitor, IntPtr lprcMonitor, IntPtr dwData);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct PHYSICAL_MONITOR
    {
        public IntPtr hPhysicalMonitor;

        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szPhysicalMonitorDescription;
    }

    [DllImport("user32.dll")]
    public static extern bool EnumDisplayMonitors(
        IntPtr hdc,
        IntPtr lprcClip,
        MonitorEnumProc lpfnEnum,
        IntPtr dwData
    );

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(
        IntPtr hMonitor,
        out uint numberOfPhysicalMonitors
    );

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetPhysicalMonitorsFromHMONITOR(
        IntPtr hMonitor,
        uint physicalMonitorArraySize,
        [Out] PHYSICAL_MONITOR[] physicalMonitorArray
    );

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool DestroyPhysicalMonitor(IntPtr hMonitor);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetVCPFeatureAndVCPFeatureReply(
        IntPtr hMonitor,
        byte bVCPCode,
        out uint pvct,
        out uint pdwCurrentValue,
        out uint pdwMaximumValue
    );

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool SetVCPFeature(
        IntPtr hMonitor,
        byte bVCPCode,
        uint dwNewValue
    );

    public static List<PHYSICAL_MONITOR> GetPhysicalMonitors()
    {
        var monitors = new List<PHYSICAL_MONITOR>();

        MonitorEnumProc callback = (hMonitor, hdcMonitor, lprcMonitor, dwData) =>
        {
            uint count;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitor, out count) || count == 0)
            {
                return true;
            }

            var chunk = new PHYSICAL_MONITOR[count];
            if (!GetPhysicalMonitorsFromHMONITOR(hMonitor, count, chunk))
            {
                return true;
            }

            monitors.AddRange(chunk);
            return true;
        };

        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, callback, IntPtr.Zero);
        return monitors;
    }
}
"@

$InputMap = @{
    "VGA1"         = 0x01
    "VGA2"         = 0x02
    "DVI1"         = 0x03
    "DVI2"         = 0x04
    "COMPOSITE1"   = 0x05
    "COMPOSITE2"   = 0x06
    "SVIDEO1"      = 0x07
    "SVIDEO2"      = 0x08
    "TUNER1"       = 0x09
    "TUNER2"       = 0x0A
    "TUNER3"       = 0x0B
    "COMPONENT1"   = 0x0C
    "COMPONENT2"   = 0x0D
    "COMPONENT3"   = 0x0E
    "DISPLAYPORT1" = 0x0F
    "DP1"          = 0x0F
    "DISPLAYPORT2" = 0x10
    "DP2"          = 0x10
    "HDMI1"        = 0x11
    "HDMI2"        = 0x12
}

function Get-PhysicalMonitorRecords {
    $monitors = [MonitorControl]::GetPhysicalMonitors()
    $records = @()

    for ($i = 0; $i -lt $monitors.Count; $i++) {
        $records += [pscustomobject]@{
            Index       = $i
            Handle      = $monitors[$i].hPhysicalMonitor
            Description = $monitors[$i].szPhysicalMonitorDescription
        }
    }

    return $records
}

function Close-PhysicalMonitors {
    param([object[]]$Records)

    foreach ($record in $Records) {
        if ($null -ne $record.Handle -and $record.Handle -ne [IntPtr]::Zero) {
            [void][MonitorControl]::DestroyPhysicalMonitor($record.Handle)
        }
    }
}

function Resolve-InputCode {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw "Input name is required. Try HDMI1 or DP1."
    }

    $normalized = $Name.Trim().ToUpperInvariant()

    if ($normalized -eq "HDMI") {
        $normalized = "HDMI1"
    }

    if ($normalized -eq "DISPLAYPORT" -or $normalized -eq "DP") {
        $normalized = "DP1"
    }

    if (-not $InputMap.ContainsKey($normalized)) {
        $valid = ($InputMap.Keys | Sort-Object -Unique) -join ", "
        throw "Unknown input '$Name'. Valid values: $valid"
    }

    return [uint32]$InputMap[$normalized]
}

function Resolve-TargetMonitor {
    param(
        [object[]]$Records,
        [string]$MonitorName,
        [int]$MonitorIndex
    )

    if ($MonitorIndex -ge 0) {
        $match = $Records | Where-Object { $_.Index -eq $MonitorIndex }
        if (-not $match) {
            throw "No monitor found with index $MonitorIndex."
        }

        return $match
    }

    if (-not [string]::IsNullOrWhiteSpace($MonitorName)) {
        $match = $Records | Where-Object { $_.Description -like "*$MonitorName*" }
        if (-not $match) {
            throw "No monitor description matched '$MonitorName'."
        }

        if (@($match).Count -gt 1) {
            throw "Monitor name '$MonitorName' matched multiple monitors. Use -Index instead."
        }

        return $match
    }

    if ($Records.Count -eq 1) {
        return $Records[0]
    }

    throw "Multiple monitors found. Use -Index or -Monitor to choose one."
}

function Resolve-TargetMonitors {
    param(
        [object[]]$Records,
        [string]$MonitorName,
        [int]$MonitorIndex,
        [bool]$SelectAll
    )

    if ($SelectAll) {
        return @($Records)
    }

    return @(Resolve-TargetMonitor -Records $Records -MonitorName $MonitorName -MonitorIndex $MonitorIndex)
}

function Get-CurrentInput {
    param([IntPtr]$Handle)

    $featureType = 0
    $currentValue = 0
    $maxValue = 0

    $ok = [MonitorControl]::GetVCPFeatureAndVCPFeatureReply(
        $Handle,
        0x60,
        [ref]$featureType,
        [ref]$currentValue,
        [ref]$maxValue
    )

    if (-not $ok) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "Unable to read input source via DDC/CI. Win32 error: $code"
    }

    return [uint32]$currentValue
}

function Set-CurrentInput {
    param(
        [IntPtr]$Handle,
        [uint32]$InputCode
    )

    $ok = [MonitorControl]::SetVCPFeature($Handle, 0x60, $InputCode)
    if (-not $ok) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "Unable to switch input source via DDC/CI. Win32 error: $code"
    }
}

function Invoke-OptionalDelay {
    param([double]$Seconds)

    if ($Seconds -lt 0) {
        throw "DelaySeconds cannot be negative."
    }

    if ($Seconds -gt 0) {
        Start-Sleep -Milliseconds ([int][Math]::Round($Seconds * 1000))
    }
}

function Format-InputName {
    param([uint32]$Code)

    switch ($Code) {
        0x01 { return "VGA1" }
        0x02 { return "VGA2" }
        0x03 { return "DVI1" }
        0x04 { return "DVI2" }
        0x05 { return "COMPOSITE1" }
        0x06 { return "COMPOSITE2" }
        0x07 { return "SVIDEO1" }
        0x08 { return "SVIDEO2" }
        0x09 { return "TUNER1" }
        0x0A { return "TUNER2" }
        0x0B { return "TUNER3" }
        0x0C { return "COMPONENT1" }
        0x0D { return "COMPONENT2" }
        0x0E { return "COMPONENT3" }
        0x0F { return "DISPLAYPORT1" }
        0x10 { return "DISPLAYPORT2" }
        0x11 { return "HDMI1" }
        0x12 { return "HDMI2" }
        default { return ("0x{0:X2}" -f $Code) }
    }
}

$records = Get-PhysicalMonitorRecords

if ($records.Count -eq 0) {
    throw "No physical monitors were found. Make sure the display is connected and supports DDC/CI."
}

try {
    switch ($Command) {
        "list" {
            foreach ($record in $records) {
                $current = $null
                try {
                    $current = Format-InputName (Get-CurrentInput -Handle $record.Handle)
                }
                catch {
                    $current = "Unknown"
                }

                [pscustomobject]@{
                    Index       = $record.Index
                    Description = $record.Description
                    CurrentInput = $current
                }
            }
        }

        "get" {
            $targets = Resolve-TargetMonitors -Records $records -MonitorName $Monitor -MonitorIndex $Index -SelectAll $All.IsPresent

            foreach ($target in $targets) {
                $current = Get-CurrentInput -Handle $target.Handle

                [pscustomobject]@{
                    Index        = $target.Index
                    Description  = $target.Description
                    CurrentInput = Format-InputName $current
                    CurrentCode  = ("0x{0:X2}" -f $current)
                }
            }
        }

        "set" {
            $inputCode = Resolve-InputCode -Name $Input
            $targets = Resolve-TargetMonitors -Records $records -MonitorName $Monitor -MonitorIndex $Index -SelectAll $All.IsPresent

            Invoke-OptionalDelay -Seconds $DelaySeconds

            foreach ($target in $targets) {
                Set-CurrentInput -Handle $target.Handle -InputCode $inputCode

                Start-Sleep -Milliseconds 500

                $current = $null
                try {
                    $current = Get-CurrentInput -Handle $target.Handle
                }
                catch {
                    $current = $inputCode
                }

                [pscustomobject]@{
                    Index          = $target.Index
                    Description    = $target.Description
                    RequestedInput = Format-InputName $inputCode
                    CurrentInput   = Format-InputName $current
                }
            }
        }

        "hdmi" {
            $targets = Resolve-TargetMonitors -Records $records -MonitorName $Monitor -MonitorIndex $Index -SelectAll $All.IsPresent
            Invoke-OptionalDelay -Seconds $DelaySeconds

            foreach ($target in $targets) {
                Set-CurrentInput -Handle $target.Handle -InputCode (Resolve-InputCode -Name "HDMI1")

                [pscustomobject]@{
                    Index          = $target.Index
                    Description    = $target.Description
                    RequestedInput = "HDMI1"
                }
            }
        }

        "dp" {
            $targets = Resolve-TargetMonitors -Records $records -MonitorName $Monitor -MonitorIndex $Index -SelectAll $All.IsPresent
            Invoke-OptionalDelay -Seconds $DelaySeconds

            foreach ($target in $targets) {
                Set-CurrentInput -Handle $target.Handle -InputCode (Resolve-InputCode -Name "DP1")

                [pscustomobject]@{
                    Index          = $target.Index
                    Description    = $target.Description
                    RequestedInput = "DISPLAYPORT1"
                }
            }
        }
    }
}
finally {
    Close-PhysicalMonitors -Records $records
}
