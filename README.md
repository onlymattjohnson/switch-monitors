# switch-monitors

Small PowerShell CLI for switching a monitor input source on Windows through DDC/CI.

## Requirements

- Windows
- A monitor that supports DDC/CI
- DDC/CI enabled in the monitor's on-screen menu
- PowerShell 5+ or PowerShell 7+

## Usage

List detected monitors:

```powershell
.\switch-monitor-input.ps1
.\switch-monitor-input.ps1 list
```

Get the current input for a monitor:

```powershell
.\switch-monitor-input.ps1 get -Index 0
.\switch-monitor-input.ps1 get -Monitor Dell
.\switch-monitor-input.ps1 get -All
```

Switch to HDMI:

```powershell
.\switch-monitor-input.ps1 hdmi -Index 0
.\switch-monitor-input.ps1 set HDMI -Index 0
.\switch-monitor-input.ps1 set HDMI1 -Monitor Dell
.\switch-monitor-input.ps1 hdmi -All
.\switch-monitor-input.ps1 hdmi -All -DelaySeconds 2
```

Switch to DisplayPort:

```powershell
.\switch-monitor-input.ps1 dp -Index 0
.\switch-monitor-input.ps1 set DP -Index 0
.\switch-monitor-input.ps1 set DISPLAYPORT1 -Monitor Dell
.\switch-monitor-input.ps1 dp -All
.\switch-monitor-input.ps1 dp -All -DelaySeconds 2
```

Use `-All` to apply the command to every detected monitor at once.
Use `-DelaySeconds` to wait before a switch command runs.

## Supported input aliases

- `HDMI` -> `HDMI1`
- `DP` -> `DISPLAYPORT1`
- `DISPLAYPORT` -> `DISPLAYPORT1`

Full names supported by the script:

- `VGA1`, `VGA2`
- `DVI1`, `DVI2`
- `COMPOSITE1`, `COMPOSITE2`
- `SVIDEO1`, `SVIDEO2`
- `TUNER1`, `TUNER2`, `TUNER3`
- `COMPONENT1`, `COMPONENT2`, `COMPONENT3`
- `DISPLAYPORT1`, `DISPLAYPORT2`, `DP1`, `DP2`
- `HDMI1`, `HDMI2`

## Example wrapper functions

Add these to your PowerShell profile if you want short commands:

```powershell
function monitor-hdmi {
    & "$HOME\code\switch-monitors\switch-monitor-input.ps1" set HDMI -Index 0
}

function monitor-dp {
    & "$HOME\code\switch-monitors\switch-monitor-input.ps1" set DP -Index 0
}
```

## Notes

If the script cannot find your monitor or the input change fails, the monitor usually does not expose input switching through DDC/CI, or DDC/CI is disabled in the monitor settings.
