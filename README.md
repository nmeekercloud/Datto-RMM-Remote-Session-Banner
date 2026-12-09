# Datto RMM Remote Session Banner

> **Public beta (v1.0.5).** Unofficial community project, not affiliated with or supported by Datto or Kaseya. Not yet validated against a live Datto tenant. Test on a non-production device first.

Shows a movable, semi-transparent banner on Windows endpoints while a Datto **Web Remote** or **Splashtop** session is active. It also writes the active technicians (first name plus last initial) to a Datto RMM device **UDF**, so you can see who is connected from the RMM console.

## What it looks like

![Illustration of the banner at the top of a Windows desktop](banner.png)

*Illustration with a placeholder technician name. Drag to move. Double-click or right-click to minimize.*

![Illustration of the minimized banner](banner-minimized.png)

## Contents

- [Requirements](#requirements)
- [Before you start](#before-you-start)
- [Deploy with Datto RMM](#deploy-with-datto-rmm)
- [Verify the deployment](#verify-the-deployment)
- [Roll out to production](#roll-out-to-production)
- [Uninstall](#uninstall)
- [Manual install (no Datto)](#manual-install-no-datto)
- [What gets installed](#what-gets-installed)
- [How it works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [Known limitations](#known-limitations)
- [Security, contributing, license](#security-contributing-license)

## Requirements

- Windows with 64-bit Windows PowerShell 5.1
- Datto RMM agent with Web Remote installed
- Datto RMM permission to create components and jobs
- One unused device UDF slot (1-30). Default is **21**.

## Before you start

1. **Get authorization.** The installer adds a selective DEBUG logging rule to the Web Remote `nlog.config` so technician names appear in logs. Matching log events can contain more than names. You are responsible for approval and for your data-handling policy.
2. **Pick a UDF slot.** Choose one that no other component, monitor or script uses. Name the slot **Active Sessions** in Datto RMM.
3. **Pick a test device.** Use a Windows endpoint you can safely test on, with no one connected remotely.
4. **Remove other editions.** Don't install this alongside another version of this monitor. Both would edit vendor logging and write to the same UDF.
5. **Download the files.** Clone the repo or download the ZIP, and keep every file name exactly as is.

## Deploy with Datto RMM

You will create two components. Install is required. Uninstall is strongly recommended.

### Step 1: Create the Install component

1. In Datto RMM, go to **Automation > Components** and click **Create Component**. (Datto's label for this area is the Component Library.)
2. Set:
   - **Name:** `[WIN] Remote Session Banner - Install`
   - **Category:** Scripts
   - **Script type:** PowerShell
3. Open `Datto-Install-Component.ps1` from this repo. **Paste its full contents** into the script body.
4. Under **Files / Attachments**, attach these six files **individually**, keeping the exact names:
   - `Install.ps1`
   - `Uninstall.ps1`
   - `Monitor.ps1`
   - `Banner.ps1`
   - `LaunchBanner.vbs`
   - `Logging.ps1`
5. (Optional) Add an **input variable**:

   | Name | Type | Default | Purpose |
   |---|---|---|---|
   | `usrUdfSlot` | String | `21` | UDF slot number (1-30) |

   Leave it out to use slot 21. Whatever value you choose, use the **same value in every job** for this component.
6. Set the component **Timeout** to **1800** seconds. The installer waits up to 20 minutes for the monitor to start, so the default timeout is too short.
7. Save the component.

### Step 2: Create the Uninstall component

1. Create another PowerShell component named `[WIN] Remote Session Banner - Uninstall`.
2. Paste in the contents of `Datto-Uninstall-Component.ps1`.
3. Attach `Uninstall.ps1` and `Logging.ps1` only.
4. Save.

### Step 3: Test with a quick job

1. Open your test device and run a **Quick Job** with the **[WIN] Remote Session Banner - Install** component. Quick jobs run as the local system account.
2. If you added `usrUdfSlot`, set it in the run dialog.
3. Open the job's **stdout**. Expected output:
   - First run: progress lines (`Monitor verification: elapsed ...`) about once a minute until the monitor is verified. This is usually quick, but can take several minutes on slow or busy endpoints. Then a table showing `RemoteSessionMonitor` and `RemoteSessionBanner` tasks, with the monitor `Running`.
   - Second run: `Already current and healthy: 1.0.5.`
4. If you see `Deployment deferred: active remote session detected`, wait for the session to end and run it again.

## Verify the deployment

Check each item on the test device:

- [ ] Both scheduled tasks exist: `RemoteSessionMonitor` (Running) and `RemoteSessionBanner`.
- [ ] `C:\ProgramData\RemoteSessionMonitor\state.json` exists and its `Updated` time is recent (within about 30 seconds).
- [ ] **Remote Session Monitor** appears in Windows Apps / Programs and Features.
- [ ] Connect with **Web Remote** from the console. The banner appears at the top of the screen. The UDF shows the technician name after the next agent upload.
- [ ] Disconnect. The banner hides, and the UDF returns to `No Active Sessions`.
- [ ] Repeat with **Splashtop**.
- [ ] Check `C:\ProgramData\RemoteSessionMonitor\monitor-error.log` is empty or absent.

The UDF is not instant. The agent uploads it on its own schedule, so allow a few minutes.

## Roll out to production

1. In **Automation > Jobs**, click **Create Job**.
2. Add the **[WIN] Remote Session Banner - Install** component. Set `usrUdfSlot` if you use it.
3. Add targets. A Windows device filter or a site works well.
4. Set the schedule to **recurring**, for example daily. This is safe because the installer:
   - skips devices that are already current and healthy,
   - skips downgrades,
   - defers while a remote session is active, and retries on the next run.
5. Under **Execution**, choose **Run as system account**.
6. Create the job.

To upgrade later, raise `$ComponentVersion` in `Install.ps1`, re-attach the changed files to the component, and let the recurring job run.

## Uninstall

**Datto:** run the **[WIN] Remote Session Banner - Uninstall** component as the system account, as a quick job or a scheduled job.

**What it does:** stops and removes both tasks and their files, removes the logging rule it added, sets the UDF to `Not Installed`, and removes the registry entries. It doesn't touch unrelated vendor settings or backups. It searches the standard and any alternate `CentraStage*` data folders for its own logging rule.

**Changing the UDF slot:** uninstall first, wait for the agent to upload `Not Installed`, then reinstall with the new slot.

## Manual install (no Datto)

Use an elevated **64-bit** Windows PowerShell console, in the folder with all the files:

```powershell
.\Install.ps1 -UdfSlot 21
.\Uninstall.ps1
```

## What gets installed

| Item | Location |
|---|---|
| Scripts | `C:\Program Files\Remote Session Monitor` |
| State and error log | `C:\ProgramData\RemoteSessionMonitor` |
| UDF value | `HKLM\SOFTWARE\CentraStage\Custom<N>` |
| Version and slot | `HKLM\SOFTWARE\RemoteSessionMonitor` |
| Scheduled tasks | `RemoteSessionMonitor` (SYSTEM, at startup), `RemoteSessionBanner` (Users group, at logon) |

## How it works

- The monitor reads the Datto Web Remote and agent logs and updates `state.json` roughly every 750 ms.
- The Web Remote log location is found from the running Datto agent (`AEMAgent`, falling back to `RMM.WebRemote`), so alternate roots such as `CentraStage_a` work. The monitor rechecks every 60 seconds and switches paths if the agent moves.
- The UDF is rewritten when it changes and every 15 seconds.
- Web Remote names are tied to the session GUID from log events.
- Splashtop is detected from agent connect and disconnect messages.
- The banner reads `state.json`, stays on top, and hides when no session is active. Drag to move. Double-click or right-click to minimize or restore.
- `Logging.ps1` checks every 60 seconds that its logging rule is present. It keeps unrelated rules and removes only its own on uninstall.

## Troubleshooting

| Symptom | What to check |
|---|---|
| `Missing component attachment` | An attachment is missing or renamed. Re-attach all six files with the exact names. |
| `Run this installer using 64-bit Windows PowerShell` | Run the component as the system account on a 64-bit OS. |
| `Datto RMM registry key missing` | The Datto agent isn't installed on the device. |
| `Active Web Remote logging configurations unavailable` (install warning) | Web Remote isn't installed or hasn't run yet. The install continues and the monitor retries every 60 seconds. |
| `Unsupported Web Remote logging configuration` | The vendor `nlog.config` differs from what was tested. Review it manually. |
| `Existing identity logging filter` | Another deployment already added a similar rule. Uninstall it first. |
| `Uninstall the existing public version before changing its UDF slot` | Run Uninstall, then reinstall with the new slot. |
| `Deployment deferred` | A remote session is active. It retries on the next run. |
| `Monitor startup verification timed out after 20 minutes` | The files and tasks are in place, but the monitor never showed a live heartbeat. Check `monitor-error.log` (the last lines are printed in stdout) and confirm the component timeout is 1800 seconds. |
| No banner appears | Check that a user is signed in interactively and `RemoteSessionBanner` is running. |
| UDF not updating | Check `monitor-error.log`, and allow time for the agent upload. |
| Name shows `Web Remote technician` | Identity wasn't found in the logs. Check the logging rule was added. |

## Known limitations

- Splashtop sessions already active at first install can't be reliably detected. Restart recovery and banner flashing are unresolved.
- Splashtop disconnect matching depends on your username conventions.
- Web Remote restart recovery is limited to the available log tail.
- Vendor log formats may change without notice.
- The UDF is informational only. It is not a security control or an audit record.
- `state.json` is readable by local users, because the banner needs it.

## Security, contributing, license

- See [SECURITY.md](SECURITY.md). Never post raw logs, state files, screenshots showing names, or tenant details in issues.
- Raise `$ComponentVersion` in `Install.ps1` for any payload change, and add a CHANGELOG entry.
- Released under the [MIT License](LICENSE).
