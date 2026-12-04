# Changelog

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

Windows runtime validation is pending. Existing detection and UDF limitations remain.