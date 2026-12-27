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

## Stage 5: Strimzi Connect Image vs Debezium Plugins
- Using quay.io/strimzi/kafka:1.4.0-kafka-4.3.2 satisfies Strimzi KafkaConnect startup on kind-kafka-shift, at the cost of missing Debezium and JDBC connector jars unless packaged into a custom image.

## Stage 5: AWS Instance Cap (CLOUD, aws, us-east-1)
- Capped at 1 x t3.large (2 vCPU, 8 GiB RAM, 40 GiB gp3, instance i-0a3dc8e25ab8a6439, vpc-0e27bebf92b135168, sg-0962129c2d69babda) tagged project=kafka-shift under the USD 30 monthly budget with alerts at 50%, 80%, and 100% to hashokiki@gmail.com.
- Explicit JVM heap limits stay enabled so Strimzi, KRaft Kafka, Connect, and Argo CD fit within 8 GiB RAM without heavy swap.

## Stage 4/5: Single Namespace & Shared Connect on CLOUD (aws, us-east-1)
- Kept src-a in kafka-shift with the shared kafka-shift-connect worker instead of one namespace per pipeline to stay inside 7.6 GiB RAM on 1 x t3.large and avoid extra broker/JVM duplication.
- Trade-off: weaker blast-radius isolation than per-pipeline namespaces, accepted here as a documented scope constraint.
