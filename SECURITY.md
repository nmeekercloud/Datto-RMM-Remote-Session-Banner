# Security and privacy

Report suspected security issues privately to the repository maintainer (for example, through GitHub private vulnerability reporting if enabled). Do not submit raw agent logs, state files, technician names, session GUIDs, tenant identifiers or credentials in public issues.

The monitor runs as SYSTEM and modifies a selective vendor logging rule. Review the scripts and permissions, verify the UDF slot is unused, and obtain appropriate authorization before deployment. DEBUG events may include data beyond the technician name. Follow applicable data handling and retention policies.

The banner is informational and must not be relied on for access control, consent enforcement or complete session auditing. This beta has no guarantee of support or compatibility with future agent versions.
