#!/usr/bin/env bash
set -euo pipefail

# Strict GitOps measurement harness for kafka-shift.
# Fails loudly on wait timeouts or connector errors (no || true masking).
# Writes JSONL rows to results/ so artifacts stay in Git across teardowns.

REPO_DIR="${REPO_DIR:-$(pwd)}"
RESULTS_DIR="${RESULTS_DIR:-${REPO_DIR}/results}"
NAMESPACE="${NAMESPACE:-kafka-shift}"
ARGOCD_NS="${ARGOCD_NS:-argocd}"
ARGOCD_APP="${ARGOCD_APP:-kafka-shift-gitops}"
CONNECT_NAME="${CONNECT_NAME:-kafka-shift-connect}"
CONNECT_POD="${CONNECT_POD:-kafka-shift-connect-connect-0}"
BROKER_POD="${BROKER_POD:-kafka-shift-dual-role-0}"
PG_DEPLOY="${PG_DEPLOY:-deploy/pg-source}"
PG_USER="${PG_USER:-dbz_user}"
PG_DB="${PG_DB:-source_db}"
CONNECTOR_FILE="${CONNECTOR_FILE:-gitops/overlays/pipelines/connectors-abc.yaml}"

MODE="${MODE:-default-polling}"        # default-polling | forced-refresh
OP="${OP:-O1}"                         # O1 | O3 | O4
RUNS="${RUNS:-10}"
POLL_TIMEOUT_S="${POLL_TIMEOUT_S:-420}"
READY_TIMEOUT_S="${READY_TIMEOUT_S:-240}"
AWS_REGION="${AWS_REGION:-us-east-1}"
INSTANCE_ID="${INSTANCE_ID:-}"
SKIP_AWS_METRICS="${SKIP_AWS_METRICS:-0}"
ENV_LABEL="${ENV_LABEL:-CLOUD (aws, ${AWS_REGION})}"

usage() {
  echo "Usage: OP=O1|O3|O4 MODE=default-polling|forced-refresh RUNS=10 INSTANCE_ID=i-... $0" >&2
  exit 2
}

now_ms() { date +%s%3N; }
now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "missing required command: $1" >&2; exit 1; }
}

require_cmd git
require_cmd kubectl
require_cmd jq

case "$OP" in
  O1|O3|O4) ;;
  *) usage ;;
esac

case "$MODE" in
  default-polling|forced-refresh) ;;
  *) usage ;;
esac

if [ "$SKIP_AWS_METRICS" != "1" ]; then
  require_cmd aws
  [ -n "$INSTANCE_ID" ] || { echo "INSTANCE_ID is required unless SKIP_AWS_METRICS=1" >&2; exit 2; }
fi

mkdir -p "$RESULTS_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="${RESULTS_DIR}/gitops-${OP}-${MODE}-${STAMP}.jsonl"

cpu_credit_metric() {
  local metric_name="$1"
  if [ "$SKIP_AWS_METRICS" = "1" ]; then
    printf 'null'
    return 0
  fi
  local start_iso end_iso val
  start_iso="$(date -u -d '15 minutes ago' +%Y-%m-%dT%H:%M:%SZ)"
  end_iso="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  val="$(aws cloudwatch get-metric-statistics \
    --region "$AWS_REGION" \
    --namespace AWS/EC2 \
    --metric-name "$metric_name" \
    --dimensions "Name=InstanceId,Value=${INSTANCE_ID}" \
    --start-time "$start_iso" \
    --end-time "$end_iso" \
    --period 300 \
    --statistics Average \
    --query 'Datapoints | sort_by(@, &Timestamp) | [-1].Average' \
    --output text 2>/dev/null || true)"
  if [ -z "$val" ] || [ "$val" = "None" ]; then
    printf 'null'
  else
    printf '%s' "$val"
  fi
}

assert_connector_running() {
  local name="$1"
  local raw state tasks_ok
  raw="$(kubectl exec -n "$NAMESPACE" "$CONNECT_POD" -- curl -sf "http://localhost:8083/connectors/${name}/status")"
  state="$(printf '%s' "$raw" | jq -r '.connector.state')"
  tasks_ok="$(printf '%s' "$raw" | jq -e '[.tasks[] | select(.state == "RUNNING")] | length == (.tasks | length) and (.tasks | length) > 0')"
  [ "$state" = "RUNNING" ] && [ "$tasks_ok" = "true" ]
}

topic_message_count() {
  local topic="$1"
  kubectl exec -n "$NAMESPACE" "$BROKER_POD" -- \
    /opt/kafka/bin/kafka-run-class.sh kafka.tools.GetOffsetShell \
      --broker-list localhost:9092 \
      --topic "$topic" 2>/dev/null | awk -F: '{sum += $3} END {print sum+0}'
}

