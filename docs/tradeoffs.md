# Tradeoffs

## Stage 0: Guardrails and Pins
- Target: AWS `us-east-1`, monthly budget cap USD 30 with alerts at 50%, 80%, and 100%, tag `project=kafka-shift`.

## Stage 1: Integrity Verifier
- Pure Go slice/map verification in `internal/integrity` keeps unit tests deterministic and independent of Postgres, at the cost of wiring DB extraction in a later stage.

## Stage 2: Debezium JDBC Sink Dialect
- Setting dialect.name=PostgreSQL explicitly in sink-template.json resolved Hibernate dialect detection on Debezium 3.7.1.Final without building a custom image, at the cost of coupling the template to PostgreSQL.

## Stage 4: GitOps Strimzi and Argo CD Scaffold
- Declarative Kafka, KafkaConnect, KafkaConnector, and Argo CD Application manifests move O1-O4 changes into Git commits and self-healing reconciliation, at the cost of controller sync lag and CRD compatibility checks.

## Stage 4: CI Schema Validation Without Vendored CRDs
- Skipping Strimzi and Argo CD CRD kinds in kubeconform keeps CI green without vendoring external schemas, at the cost of not catching CRD-specific field typos until cluster apply.
