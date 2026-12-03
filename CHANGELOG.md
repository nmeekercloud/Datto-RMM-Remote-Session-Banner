# Changelog

## 1.0.3 — public beta

- Uses generic names, paths, task names, registry identifiers and logging marker.
- Added configurable UDF slot (default 21), persisted for monitoring and removal.
- Added a guard for an existing equivalent identity filter with a different ownership marker.
- Logging configuration is replaced atomically using a same-directory temporary backup file.
- Web Remote technician identity is correlated from log events by session GUID, and the UDF is republished periodically.
- Added public setup, removal, validation and privacy documentation.
- Docs: added illustrative banner images to README (no payload change).

Windows runtime validation is pending. Existing detection and UI limitations remain.
