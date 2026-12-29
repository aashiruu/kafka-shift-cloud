
# kafka-shift

A small, side-by-side study of two ways to operate Kafka Connect: by hand on VMs (Docker Compose) and with GitOps on Kubernetes (Strimzi and Argo CD).

## Disclaimer

This is a personal learning project that uses synthetic data at small scale. It is inspired by Celestina Amadi's public Moniepoint Engineering post, [What running Kafka on VMs taught us about systems thinking](https://engineering.moniepoint.com/what-running-kafka-on-vms-taught-us-about-systems-thinking) (July 10, 2026). It makes no claim about how Moniepoint or any other company runs Kafka in production.

## Status

Work in progress. The numbers below are not yet a fair comparison.

- The GitOps side was measured on one AWS t3.large. The VM-style side was measured only on a 3.8 GiB laptop (WSL2) that was short of memory.
- The run logs from both sets were not kept, so the figures cannot be re-checked.
- Next: rerun both stacks on the same cloud instance with logs committed to `results/`, add a Git-commit track, and measure pipelines b and c during the worker rollout (O3).

## The question

When I change, restart, or recover a Kafka Connect pipeline, how do the steps, the time, and the impact on other pipelines compare between VM-style and GitOps operations? And what extra resources does GitOps use?

Think of it like editing a recipe card taped to a kitchen wall (VM) versus updating a shared binder that a cook periodically syncs (GitOps).

## Results so far

Do not compare the two tables directly. They come from different hosts and define "change time" differently.

### GitOps style: CLOUD (aws, us-east-1), one t3.large, N = 10 per operation

| Operation | What was timed | Median (min to max) | Runs OK |
| :--- | :--- | :--- | :--- |
| O1 config change, no restart | `kubectl patch` of the connector, then an Argo CD hard refresh | 1546 ms (1183 to 2187) | 10/10 |
| O2 add a pipeline | live patch | 913 ms (677 to 1872) | 10/10 |
| O3 worker rollout | manual rolling update of the Connect worker | 332207 ms (330071 to 334591) | 10/10 |
| O4 rollback | `kubectl patch` back, then a hard refresh | 1154 ms (941 to 1659) | 10/10 |

- "Runs OK" means the command succeeded. Source-versus-sink integrity was not recorded in committed logs for these runs.
- O1, O2 and O4 skip Git. They measure how fast the operator applies a change, not how long a Git commit takes to take effect.
- A second set on Dec 28 was interrupted at O3 run 4. In it, O2 runs 07 and 09 hit wait timeouts that a `|| true` had hidden. That set is not used above.
- Steps per operation have not been counted yet.

| Failure test | Result |
| :--- | :--- |
| F1 pod kill (N = 2) | Connector back to RUNNING after 67832 ms and 76796 ms. An earlier 2055 ms reading is excluded because the old pod was still terminating. |
| F2 direct REST change | The PUT to `/connectors/src-a/config` failed (curl exit 22) and `tombstones.on.delete` stayed `false`. This is not a measured Argo CD self-heal revert. |
| F3 invalid config | `tasksMax=-1` was rejected at Kubernetes admission, and `src-a` stayed Ready. |

### VM style: LOCAL COMPOSE (3.8 GiB WSL2 host), N = 10 per operation

| Operation | Runs OK | Median (min to max) | Notes |
| :--- | :--- | :--- | :--- |
| O1 config change | 5/10 | 1268 ms (474 to 15928) | 0 lost, 0 duplicates, 0 out of order |
| O2 add a pipeline | 0/10 | n/a | 10 timeouts, unverified |
| O3 worker upgrade and restart | 0/10 | n/a | 10 timeouts, unverified |
| O4 rollback | 5/10 | 12100 ms (9001 to 20670) | 0 lost, 0 duplicates, 0 out of order |

- The cause of the failures was not found. A harness problem or memory pressure on the host are both possible, so do not read this as "VM style is less reliable".
- Three clean end-to-end runs (7, 8, 9) across pipelines a, b and c matched source and sink: 2 rows each, 0 lost, 0 duplicates, 0 out of order.
- Source commit for the operations run: `96fb7ab`. No raw logs were kept.

## What I found so far

- The stock Strimzi Connect image has only the MirrorMaker 2 connectors. Debezium and the JDBC sink need a custom image, which adds a build step that the VM stack does not have.
- The local `kind` attempt failed on a 3.8 GiB host: Connect exited with code 137 (15 restarts), etcd timed out, and Argo CD images failed to pull. The same stack ran on the 7.6 GiB cloud host.
- The 1 to 2 second GitOps figures skip Git. With a normal commit, Argo CD polls about every 3 minutes by default, so commit-to-effective time is not measured yet.
- A worker rollout took about 332 s at the median. The Connect worker is shared, so the rollout affects every connector on it. The impact on pipelines b and c is not measured yet.
- A direct REST change and an invalid config were both stopped before they changed the running connector.

## Architecture

VM style: one Connect worker runs both connectors, and the operator changes it through the REST API.

```mermaid
flowchart LR
  OP[Operator] -->|REST PUT or POST| CONNECT[Connect worker]
  PG_SRC[(Postgres source)] -->|Debezium source connector| CONNECT
  CONNECT <-->|produce and consume| KAFKA[(Kafka KRaft)]
  CONNECT -->|JDBC sink connector| PG_SINK[(Postgres sink)]
```

GitOps style on k3s: Git is the source of truth, and the Strimzi operator drives Connect. Only the source side is drawn, because the cloud runs documented here exercised `src-a`.

