# DGX Spark platform tooling (imported from the archived DGX-Spark repository)

This folder and [`scripts/dgx-spark/`](../../scripts/dgx-spark/) hold everything
worth keeping from `David-Martel/DGX-Spark`, which was folded into this fork on
2026-12-15 so that repository could be archived and deleted. That repository was the development
point for DGX Spark / GB10 platform enablement outside RealSense: a CUDA media and
AI tooling framework (`gb10-cuda`) and NVIDIA Sync-backed QSFP/ConnectX-7 cluster
automation (`qsfp-cluster`). Its third surface, a submodule pointing at this fork,
is gone because the content now lives here.

The RealSense-on-GB10 findings, build flags and HIL tooling were always in this fork,
under [`docs/gb10/`](../gb10/README.md) and [`scripts/gb10/`](../../scripts/gb10/README.md).
Read those first for camera work; this folder covers the rest of the platform.

**Status.** The owner reported in 2026 that both DGX Spark machines are no longer
available, so nothing here has a host to run on. Treat it as a reference and a
starting point for a future GB10 host, not as a qualified installation.

## Install, build, test, run

Run these from `scripts/dgx-spark/`. Install, build and run need a DGX Spark with its
NVIDIA drivers and use `sudo`. Read the
[host side effects](build-test-run.md#prerequisites-and-build-scope) first: install,
build and inventory all recursively change ownership under `/opt/gb10-cuda`.

```bash
cd scripts/dgx-spark
# Install (DGX Spark)
just -f gb10-cuda/justfile install-deps
# Build FFmpeg (DGX Spark; OpenCV has separate SDK prerequisites)
just -f gb10-cuda/justfile build-ffmpeg
# Test (no Spark needed: lint the imported code, then the three mocked regressions)
uvx ruff@0.16.3 check --select E,F --isolated qsfp-cluster/lib/*.py
bash gb10-cuda/test/test_accel_install_fail_closed.sh
bash gb10-cuda/test/test_install_deps_tensorrt_guard.sh
bash qsfp-cluster/test/test_portable_commands.sh
# Run (DGX Spark; prepares directories, runs a CUDA probe and writes a report)
just -f gb10-cuda/justfile inventory
```

The [build and validation guide](build-test-run.md) explains the prerequisites, the
lint gate, the mocked regression tests and the limits of hardware evidence.

## Layout

| Path | What it is |
| --- | --- |
| [`scripts/dgx-spark/gb10-cuda/`](../../scripts/dgx-spark/gb10-cuda/README.md) | FFmpeg, OpenCV, CUDA, Python, Triton, TensorRT and NVIDIA media-tooling scripts with a `justfile` command surface. Builds into `/opt/gb10-cuda`; operators kept a copy at `~/gb10-cuda`. |
| [`scripts/dgx-spark/gb10-cuda/TODO.md`](../../scripts/dgx-spark/gb10-cuda/TODO.md) | The GB10 backlog: what was validated on 2026-06-03 and the open gap work, including the fail-closed TensorRT repair carried over from issue #10. |
| [`scripts/dgx-spark/qsfp-cluster/`](../../scripts/dgx-spark/qsfp-cluster/README.md) | QSFP/ConnectX-7 detection, Netplan backups, conflict cleanup, verification, RDMA checks and an optional user systemd timer for multi-Spark clusters. |
| [`build-test-run.md`](build-test-run.md) | Prerequisites, side effects, software checks and validation limits. |
| [`scripts/dgx-spark/.gitignore`](../../scripts/dgx-spark/.gitignore) | Keeps generated reports, build trees, QSFP artifacts and credentials out of Git. |

The [GB10 lint workflow](../../.github/workflows/gb10-lint.yaml) now covers
`scripts/dgx-spark/` in place of the archived repository's own `lint.yml`.

## Public-repository hygiene

This fork is public. Do not commit:

- Bitwarden sessions, NGC tokens, cookies or downloaded gated SDK archives.
- Generated reports. They can contain hostnames, usernames, UUIDs, package
  inventory, paths and other machine-specific evidence. The validation reports the
  backlog cites by name (for example `reports/inventory-...`) were never published.
- `/opt/gb10-cuda` sources, build trees, logs, venvs, state markers or SDK extracts.
- QSFP run artifacts. They hold live fabric addresses.
- Model weights, media corpora or benchmark inputs unless they are public and
  licensed for redistribution.

## Platform history

Earlier GB10 development notes reported the capabilities below. Recheck a current
host before relying on them; this list does not qualify an installation or the
VIGIL application. See the [validation limits](build-test-run.md#validation-limits).

- CUDA 13 GB10 media stack
- FFmpeg with CUDA/NVENC/NVDEC
- OpenCV 4.14 pre-release with CUDA, cuDNN, cudacodec, FFmpeg, GStreamer and TBB
- uv-managed Python 3.14 media venv with CuPy, Torch CUDA 13, Triton, OpenCV and nvImageCodec
- Python 3.13 compatibility venv for PyNvVideoCodec
- NVIDIA Triton Inference Server Arm container smoke
- TensorRT/ONNX system Python bindings
- uv-managed inference acceleration lane for ONNX, ONNXScript, TensorRT Python
  wheels, Torch-TensorRT import validation and FlashAttention smoke checks
- Riva client package import path

## Provenance

- **Source:** `David-Martel/DGX-Spark`, branch `main`, final commit
  `dde6e8ea4fcd1db3fa0689562983ffbed734c2da` (2026-12-14, PR #12). The owner
  ordered the repository deleted on 2026-12-15 once this import lands, so links to it
  will stop resolving.
- **Archive:** a verified Git bundle of every ref (`main`, the eleven `refs/pull/*`
  heads and three `archive/backup/*` tags) plus JSON exports of issues, pull
  requests, review and issue comments, labels, rulesets, Actions workflows, runs,
  runners and repository settings. They are kept outside Git on host `dtm-p1gen9`
  in `~/.local/state/git-guard/preserve/DGX-Spark-final/`, with SHA-256 sums in its
  `MANIFEST.txt`. Restore with
  `git clone DGX-Spark-all-refs.bundle DGX-Spark`.
- **Submodule pin:** the archived repository pinned this fork at
  `bd7643df1198f99e7e98f25951f90a79fd77be8c`, which is an ancestor of `master`.
- **Imported byte for byte** (blob and mode unchanged), except for the edits listed
  below.

### Where each file went

| DGX-Spark path | Disposition |
| --- | --- |
| `README.md` | Merged into this file (overview, quick start, hygiene, platform history). |
| `docs/REPO_MAP.md` | Merged into [Layout](#layout). |
| `docs/GB10_CUDA_PUBLICATION_NOTES.md` | Merged into [Public-repository hygiene](#public-repository-hygiene). Its submodule-update section is obsolete. |
| `docs/build-test-run.md` | Moved to [`build-test-run.md`](build-test-run.md). Links, run directory and test paths updated; the lint section now describes `gb10-lint.yaml`; the issue #10 link points at backlog section 9.8. |
| `docs/GB10_REALSENSE_FINDINGS.md` | Dropped as a duplicate. It summarized this fork's own [`docs/gb10/`](../gb10/README.md), which is the maintained source. Its "all flags OFF by default" line described the upstream CMake defaults; `scripts/build-dgx-spark-gb10.sh` turns the cached ladders on, as `docs/gb10/README.md` says. |
| `gb10-cuda/**` (31 files) | Moved to `scripts/dgx-spark/gb10-cuda/`. Unchanged except `TODO.md`: the operator's account name replaced with "the operator account", and section 9.8 added from issue #10. |
| `qsfp-cluster/**` (7 files) | Moved to `scripts/dgx-spark/qsfp-cluster/`. The fabric IP base no longer defaults to the lab's private prefix: `bin/spark_qsfp_cluster.sh` now refuses `detect`, `snapshot-live` and `configure`, and the `verify` fallback that takes a live snapshot when no saved config exists, until `--ip-base X.Y` or `SPARK_QSFP_IP_BASE` is given; `verify` with a saved config (the systemd timer's case) needs no base. `lib/build_live_plan.py` makes `--ip-base` required and rejects anything but two octets. `test/test_portable_commands.sh` gains those refusal checks with a positive control, and its fixture addresses move to the RFC 5737 documentation range `192.0.2.0/24`. `README.md`: SSH user and key name genericized, the IP-base requirement documented, the runbook `cd` updated, and the network-validator links moved from `vigil-spark` to its new name `sentinel-spark`. `systemd/spark-qsfp-verify.service`: `ExecStart` path updated. |
| `.github/workflows/lint.yml` | Replaced by extending [`gb10-lint.yaml`](../../.github/workflows/gb10-lint.yaml) to `scripts/dgx-spark/`. |
| `.gitignore` | Rewritten as the scoped [`scripts/dgx-spark/.gitignore`](../../scripts/dgx-spark/.gitignore). The repository-wide patterns were not carried over. |
| `.gitmodules`, `external/librealsense` | Obsolete: the submodule pointed at this fork. |
| Issue #10 (open at archive time) | Carried into [backlog section 9.8](../../scripts/dgx-spark/gb10-cuda/TODO.md#98-fail-closed-tensorrt-admission-in-install_depssh), since this fork has issues disabled, and fixed there: `install_deps.sh` now fails closed on the TensorRT simulation, tested by `gb10-cuda/test/test_install_deps_tensorrt_guard.sh`. |
| Pull requests #1 to #12 (all merged) | History only; preserved in the bundle and `pulls.json`. Their content is the final `main` imported here. |
