# Verification

## Stage 0: Tooling and Guardrails
- Pending `make versions` and CI verification.

## Stage 1: Generator and Verifier
- Local Go toolchain is `go1.22.2` (`go.mod` pinned to `1.22`).
- `make check` passed `go vet ./...` and all 4 tests in `internal/integrity` (`0.009s`).
- Dry-run generator (`-pipeline a -rate 20 -count 5 -dry-run`) and verifier (2/2 matching events, clean JSON output) both passed.

## Stage 2: VM-Style Baseline (LOCAL COMPOSE)
- Pulled quay.io/debezium/connect:3.7.1.Final (755 MB, ~2916s) and started kafka-kraft, pg-source, pg-sink, and kafka-connect-vm.
- Added dialect.name=PostgreSQL to vm-compose/connectors/sink-template.json after initial JdbcSinkConnector tasks failed Hibernate dialect detection.
- Restarted pg-sink after its initial shutdown exit (1) and verified all six connectors (src-a/b/c, snk-a/b/c) and tasks in RUNNING state.
- Ran 3 end-to-end integrity checks (runs 7, 8, 9) across pipelines a, b, and c: SourceCount=2, SinkCount=2, Lost=null, Duplicates=null, OutOfOrderKey=null.

## Stage 4: GitOps Manifests Scaffolded (PENDING CLUSTER APPLY)
- Added Strimzi base/pipeline manifests and Argo CD Application under gitops/ plus kubeconform CI validation (skipping CRD kinds until schemas are vendored).

## Stage 4: CI Kubeconform and YAML Lint Fix (LOCAL COMPOSE + GitHub Actions)
- Installed kubeconform in /usr/local/bin/kubeconform on the local host and verified kubeconform -strict -skip Kafka,KafkaConnect,KafkaConnector,Application gitops/ exited 0.
- Updated .github/workflows/ci.yml to install kubeconform on the runner, wrap the manifest check line to satisfy yamllint line-length, and confirmed the CI workflow passed.

## Stage 5: Operator Probe Timeout and Strimzi v1 Schema Migration (kind-kafka-shift)
- Identified liveness probe timeout (1s) causing CrashLoopBackOff restarts on strimzi-cluster-operator.
- Migrated kafka-kraft.yaml (with KafkaNodePool dual-role) and kafka-connect.yaml (camelCase storage topics) to kafka.strimzi.io/v1.

## Stage 5: KafkaConnect Ready on kind-kafka-shift
- Recreating KafkaConnect with quay.io/strimzi/kafka:1.4.0-kafka-4.3.2 cleared the stale StrimziPodSet image after operator reconciliation.
- Verified kafka-shift-connect-connect-0 at 1/1 Ready (0 restarts) and KafkaConnect status Ready (generation 1, observedGeneration 1).

## Stage 5: LOCAL KIND Teardown After Resource Exhaustion
- Deleted kind-kafka-shift cluster after Connect hit exitCode 137 (15 restarts), etcdserver timed out, and Argo CD dex-server/redis hit ImagePullBackOff on a 3.8GiB WSL2 host.
- Verified docker ps -a is empty and available memory returned to 3.1Gi before moving to CLOUD (aws, us-east-1).

## Stage 5: CLOUD (aws, us-east-1) GitOps & Live CDC Smoke Test
- Host: 1 x t3.large (<terminated-instance>, 7.6 GiB RAM, 0B swap), k3s v1.37.4+k3s1, Strimzi 1.4.0 (Kafka 4.3.2), Argo CD v3.6.7, custom image localhost/kafka-shift-connect:1.4.0-debezium-3.7.1.
- GitOps sync: pushed commit ba0b4c2 adding strimzi.io/cluster: kafka-shift-connect and pg-source credentials to gitops/overlays/pipelines/connectors-abc.yaml; kafka-shift-gitops synced and src-a reached Ready with connector and task 0 RUNNING.
- CDC proof: shift.public.events_a emitted cloud-smoke-1 (snapshot=first, op=r), cloud-smoke-2 (snapshot=last, op=r), and cloud-smoke-3 (snapshot=false, op=c, txId=749, lsn=26832880).

## Stage 8: CLOUD (aws, us-east-1) Teardown & Billing Proof
- Instance <terminated-instance> state: terminated; volume <terminated-volume> detached/cleaned with instance; orphan-check-cloud.sh returned empty.
- Security group <redacted-sg> deleted (Return: true).
- December 2026 AWS Cost Explorer estimate (UTC): $1.35 total overview, $1.28 service breakdown (EC2-Instances $1.15, VPC $0.07, EC2-Other $0.05, Payment Cryptography $0.01).

## Log Retention Note (CLOUD (aws, us-east-1))
- Earlier /tmp/stage5-*.jsonl artifacts resided on the terminated EC2 host and were not copied to this repository before teardown. Treat those prior runs as unverified in Git until new JSONL files are written to results/.