```mermaid
flowchart LR
  GIT[Git main] --> ARGOCD[Argo CD]
  ARGOCD -->|apply manifests| K8S[Kubernetes API]
  K8S --> STRIMZI[Strimzi operator]
  STRIMZI -->|reconcile through Connect REST| CONNECT[KafkaConnect pod]
  PG_SRC[(Postgres source)] --> CONNECT
  CONNECT <-->|produce and consume| KAFKA[(Kafka KRaft)]
```

Connector change flow in GitOps:

```mermaid
sequenceDiagram
  participant Dev as Operator
  participant Git as Git repo
  participant Argo as Argo CD
  participant K8s as Kubernetes API
  participant Strimzi as Strimzi operator
  participant Connect as Connect pod
  Dev->>Git: Push connector change
  Argo->>Git: Poll (about 3 min) or hard refresh
  Argo->>K8s: Apply KafkaConnector
  K8s-->>Strimzi: Change event
  Strimzi->>Connect: Update connector over REST
```

The forced-refresh runs above skip the first two steps.

## How it works

- Workload and verifier: a Go generator inserts synthetic rows for pipelines a, b and c, and a Go verifier compares source and sink for loss, duplicates and ordering.
- VM style: Docker Compose with KRaft Kafka, the Connect REST API, and Postgres source and sink.
- GitOps style: Strimzi `KafkaConnect` and `KafkaConnector` manifests synced by Argo CD in a single `kafka-shift` namespace.
- Timing script: `scripts/measure-gitops.sh` splits a change into commit to Argo CD, Argo CD to operator, operator to sink, and total, with no `|| true` on the waits. It has been written and checked with shellcheck, but it has not produced any of the numbers above.

## Environment

- LOCAL COMPOSE: Docker Compose on a 3.8 GiB WSL2 laptop. Used for the VM-style baseline.
- LOCAL KIND: a local `kind` cluster, torn down after it ran out of memory. Not used for any result here.
- CLOUD (aws, us-east-1): one t3.large (7.6 GiB RAM, 0 B swap), k3s v1.37.4+k3s1, Strimzi 1.4.0 (Kafka 4.3.2), Argo CD v3.6.7, and the custom image `kafka-shift-connect:1.4.0-debezium-3.7.1`.

## Resource use and cost

Memory after O1 and O4 on the cloud host (7.6 GiB total, 3.6 GiB used, 3.7 GiB available, 0 B swap):

| Pod | Memory |
| :--- | :--- |
| kafka-shift-connect-connect-0 | 839 Mi |
| kafka-shift-dual-role-0 | 559 Mi |
| entity-operator | 369 Mi |
| strimzi-cluster-operator | 278 Mi |
| Argo CD (7 pods) | about 276 Mi |

The VM-style stack has not been measured on the same host, so there is no overhead comparison yet.

The December 2026 AWS estimate for the account was USD 1.35 (overview) or USD 1.28 (service breakdown): EC2 instances USD 1.15, VPC USD 0.07, other EC2 USD 0.05, Payment Cryptography USD 0.01. It covers everything billed that month, not only this project.

## Reproduce

1. Prerequisites: git, kubectl, jq, shellcheck, and the AWS CLI (for budget and orphan checks).
2. Pinned stack: Kafka 4.3.2 (KRaft), Strimzi 1.4.0, Debezium 3.7.1.Final, Argo CD v3.6.7.
3. Check the scripts: `shellcheck scripts/measure-gitops.sh` and `bash -n scripts/measure-gitops.sh`.
4. Measure GitOps with a cluster up: `OP=O1 MODE=default-polling RUNS=10 INSTANCE_ID=i-... ./scripts/measure-gitops.sh`.
5. Tear down and verify: run `./scripts/teardown-cloud.sh`, then `./scripts/orphan-check-cloud.sh` until it returns nothing.

## Limits

- Small scale and synthetic data only. There are no real-company or high-throughput claims.
- Single-node setup. There is no multi-node Kafka and no security hardening.
- One namespace and one shared Connect worker, not one namespace per pipeline. Blast-radius isolation is weaker than a per-pipeline layout.
- The VM and GitOps numbers come from different hosts, and no run logs were kept. The comparison stays open until both stacks are rerun on the same hardware, with logs in `results/` and the impact on pipelines b and c measured.

## Repository layout

- `docs/`: trade-offs, operations test log, and verification record
- `gitops/`: Kustomize overlays and Strimzi manifests
- `vm-compose/`: the Docker Compose baseline
- `cmd/`, `internal/integrity/`: Go generator and verifier
- `scripts/`: guardrails, teardown, orphan check and measurement scripts
- `results/`: run logs (JSONL), empty until the reruns
- `.github/workflows/`: CI (go vet, go test, yamllint, kubeconform, shellcheck)

## Docs and references

- [docs/tradeoffs.md](docs/tradeoffs.md)
- [docs/operations-testing.md](docs/operations-testing.md)
- [docs/verification.md](docs/verification.md)
- [Moniepoint Engineering post](https://engineering.moniepoint.com/what-running-kafka-on-vms-taught-us-about-systems-thinking)
- [Strimzi documentation](https://strimzi.io/docs/)
- [Argo CD documentation](https://argo-cd.readthedocs.io/)
- [Apache Kafka Connect documentation](https://kafka.apache.org/documentation/#connect)
- [Debezium documentation](https://debezium.io/documentation/)
