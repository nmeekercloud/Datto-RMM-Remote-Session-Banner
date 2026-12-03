# Datto RMM Remote Session Banner

**Public beta — based on v1.0.3.** Unofficial community project, not affiliated with or supported by Datto or Kaseya.

Displays a movable, semi-transparent banner on Windows during detected Datto Web Remote and Splashtop sessions. Publishes detected technician names (first name and last initial where available) to a configurable Datto RMM device UDF. Unknown Web Remote identities are displayed generically. Concurrent sessions are supported, subject to the limitations below.

## Requirements and precautions

- Windows with 64-bit Windows PowerShell 5.1, Task Scheduler and a Datto RMM agent with Web Remote installed.
- Installation and removal must run elevated, preferably as SYSTEM through Datto RMM.
- Reserve an unused UDF slot from 1–30; default is 21. Label it **Active Sessions** in Datto RMM.
- Obtain authorization to modify agent logging and expose technician identities. The selective DEBUG rule captures whole matching events, which may contain additional sensitive information. Review logs locally and do not publish raw logs or state files.
- Test on an isolated endpoint before production deployment. Do not install alongside another edition of this monitor; both may modify vendor logging and publish to the same UDF. Remove the other edition using its own uninstaller first.

## Datto RMM installation

1. Create a PowerShell component using `Datto-Install-Component.ps1` as its script.
2. Attach `Install.ps1`, `Uninstall.ps1`, `Monitor.ps1`, `Banner.ps1`, `LaunchBanner.vbs` and `Logging.ps1` individually, retaining their filenames.
3. Optionally define a component input variable named `usrUdfSlot` (string, default `21`). Use the same value for subsequent deployment jobs.
4. Run as SYSTEM on a test Windows device with no active remote sessions. Run again to confirm the healthy-version skip behavior.
5. Verify the banner and UDF on connect/disconnect. Only then consider recurring deployment jobs for new devices.

Manual installation from an elevated 64-bit Windows PowerShell console in the extracted directory:

```powershell
.\Install.ps1 -UdfSlot 21
```

Uninstall before changing the selected slot. The old slot is marked `Not Installed` by the uninstaller; allow the agent to upload that value before reusing it.

## How it works

- `RemoteSessionMonitor` scheduled task runs at startup as SYSTEM. It follows the Datto Web Remote and agent logs and updates local state approximately every 750 ms. UDF values are republished on change and every 15 seconds.
- `RemoteSessionBanner` runs at interactive logon under the local Users group with limited privileges. It reads local state, displays an always-on-top banner and hides it when no message is available. Drag to move; double-click or use the context menu to minimize/restore.
- Web Remote identity is correlated to the exact session GUID using Datto log events. No Windows notification database access or external SQLite dependency is required.
- Splashtop detection uses agent log connection/disconnection messages and username matching.
- `Logging.ps1` adds a marked selective DEBUG rule to recognized Web Remote NLog configurations. It checks every 60 seconds, preserves existing unrelated rules and does not request a service restart. Uninstall removes only the exact owned rule. Unsupported configurations require manual review.
- Installed files are under `C:\Program Files\Remote Session Monitor`; state and errors are under `C:\ProgramData\RemoteSessionMonitor`. The monitor writes to `HKLM\SOFTWARE\CentraStage\CustomN`, where N is the configured slot. Version and slot settings are stored under `HKLM\SOFTWARE\RemoteSessionMonitor`.
- The installer uses file hashes, task status and state freshness to verify existing installations, skips downgrades and defers deployment when a known remote session is active. It also creates a Windows uninstall inventory entry.

## Removal

Create a second PowerShell component using `Datto-Uninstall-Component.ps1`; attach `Uninstall.ps1` and `Logging.ps1` individually. Run as SYSTEM. Alternatively, from an elevated 64-bit Windows PowerShell console:

```powershell
.\Uninstall.ps1
```

Removal stops and unregisters the public tasks, removes their installed files and state, removes the owned logging rule, and marks the recorded UDF slot `Not Installed`. It does not restore or delete unrelated vendor backups.

## Pilot validation and troubleshooting

Check both scheduled tasks and `C:\ProgramData\RemoteSessionMonitor\monitor-error.log`. Confirm fresh state, UDF upload and the Windows software inventory entry. Test signed-in and signed-out sessions, user switching, multiple technicians, simultaneous remote tools, disconnects, monitor and agent restarts, logging-rule repair and uninstall. Check task startup and script access errors on affected systems.

Known limitations:

- First installation cannot reliably identify preexisting Splashtop sessions; Splashtop restart recovery and banner flashing are unresolved.
- Web Remote restart recovery is limited to the available log tail and validated process/session records. Unknown identities may remain generic.
- Splashtop disconnection matching depends on username conventions and may fail in some environments.
- The vendor logging configuration and event format may change. Logging reload behavior depends on the agent configuration.
- UDF values are eventually uploaded by Datto RMM, not instant. This is an informational indicator, not a security control or authoritative audit record.
- Local state includes technician names and session metadata and is readable by local users as required for the banner.
- The public adaptation has not been executed on Windows or validated against a live Datto tenant. Review and test before use.

## Versioning and contributions

Increment `ComponentVersion` in `Install.ps1` whenever a package file changes. Submit sanitized reproduction details only. Do not attach endpoint logs, state files, screenshots containing identities or tenant information.

## License

Released under the MIT License. See the `LICENSE` file in the GitHub repository.
