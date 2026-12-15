#!/usr/bin/env bash
# Regression checks for the TensorRT dry-run guard in install_deps.sh (DGX-Spark#10).
#
# The guard decides whether `apt-get install -y tensorrt-dev tensorrt-libs
# libnvinfer-bin` may run on a GB10 host whose NVIDIA driver and CUDA 13 baseline
# must not move. It runs the real script against mocked sudo/apt-get/chown, so no
# GB10 host, no root and no package transaction is needed. The discriminator is
# the apt-get call log: fail-closed means the real TensorRT install is never
# invoked, whatever the exit status.
#
# Cases that fail against the old pipeline guard
#   `if apt-get -s ... | tee LOG | grep -Eq PATTERN; then skip; else install; fi`:
#   - the simulation fails: the pipeline is nonzero under pipefail, so it installed;
#     its log must also hold apt's E: line, which goes to stderr;
#   - a long simulation matches early: grep -q exits, tee dies of SIGPIPE, the
#     pipeline is nonzero, so it installed despite the match, and the log was cut.
# Cases a captured-output guard can still get wrong (review of librealsense #40):
#   - grep itself fails (exit 2): `if grep ...` reads that as "no match" and
#     installs despite a matching simulation;
#   - the simulation succeeds but says nothing about the packages: with no
#     positive evidence the install must not be admitted.
# Controls that pass against every version, so the guard cannot pass by refusing
# everything or by skipping everything: a clean simulation and an
# already-installed one both install, and a short matching simulation skips.
#
# Usage: test_install_deps_tensorrt_guard.sh [scripts-dir]
set -Eeuo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(cd "${1:-$TEST_DIR/../scripts}" && pwd)"
INSTALLER="$SCRIPTS_DIR/install_deps.sh"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

MOCK_BIN="$TMP_ROOT/bin"
mkdir -p "$MOCK_BIN"

# `sudo VAR=value cmd` must work as it does for real sudo, hence env.
cat > "$MOCK_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
exec env "$@"
EOF

# ensure_dirs chowns GB10_ROOT to "$USER:$USER", a group a CI runner may not have.
cat > "$MOCK_BIN/chown" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

# Every apt-get call is recorded. Only the simulation (-s) varies by case.
cat > "$MOCK_BIN/apt-get" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$APT_CALL_LOG"
if [[ " $* " == *" -s "* ]]; then
  case "${MOCK_APT_SIM:?}" in
    fail)
      # As real apt-get: progress on stdout, the error on stderr.
      printf 'Reading package lists...\n'
      printf 'E: Unable to locate package tensorrt-dev\n' >&2
      exit 100
      ;;
    empty)
      exit 0
      ;;
    already-newest)
      printf 'tensorrt-dev is already the newest version (11.2.1.2-1+cuda13.3).\n'
      printf 'tensorrt-libs is already the newest version (11.2.1.2-1+cuda13.3).\n'
      printf 'libnvinfer-bin is already the newest version (11.2.1.2-1+cuda13.3).\n'
      printf '0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.\n'
      exit 0
      ;;
    long-match)
      # A match first, then far more than a pipe buffer: grep -q stops reading
      # after the first line, so a tee between them is killed by SIGPIPE.
      printf 'Remv nvidia-driver-580 [580.95.05-0ubuntu1]\n'
      yes 'Inst libfiller-padding (1.0-1 Ubuntu:24.04/noble [arm64])' | head -n 50000
      exit 0
      ;;
    short-match)
      printf 'Remv nvidia-driver-580 [580.95.05-0ubuntu1]\n'
      exit 0
      ;;
    clean)
      printf 'Inst tensorrt-libs (11.2.1.2-1+cuda13.3 cuda [arm64])\n'
      printf 'Inst tensorrt-dev (11.2.1.2-1+cuda13.3 cuda [arm64])\n'
      printf 'Inst libnvinfer-bin (11.2.1.2-1+cuda13.3 cuda [arm64])\n'
      exit 0
      ;;
  esac
  exit 99
fi
exit 0
EOF