insert_probe() {
  local table="$1"
  local tag="$2"
  kubectl exec -n "$NAMESPACE" "$PG_DEPLOY" -- \
    psql -v ON_ERROR_STOP=1 -q -U "$PG_USER" -d "$PG_DB" \
    -c "INSERT INTO public.${table} (payload) VALUES ('${tag}');"
}

mutate_connector_file() {
  local desired="$1"
  python3 - "$CONNECTOR_FILE" "$desired" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
desired = sys.argv[2]
text = path.read_text()
if "tombstones.on.delete:" in text:
    updated = re.sub(r'tombstones\.on\.delete:\s*"?(true|false)"?', f'tombstones.on.delete: "{desired}"', text)
else:
    updated = text.rstrip() + f'\n    tombstones.on.delete: "{desired}"\n'
path.write_text(updated)
PY
}

wait_for_argocd_rev() {
  local target_rev="$1"
  local deadline=$((SECONDS + POLL_TIMEOUT_S))
  while [ "$SECONDS" -lt "$deadline" ]; do
    local sync_status rev
    sync_status="$(kubectl get application "$ARGOCD_APP" -n "$ARGOCD_NS" -o jsonpath='{.status.sync.status}')"
    rev="$(kubectl get application "$ARGOCD_APP" -n "$ARGOCD_NS" -o jsonpath='{.status.sync.revision}')"
    if [ "$rev" = "$target_rev" ] && [ "$sync_status" = "Synced" ]; then
      return 0
    fi
    sleep 5
  done
  echo "timed out waiting for Argo CD app ${ARGOCD_APP} to sync ${target_rev}" >&2
  return 1
}

wait_for_new_connect_pod() {
  local old_uid="$1"
  local deadline=$((SECONDS + READY_TIMEOUT_S))
  while [ "$SECONDS" -lt "$deadline" ]; do
    local uid ready
    uid="$(kubectl get pod "$CONNECT_POD" -n "$NAMESPACE" -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
    ready="$(kubectl get pod "$CONNECT_POD" -n "$NAMESPACE" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
    if [ -n "$uid" ] && [ "$uid" != "$old_uid" ] && [ "$ready" = "True" ]; then
      return 0
    fi
    sleep 2
  done
  echo "timed out waiting for replacement Connect pod (old uid=${old_uid})" >&2
  return 1
}

cd "$REPO_DIR"

