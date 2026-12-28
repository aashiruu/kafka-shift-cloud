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

### Stage 5 Forced-Refresh Runs (CLOUD (aws, us-east-1), N=10 each)
- Artifact: /tmp/stage5-o1-o4-20261227T112501Z.jsonl (run IDs cloud-O1-forced-refresh-01..10, cloud-O4-forced-refresh-01..10).
- Note: Measured via kubectl patch + argocd.argoproj.io/refresh=hard (not Git-commit default polling; selfHeal: true remained enabled).
- O1 (tombstones.on.delete toggle): 10/10 OK, 1183 / 1546 / 2187 ms (min/median/max).
- O4 (rollback to false): 10/10 OK, 941 / 1154 / 1659 ms (min/median/max).

### Stage 7 Resource Snapshot (CLOUD (aws, us-east-1), post-O1/O4)
- Host: 7.6 Gi total, 3.6 Gi used, 3.7 Gi available, 0B swap.
- kafka-shift pods: connect-0 839Mi, dual-role-0 559Mi, entity-operator 369Mi, strimzi-cluster-operator 278Mi, pg-source 31Mi.
- argocd pods: ~276Mi total across 7 pods (application-controller 116Mi, dex-server 70Mi, repo-server 46Mi, server 25Mi, notifications 22Mi, applicationset 21Mi, redis 6Mi).

### Stage 6 Failure & Drift Verification (CLOUD (aws, us-east-1))
- F1 (pod delete): replacement pod kafka-shift-connect-connect-0 (10.42.0.22) reached Ready with src-a connector and task 0 RUNNING. Prior 2055 ms reading is excluded as a valid recovery time due to the terminating-pod race (exit 137).
- F2 (REST drift): direct PUT to /connectors/src-a/config failed with exit code 22; tombstones.on.delete remained false before and after refresh. Contained at the Connect/Strimzi API boundary; not a measured Argo CD selfHeal revert.
- F3 (invalid config): rejected at Kubernetes API admission (tasksMax=-1 below minimum 1); src-a remained Ready.

### Stage 5 O2/O3 and F1 Runs (CLOUD (aws, us-east-1))
- Primary N=10 set: /tmp/stage5-o2-o3-f1-20261227T114242Z.jsonl
  - F1 (cloud-F1-clean-01): 67832 ms, state=RUNNING.
  - O2 (10 runs, live-patch track): 10/10 rc=0, min 677 ms, median 913 ms, max 1872 ms.
  - O3 (10 runs, manual rolling update): 10/10 rc=0, min 330071 ms, median 332207 ms, max 334591 ms.
- Secondary set (interrupted at O3-04): /tmp/stage5-o2-o3-f1-20261228T140137Z.jsonl
  - F1 (cloud-F1-clean-01): 76796 ms, state=RUNNING.
  - O2 (10 runs): min 806 ms, median 1275 ms, max 120636 ms (runs 07 and 09 hit wait timeouts masked by || true).
  - O3 (4 runs before interrupt): min 328674 ms, median 331355 ms, max 376246 ms.

### Stage 7 Billed Cost (CLOUD (aws, us-east-1), December 2026)
- Estimated total: USD 1.35 overview / USD 1.28 service breakdown (EC2-Instances USD 1.15, VPC USD 0.07, EC2-Other USD 0.05, Payment Cryptography USD 0.01).
