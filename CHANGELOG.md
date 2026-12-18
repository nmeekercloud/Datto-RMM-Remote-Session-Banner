# Changelog

## 1.0.7 — public beta

- Web Remote 2.0: sessions are detected from the LibWebRTC streaming event, and the technician name now resolves correctly instead of showing only "Web Remote technician".
- Identity: names are read from structured ConnectionRequest log records and matched to the session GUID. Plain and wrapped GUIDs are both accepted; a malformed or mismatched ID rejects the identity.
- Identity: a single initial menu request within 120 seconds can supply a provisional name (marked Provisional in state.json). Multiple candidates, missing evidence or expired requests fall back to "Web Remote technician". Set `$identityWindowSeconds` to 0 in Monitor.ps1 to disable inference.
- Install and Monitor: active-session deferral and startup recovery now recognise both `--web-remote` and `--video` RMM.WebRemote processes.
- Monitor: clipboard and DataChannel log lines are ignored; recovery re-reads the last 10,000 log lines.
- Version 1.0.6 was an interim build that was never published. Upgrade directly from 1.0.5.
- Replace Install.ps1 and Monitor.ps1 in the install component. Logging.ps1, Banner.ps1, LaunchBanner.vbs, the wrappers and the uninstall component are unchanged.
- Not validated against a live Datto tenant. Provisional names must not be used for auditing.

## 1.0.5 — public beta

- Web Remote: resolves the active Datto agent directory from the running AEMAgent process (falling back to RMM.WebRemote), so alternate roots such as CentraStage_a are supported. Stale directories are not selected by existence alone.
- Monitor: rechecks the agent directory every 60 seconds, switches Web Remote log paths with fresh offsets and bounded active-session recovery, and keeps the last known path during a temporary process absence.
- Logging: a missing Web Remote logging configuration now produces an install warning instead of a failure; the monitor retries every 60 seconds. Invalid or conflicting configurations are still errors.
- Uninstall: searches standard and alternate CentraStage roots for the exact owned logging rule (Logging.ps1 change; Uninstall.ps1 is unchanged).
- Replace Install.ps1, Monitor.ps1 and Logging.ps1 in the install component, and Logging.ps1 in the uninstall component.
- Docs: README updated for 1.0.5.

## 1.0.4 — public beta

- Install: startup verification now waits up to 20 minutes (polling every 5 seconds) for the monitor process and an advancing state heartbeat, instead of a single check after 8 seconds. This reduces false failure alerts on slow or busy endpoints.
- Install: one extra start request if the monitor task stays Ready without a new run; fails if it stops and does not recover.
- Install: timeout output includes the last task state and the tail of monitor-error.log.
- Datto component timeout must be raised to 1800 seconds (script verification limit is 1200 seconds).

## 1.0.3 — public beta

- Uses generic names, paths, task names, registry identifiers and logging marker.
- Added configurable UDF slot (default 21), persisted for monitoring and removal.
- Added a guard for an existing equivalent identity filter with a different ownership marker.
- Logging configuration is replaced atomically using a same-directory temporary backup file.
- Web Remote technician identity is correlated from log events by session GUID, and the UDF is republished periodically.
- Added public setup, removal, validation and privacy documentation.
- Docs: added illustrative banner images to README (no payload change).
