# Build and validate DGX Spark tooling

Start with the four commands in the [README](README.md#install-build-test-run).
Run them from `scripts/dgx-spark/` in this repository, which plays the role the
archived DGX-Spark repository's root used to. The [GB10 recipes](../../scripts/dgx-spark/gb10-cuda/justfile)
invoke scripts relative to the justfile directory.

## Prerequisites and build scope

Install `just` before using the quick start; its test command needs Git, Bash, Python 3,
`uv` and standard Linux command-line utilities. Install, build and inventory
target a DGX Spark: Linux aarch64, NVIDIA drivers and the system CUDA toolchain.
The install recipe provisions system dependencies and needs `sudo`, package and
network access. Review the [dependency installer](../../scripts/dgx-spark/gb10-cuda/scripts/install_deps.sh)
before running it. Before the real TensorRT installation (which uses `-y`) it
simulates `apt-get install -s tensorrt-dev tensorrt-libs libnvinfer-bin` with
`LC_ALL=C`, writes the simulation's stdout and stderr (including any apt `E:` line)
to a `tensorrt-dry-run-*.log` under `/opt/gb10-cuda/logs`, and fails closed:
a failed simulation stops the script with a nonzero exit before any TensorRT
package is installed; a simulation that would remove packages or touch the NVIDIA
driver or `cuda-toolkit-13-0` skips TensorRT and leaves
`tensorrt-skipped-needs-review.done` for review; and a successful simulation is
admitted only if it shows `Inst <package>` or `<package> is already the newest
version` for each of the three packages, otherwise the script stops. The matching
runs inside the shell, so a failing external tool cannot turn into an admission.
The guard is tested with mocks, not against live APT, so still read the
simulation log on a real host.
Section 9.8 of the [GB10 backlog](../../scripts/dgx-spark/gb10-cuda/TODO.md#98-fail-closed-tensorrt-admission-in-install_depssh)
records the repair. It was issue #10 of the archived DGX-Spark repository; a twin
issue, `vigil-paradigm/DGX-Spark#5`, was filed on an organization fork that is no
longer reachable. Both are historical references only.

All three host commands call [shared setup](../../scripts/dgx-spark/gb10-cuda/scripts/common.sh),
which creates build directories and recursively changes ownership of all
existing contents under `/opt/gb10-cuda` through `sudo`.

The build line runs only the [FFmpeg builder](../../scripts/dgx-spark/gb10-cuda/scripts/build_ffmpeg.sh).
It needs CUDA and the installed build dependencies, downloads source and writes
under `/opt/gb10-cuda` by default. It is not an OpenCV or inference-stack build.

The separate [OpenCV builder](../../scripts/dgx-spark/gb10-cuda/scripts/build_opencv.sh) requires official
Video Codec SDK headers under `/opt/gb10-cuda/install/video-codec-sdk/include`
by default. The [gated SDK downloader](../../scripts/dgx-spark/gb10-cuda/scripts/download_nvidia_gated_sdks_with_bw.sh),
exposed as `just -f gb10-cuda/justfile download-gated-sdks`, needs the appropriate
NVIDIA download access and an unlocked Bitwarden session, or an official SDK
archive staged under `/opt/gb10-cuda/sdks`. Do not publish credentials or archives.
It also requires `bw`, `jq`, `curl` and `unzip`, installs headers into the CUDA
include directory, and can exit zero after skipping a download. Check its report
and the required header files before starting OpenCV.
It also searches `$HOME/Downloads` for matching Video Codec archive names and
can remove earlier unofficial headers from the CUDA include directory.
FFmpeg's codec headers do not satisfy this separate OpenCV prerequisite.

Set `OPENCV_PYTHON` to the intended interpreter, or prepare the expected
`/opt/gb10-cuda/venvs/media/bin/python` before building OpenCV. Otherwise the
builder falls back to `/usr/bin/python3` and targets its package directory;
the Python binding can therefore install outside `/opt/gb10-cuda` or fail on
permissions. It can also install missing NumPy into that interpreter. The
[media-stack installer](../../scripts/dgx-spark/gb10-cuda/scripts/install_python_stack.sh) creates
the expected media virtual environment, additional compatibility environments
and GPU-package/import probes; review its downloads and changes before use.
The quick start does not take this path.

The optional [managed-Python installer](../../scripts/dgx-spark/gb10-cuda/scripts/install_uv_python.sh)
bootstraps `uv` through a downloaded shell script when it is absent. It attempts
to make a beta Python the default uv-managed interpreter, installs a stable
fallback, and recreates its smoke virtual environment. Review its current pins
and shim/PATH effects first; it does not create the OpenCV media virtual environment.

The [inventory script](../../scripts/dgx-spark/gb10-cuda/scripts/inventory.sh) writes
a host report under `$HOME/gb10-cuda/reports` by default. In addition to the
shared setup above, it compiles `/tmp/cuda_um_probe`
and runs it; inventory is not a read-only host query. Individual section failures
are tolerated, so exit zero does not prove CUDA or any other section succeeded;
read the report contents.
Generated reports can contain host identifiers; follow the
[publication guidance](README.md#public-repo-hygiene).

## Software checks

In this repository the fork's [GB10 lint workflow](../../.github/workflows/gb10-lint.yaml)
covers `scripts/dgx-spark/`. It replaces the archived repository's own `lint.yml`
and lints only the files a change touches: Ruff 0.16.3 with `--select E,F --isolated`
on Python, and `bash -n` plus ShellCheck at `-S error` on shell. That is stricter
than the old Ruff job, which did not select the E rules, and looser than the old
ShellCheck job, which ran at `--severity=warning` over every script. To reproduce
the old warning-level sweep locally, run this from the repository root with Bash
and ShellCheck installed:

```bash
mapfile -d '' scripts < <(find scripts/dgx-spark -name '*.sh' -print0)
shellcheck --severity=warning "${scripts[@]}"
```

`uvx` may download Ruff; use the same tool version when comparing a local result
with a particular CI run. Only a completed run for the exact reviewed revision
supplies CI evidence; a queued or absent result does not show that a check ran.
No lint job compiles the SDK, builds CUDA media libraries or opens a camera.

Three mocked regression scripts can run on Linux without a Spark. They
need an executable temporary directory, `USER` set to an existing user with a
same-named group, and the command-line prerequisites above; minimal containers
may need those runtime settings provided explicitly. These paths are from the
repository root (from `scripts/dgx-spark/`, drop that prefix as the README does):

```bash
bash scripts/dgx-spark/gb10-cuda/test/test_accel_install_fail_closed.sh
bash scripts/dgx-spark/gb10-cuda/test/test_install_deps_tensorrt_guard.sh
bash scripts/dgx-spark/qsfp-cluster/test/test_portable_commands.sh
```

The [inference-acceleration installer test](../../scripts/dgx-spark/gb10-cuda/test/test_accel_install_fail_closed.sh) detects
provisioning before prerequisite admission using mocked commands, including a
positive control that reaches provisioning. The
[TensorRT guard test](../../scripts/dgx-spark/gb10-cuda/test/test_install_deps_tensorrt_guard.sh)
runs the dependency installer against mocked `sudo` and `apt-get` and detects the
real TensorRT install running after a failed simulation, after an early match on
a long simulation, after a matching simulation when `grep` fails, or after an empty
successful simulation, plus a failed simulation's `E:` line missing from the log; a
short match, a clean simulation and an already-installed one are its controls. The
lint workflow runs both `gb10-cuda/test/test_*.sh` scripts on every push. The
[portable-command test](../../scripts/dgx-spark/qsfp-cluster/test/test_portable_commands.sh) checks
local doctor/verify behavior and refusal when the NVIDIA Sync helper is missing.
Its missing-helper diagnostics are intentional. It remains a separate local check;
the lint workflow does not execute it.

## Validation limits

A lint or mocked-test pass establishes only the software behavior that check
exercises. Install, native build, camera capture, network configuration, RDMA,
VIGIL runtime performance and operator acceptance each need their own evidence.
Record the source revision, host, dependencies, selected device or topology,
command, criteria, result and teardown for a hardware run. Preserve a failed or
missing prerequisite as a failure or `NOT_RUN`, respectively.

Use the [QSFP guide](../../scripts/dgx-spark/qsfp-cluster/README.md) for topology-specific preflight,
configuration and rollback. Use the [RealSense GB10 findings](../gb10/README.md)
and [GB10 backlog](../../scripts/dgx-spark/gb10-cuda/TODO.md) for historical findings and outstanding
work. Their earlier observations do not establish the state of a current host.
