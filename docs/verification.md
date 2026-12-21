# Verification

## Stage 0: Tooling and Guardrails
- Pending `make versions` and CI verification.

## Stage 1: Generator and Verifier
- Local Go toolchain is `go1.22.2` (`go.mod` pinned to `1.22`).
- `make check` passed `go vet ./...` and all 4 tests in `internal/integrity` (`0.009s`).
- Dry-run generator (`-pipeline a -rate 20 -count 5 -dry-run`) and verifier (2/2 matching events, clean JSON output) both passed.
