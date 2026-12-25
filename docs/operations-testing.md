# Operations Testing

Pending Stage 3 and Stage 5 runs (`N >= 10` per operation, labeled `CLOUD (aws, us-east-1)`).
# VM Style Runbook (O1 to O4)

Target label: `CLOUD (aws, us-east-1)` via Docker Compose REST API (`http://localhost:8083`).

- **O1 (config change, no worker restart):** `curl -X PUT -H "Content-Type: application/json" --data @config.json http://localhost:8083/connectors/src-a/config`
- **O2 (add new pipeline):** `curl -X POST -H "Content-Type: application/json" --data @new-source.json http://localhost:8083/connectors`
- **O3 (upgrade connector plugin version):** Stop/replace plugin artifact on worker, restart `kafka-connect-vm`, verify `/connectors` status.
- **O4 (roll back bad change):** `curl -X PUT -H "Content-Type: application/json" --data @prev-config.json http://localhost:8083/connectors/src-a/config`

## Stage 3: VM-Style O1-O4 Measurements (LOCAL COMPOSE, N=10 each)
| Op | Runs OK | Fails | Min (ms) | Median (ms) | Max (ms) | Integrity |
|---|---:|---:|---:|---:|---:|---|
| O1 | 5/10 | 5 | 474 | 1268 | 15928 | 0 lost, 0 dup, 0 ooo |
| O2 | 0/10 | 10 | n/a | n/a | n/a | timeout/unverified |
| O3 | 0/10 | 10 | n/a | n/a | n/a | timeout/unverified |
| O4 | 5/10 | 5 | 9001 | 12100 | 20670 | 0 lost, 0 dup, 0 ooo |

### Stage 3 Audit Gaps (LOCAL COMPOSE, N=10 each)
- Source commit: 96fb7ab (2026-12-21); no raw run-ID log files, CSVs, or JSONL artifacts exist in the repository.
- Run IDs: not retained locally; per-run IDs remain missing for O1 through O4.
- Step counts: pending exact command count verification against the vm-compose runbook (O1 REST PUT, O2 REST POST, O3 plugin swap and worker restart, O4 REST PUT rollback).
- Untouched pipeline impact (max lag, lost, dup): not captured per run.
- Failures: O1 (5/10 failed), O4 (5/10 failed), O2 (10/10 timeout), O3 (10/10 timeout); failure logs were not preserved on disk.
