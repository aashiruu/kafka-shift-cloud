# Tradeoffs

## Stage 0: Guardrails and Pins
- Target: AWS `us-east-1`, monthly budget cap USD 30 with alerts at 50%, 80%, and 100%, tag `project=kafka-shift`.

## Stage 1: Integrity Verifier
- Pure Go slice/map verification in `internal/integrity` keeps unit tests deterministic and independent of Postgres, at the cost of wiring DB extraction in a later stage.

## Stage 2: Debezium JDBC Sink Dialect
- Setting dialect.name=PostgreSQL explicitly in sink-template.json resolved Hibernate dialect detection on Debezium 3.7.1.Final without building a custom image, at the cost of coupling the template to PostgreSQL.
