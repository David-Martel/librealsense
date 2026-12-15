#!/usr/bin/env bash
set -Eeuo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QSFP_ROOT="$(cd "$TEST_DIR/.." && pwd)"
SCRIPT="$QSFP_ROOT/bin/spark_qsfp_cluster.sh"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

MOCK_BIN="$TMP_ROOT/bin"
ARTIFACT_ROOT="$TMP_ROOT/artifacts"
mkdir -p "$MOCK_BIN" "$ARTIFACT_ROOT/portable-test"

cat > "$MOCK_BIN/ssh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-G" ]]; then
  printf 'host %s\nhostname %s\nuser tester\n' "${2:-unknown}" "${2:-unknown}"
fi
exit 0
EOF

cat > "$MOCK_BIN/ip" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == "-o -4 addr show" ]]; then
  printf '7: enp1s0f0np0    inet 192.0.2.1/30 scope global enp1s0f0np0\n'
else
  printf 'enp1s0f0np0 UP 192.0.2.1/30\n'
fi
EOF

cat > "$MOCK_BIN/ping" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

cat > "$MOCK_BIN/timeout" <<'EOF'
#!/usr/bin/env bash
shift
"$@"
EOF

cat > "$MOCK_BIN/hostname" <<'EOF'
#!/usr/bin/env bash
printf 'spark-test\n'
EOF

chmod +x "$MOCK_BIN"/*

cat > "$ARTIFACT_ROOT/portable-test/verify-config.json" <<'EOF'
{
  "spark-test": {
    "expected_ips": {"enp1s0f0np0": "192.0.2.1/30"},
    "ping_targets": ["192.0.2.2"]
  }
}
EOF

run_portable() {
  PATH="$MOCK_BIN:$PATH" \
    SPARK_QSFP_ALIASES="spark-test peer-test" \
    SPARK_QSFP_NVSYNC="$TMP_ROOT/missing-nvsync" \
    SPARK_QSFP_ARTIFACT_ROOT="$ARTIFACT_ROOT" \
    SPARK_QSFP_RUN_ID="portable-test" \
    "$SCRIPT" "$@"
}

doctor_output="$(run_portable doctor)"
grep -Fq 'missing' <<< "$doctor_output"

verify_output="$(run_portable verify)"
grep -Fq 'running local IP+ping verification' <<< "$verify_output"
grep -Fq '"event": "expected_ip"' <<< "$verify_output"
grep -Fq '"result": "PASS"' <<< "$verify_output"

if run_portable preflight > "$TMP_ROOT/preflight.log" 2>&1; then
  echo 'preflight unexpectedly succeeded without nvsync' >&2
  exit 1
fi
grep -Fq 'missing executable nvsync helper' "$TMP_ROOT/preflight.log"

# The fabric IP base has no built-in default (a lab prefix must not ship in a
# public repository), so detect must refuse before it touches NVIDIA Sync.
if run_portable detect > "$TMP_ROOT/detect-no-base.log" 2>&1; then
  echo 'detect unexpectedly succeeded without an IP base' >&2
  exit 1
fi
grep -Fq 'IP base is required' "$TMP_ROOT/detect-no-base.log"

# Positive control: with a well-formed base, detect gets past that check and
# stops at the missing nvsync helper instead, so the refusal above is specific.
if SPARK_QSFP_IP_BASE=192.0 run_portable detect > "$TMP_ROOT/detect-base.log" 2>&1; then
  echo 'detect unexpectedly succeeded without nvsync' >&2
  exit 1
fi
if grep -Fq 'IP base is required' "$TMP_ROOT/detect-base.log"; then
  echo 'detect refused a supplied IP base' >&2
  exit 1
fi
grep -Fq 'missing executable nvsync helper' "$TMP_ROOT/detect-base.log"

# verify (which the systemd timer runs) falls back to snapshot-live when no saved
# verify-config.json exists. That fallback must refuse without an IP base too,
# instead of matching addresses against an empty prefix.
EMPTY_ROOT="$TMP_ROOT/empty-artifacts"
mkdir -p "$EMPTY_ROOT"
if PATH="$MOCK_BIN:$PATH" \
    SPARK_QSFP_ALIASES="spark-test peer-test" \
    SPARK_QSFP_NVSYNC="$TMP_ROOT/missing-nvsync" \
    SPARK_QSFP_ARTIFACT_ROOT="$EMPTY_ROOT" \
    SPARK_QSFP_RUN_ID="no-saved-config" \
    "$SCRIPT" verify > "$TMP_ROOT/verify-no-config.log" 2>&1; then
  echo 'verify unexpectedly succeeded with no saved config and no IP base' >&2
  exit 1
fi
grep -Fq 'IP base is required' "$TMP_ROOT/verify-no-config.log"

# A malformed base is refused too.
if SPARK_QSFP_IP_BASE=192.0.2 run_portable detect > "$TMP_ROOT/detect-bad.log" 2>&1; then
  echo 'detect unexpectedly accepted a malformed IP base' >&2
  exit 1
fi
grep -Fq 'IP base must be two octets' "$TMP_ROOT/detect-bad.log"

printf 'portable command regression checks passed\n'