chmod +x "$MOCK_BIN"/*

# A grep that fails as on an I/O error or a full /tmp under a here-string. Put on PATH for one case only: a guard
# that shells out to grep must not read its failure as "no match" and admit the install.
GREP_FAIL_BIN="$TMP_ROOT/grep-fail-bin"
mkdir -p "$GREP_FAIL_BIN"
cat > "$GREP_FAIL_BIN/grep" <<'EOF'
#!/usr/bin/env bash
echo "mock grep: simulated I/O error" >&2
exit 2
EOF
chmod +x "$GREP_FAIL_BIN/grep"

REAL_INSTALL='install -y tensorrt-dev tensorrt-libs libnvinfer-bin'
failures=0
case_no=0

# run_case NAME SIM EXPECT_EXIT(zero|nonzero) EXPECT_INSTALL(yes|no) EXPECT_TEXT EXPECT_MARKER(skip|done|none)
#          MIN_LOG_LINES [EXPECT_LOG_TEXT] [EXTRA_PATH]
run_case() {
  local name="$1" sim="$2" expect_exit="$3" expect_install="$4" expect_text="$5" expect_marker="$6" min_lines="$7"
  local expect_log_text="${8:-}" extra_path="${9:-}"
  case_no=$((case_no + 1))
  local dir="$TMP_ROOT/case-$case_no" status=0
  mkdir -p "$dir"
  : > "$dir/apt-calls"
  PATH="${extra_path:+$extra_path:}$MOCK_BIN:$PATH" \
    USER="$(id -un)" \
    GB10_ROOT="$dir/root" \
    GB10_HOME="$dir/home" \
    APT_CALL_LOG="$dir/apt-calls" \
    MOCK_APT_SIM="$sim" \
    bash "$INSTALLER" > "$dir/output.log" 2>&1 || status=$?

  local ok=1 state="$dir/root/state" dry_run_log
  if [[ "$expect_exit" == zero && "$status" -ne 0 ]]; then
    echo "  $name: exited $status, expected 0" >&2
    ok=0
  fi
  if [[ "$expect_exit" == nonzero && "$status" -eq 0 ]]; then
    echo "  $name: exited 0, expected a refusal" >&2
    ok=0
  fi
  if [[ "$expect_install" == no ]] && grep -Fxq -- "$REAL_INSTALL" "$dir/apt-calls"; then
    echo "  $name: the real TensorRT install ran" >&2
    ok=0
  fi
  if [[ "$expect_install" == yes ]] && ! grep -Fxq -- "$REAL_INSTALL" "$dir/apt-calls"; then
    echo "  $name: the real TensorRT install never ran; the guard refused a clean simulation" >&2
    ok=0
  fi
  if ! grep -Fq -- "$expect_text" "$dir/output.log"; then
    echo "  $name: output lacks '$expect_text'" >&2
    ok=0
  fi
  case "$expect_marker" in
    skip)
      [[ -f "$state/tensorrt-skipped-needs-review.done" ]] || { echo "  $name: no skip marker" >&2; ok=0; }
      ;;
    done)
      [[ -f "$state/install-deps.done" ]] || { echo "  $name: no install-deps done marker" >&2; ok=0; }
      [[ ! -f "$state/tensorrt-skipped-needs-review.done" ]] || { echo "  $name: unexpected skip marker" >&2; ok=0; }
      ;;
    none)
      [[ ! -f "$state/install-deps.done" ]] || { echo "  $name: marked done after a refusal" >&2; ok=0; }
      ;;
  esac
  # The dry-run log must hold the whole simulation, not what survived a broken pipe, and apt's stderr.
  dry_run_log="$(find "$dir/root/logs" -name 'tensorrt-dry-run-*.log' 2>/dev/null | head -n 1 || true)"
  if [[ -z "$dry_run_log" ]]; then
    echo "  $name: no TensorRT dry-run log" >&2
    ok=0
  else
    if [[ "$(wc -l < "$dry_run_log")" -lt "$min_lines" ]]; then
      echo "  $name: dry-run log has $(wc -l < "$dry_run_log") lines, expected at least $min_lines" >&2
      ok=0
    fi
    if [[ -n "$expect_log_text" ]] && ! grep -Fq -- "$expect_log_text" "$dry_run_log"; then
      echo "  $name: dry-run log lacks '$expect_log_text'" >&2
      ok=0
    fi
  fi

  if [[ "$ok" -eq 1 ]]; then
    printf 'PASS %s\n' "$name"
  else
    printf 'FAIL %s (exit %s)\n' "$name" "$status"
    sed 's/^/    | /' "$dir/output.log" | tail -n 20
    sed 's/^/    apt-get /' "$dir/apt-calls"
    failures=$((failures + 1))
  fi
}

run_case "simulation fails -> refuse, no TensorRT install, E: line logged" \
  fail nonzero no "TensorRT dry-run failed (exit 100)" none 2 "E: Unable to locate package tensorrt-dev"

run_case "long simulation matches early (tee SIGPIPE) -> skip, no TensorRT install" \
  long-match zero no "skipping TensorRT install" skip 50001

run_case "grep fails (exit 2) on a matching simulation -> skip, no TensorRT install" \
  short-match zero no "skipping TensorRT install" skip 1 "" "$GREP_FAIL_BIN"

run_case "empty successful simulation -> refuse, no TensorRT install" \
  empty nonzero no "shows neither 'Inst tensorrt-dev'" none 1

# Controls: pass against every version of the guard.
run_case "short simulation matches -> skip, no TensorRT install" \
  short-match zero no "skipping TensorRT install" skip 1

run_case "clean simulation -> TensorRT install runs" \
  clean zero yes "dependency install complete" "done" 3

run_case "packages already the newest version -> TensorRT install runs" \
  already-newest zero yes "dependency install complete" "done" 4

if [[ "$failures" -ne 0 ]]; then
  printf '%d of %d TensorRT guard checks failed\n' "$failures" "$case_no" >&2
  exit 1
fi
printf 'TensorRT dry-run guard checks passed (%d cases)\n' "$case_no"