for i in $(seq 1 "$RUNS"); do
  run_id="gitops-${OP}-${MODE}-${STAMP}-$(printf '%02d' "$i")"
  ts="$(now_iso)"
  t0="$(now_ms)"
  credit_before="$(cpu_credit_metric CPUCreditBalance)"
  surplus_before="$(cpu_credit_metric CPUSurplusCreditBalance)"

  phase="init"
  rc=0
  t_argocd="$t0"
  t_operator="$t0"
  t_sink="$t0"
  commit_sha=""
  b_before=0 b_after=0 c_before=0 c_after=0
  b_state="SKIP" c_state="SKIP"
  state_file="$(mktemp)"
  record_kv() { printf '%s=%s\n' "$1" "$2" >> "$state_file"; }

  set +e
  (
    set -euo pipefail
    phase="git-commit"; record_kv phase "$phase"
    case "$OP" in
      O1) desired="true" ;;
      O4) desired="false" ;;
      O3) desired="false" ;;
    esac
    if [ "$OP" = "O1" ] || [ "$OP" = "O4" ]; then
      mutate_connector_file "$desired"
      git add "$CONNECTOR_FILE"
      git commit -m "perf(${OP,,}): set tombstones.on.delete=${desired} [${run_id}]"
      git push origin main
      commit_sha="$(git rev-parse HEAD)"; record_kv commit_sha "$commit_sha"
    else
      commit_sha="$(git rev-parse HEAD)"
      b_before="$(topic_message_count shift.public.events_b)"; record_kv b_before "$b_before"
      c_before="$(topic_message_count shift.public.events_c)"; record_kv c_before "$c_before"
      insert_probe "events_b" "${run_id}-b-before"
      insert_probe "events_c" "${run_id}-c-before"
      old_uid="$(kubectl get pod "$CONNECT_POD" -n "$NAMESPACE" -o jsonpath='{.metadata.uid}')"
      kubectl annotate kafkaconnect "$CONNECT_NAME" -n "$NAMESPACE" \
        "strimzi.io/manual-rolling-update=true" --overwrite
    fi

    if [ "$MODE" = "forced-refresh" ]; then
      phase="argocd-forced-refresh"
      kubectl annotate application "$ARGOCD_APP" -n "$ARGOCD_NS" \
        "argocd.argoproj.io/refresh=hard" --overwrite
    else
      phase="argocd-polling"
    fi

    if [ "$OP" = "O1" ] || [ "$OP" = "O4" ]; then
      wait_for_argocd_rev "$commit_sha"
    fi
    t_argocd="$(now_ms)"; record_kv t_argocd "$t_argocd"

    phase="operator-reconcile"
    if [ "$OP" = "O3" ]; then
      wait_for_new_connect_pod "$old_uid"
      kubectl wait --for=condition=Ready "kafkaconnect/${CONNECT_NAME}" -n "$NAMESPACE" --timeout="${READY_TIMEOUT_S}s"
      kubectl wait --for=condition=Ready kafkaconnector/src-a -n "$NAMESPACE" --timeout="${READY_TIMEOUT_S}s"
    else
      kubectl wait --for=condition=Ready kafkaconnector/src-a -n "$NAMESPACE" --timeout="${READY_TIMEOUT_S}s"
    fi
    t_operator="$(now_ms)"; record_kv t_operator "$t_operator"

    phase="sink-probe"
    insert_probe "events_a" "${run_id}-a-probe"
    assert_connector_running "src-a"

    if [ "$OP" = "O3" ]; then
      insert_probe "events_b" "${run_id}-b-after"
      insert_probe "events_c" "${run_id}-c-after"
      b_state="$(kubectl exec -n "$NAMESPACE" "$CONNECT_POD" -- curl -sf http://localhost:8083/connectors/src-b/status | jq -r '.connector.state')"; record_kv b_state "$b_state"
      c_state="$(kubectl exec -n "$NAMESPACE" "$CONNECT_POD" -- curl -sf http://localhost:8083/connectors/src-c/status | jq -r '.connector.state')"; record_kv c_state "$c_state"
      [ "$b_state" = "RUNNING" ]
      [ "$c_state" = "RUNNING" ]
      b_after="$(topic_message_count shift.public.events_b)"; record_kv b_after "$b_after"
      c_after="$(topic_message_count shift.public.events_c)"; record_kv c_after "$c_after"
    fi
    t_sink="$(now_ms)"; record_kv t_sink "$t_sink"
  )
  rc=$?
  set -e

  while IFS='=' read -r k v; do
    case "$k" in
      phase) phase="$v" ;;
      commit_sha) commit_sha="$v" ;;
      t_argocd) t_argocd="$v" ;;
      t_operator) t_operator="$v" ;;
      t_sink) t_sink="$v" ;;
      b_state) b_state="$v" ;;
      c_state) c_state="$v" ;;
      b_before) b_before="$v" ;;
      b_after) b_after="$v" ;;
      c_before) c_before="$v" ;;
      c_after) c_after="$v" ;;
    esac
  done < "$state_file"
  rm -f "$state_file"

  t_end="$(now_ms)"
  credit_after="$(cpu_credit_metric CPUCreditBalance)"
  surplus_after="$(cpu_credit_metric CPUSurplusCreditBalance)"

  status="pass"
  if [ "$rc" -ne 0 ]; then
    status="fail"
  fi

  jq -nc \
    --arg run_id "$run_id" \
    --arg ts "$ts" \
    --arg env "$ENV_LABEL" \
    --arg op "$OP" \
    --arg mode "$MODE" \
    --arg status "$status" \
    --arg phase "$phase" \
    --arg commit_sha "$commit_sha" \
    --argjson rc "$rc" \
    --argjson commit_to_argocd_ms "$((t_argocd - t0))" \
    --argjson argocd_to_operator_ms "$((t_operator - t_argocd))" \
    --argjson operator_to_sink_ms "$((t_sink - t_operator))" \
    --argjson total_ms "$((t_end - t0))" \
    --argjson cpu_credit_before "$credit_before" \
    --argjson cpu_credit_after "$credit_after" \
    --argjson cpu_surplus_before "$surplus_before" \
    --argjson cpu_surplus_after "$surplus_after" \
    --arg b_state "$b_state" \
    --arg c_state "$c_state" \
    --argjson b_offsets_before "$b_before" \
    --argjson b_offsets_after "$b_after" \
    --argjson c_offsets_before "$c_before" \
    --argjson c_offsets_after "$c_after" \
    '{
      run_id: $run_id, ts: $ts, env: $env, op: $op, mode: $mode,
      status: $status, failed_phase: (if $status == "fail" then $phase else null end),
      rc: $rc, commit_sha: $commit_sha,
      timings_ms: {
        commit_to_argocd: $commit_to_argocd_ms,
        argocd_to_operator: $argocd_to_operator_ms,
        operator_to_sink: $operator_to_sink_ms,
        total: $total_ms
      },
      ec2_credits: {
        balance_before: $cpu_credit_before, balance_after: $cpu_credit_after,
        surplus_before: $cpu_surplus_before, surplus_after: $cpu_surplus_after
      },
      untouched_pipelines: {
        b: {state: $b_state, offsets_before: $b_offsets_before, offsets_after: $b_offsets_after},
        c: {state: $c_state, offsets_before: $c_offsets_before, offsets_after: $c_offsets_after}
      }
    }' >> "$OUT_FILE"

  echo "[${run_id}] status=${status} phase=${phase} total_ms=$((t_end - t0))"
  if [ "$rc" -ne 0 ]; then
    exit "$rc"
  fi
done
