# Operations Testing

Pending Stage 3 and Stage 5 runs (`N >= 10` per operation, labeled `CLOUD (aws, us-east-1)`).
# VM Style Runbook (O1 to O4)

Target label: `CLOUD (aws, us-east-1)` via Docker Compose REST API (`http://localhost:8083`).

- **O1 (config change, no worker restart):** `curl -X PUT -H "Content-Type: application/json" --data @config.json http://localhost:8083/connectors/src-a/config`
- **O2 (add new pipeline):** `curl -X POST -H "Content-Type: application/json" --data @new-source.json http://localhost:8083/connectors`
- **O3 (upgrade connector plugin version):** Stop/replace plugin artifact on worker, restart `kafka-connect-vm`, verify `/connectors` status.
- **O4 (roll back bad change):** `curl -X PUT -H "Content-Type: application/json" --data @prev-config.json http://localhost:8083/connectors/src-a/config`
