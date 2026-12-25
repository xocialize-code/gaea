# Gaea 1.18.0 evidence (AB-A-0440): the Motion profile

Run on 2026-12-25 before the release, on a local build of Gaea 1.18.0 (`scripts/build-app.sh`) that resolves the published
media-engine-spec 0.21.0, mlx-engine-swift 0.88.0 and GaeaPluginKit 0.17.0, with a local signed build of gaea-plugin-demo
0.7.0 (`demo-motion`, a stand-in that follows a blue shirt).

| What | Result |
|---|---|
| `tools/acceptance-motion.sh`: [acceptance.log](acceptance.log) | 17 passed, 0 failed |
| MES conformance on the same Gaea: [report.md](report.md) | 71 passed, 0 failed, 66 skipped (operations the demo doesn't offer); MOTION-001 to 012 all pass |
| MES conformance with the demo's published 0.6.1, from GitHub, on the older engine and kit: [report-demo-0.6.1.md](report-demo-0.6.1.md) | 59 passed, 0 failed, 78 skipped |
| `swift test` | 160 tests, none failed, the deliberate crash included |
| `tools/validate.py`, `tools/test_validator.py` | OK; 80 of 80 cases behave |
| gaea-plugin-demo `scripts/check-plugin.sh` | all pass |

After the release, both from GitHub, the published Gaea-1.18.0.zip and demo 0.7.0:
[from-github.log](from-github.log), 17 passed, 0 failed, and conformance 71 passed, 0 failed, 66 skipped.

A real motion model has run behind a local 1.18.0 build too: GEM-X, in a plugin that isn't published (AB-R-1384). It gave
the same clips as without Gaea, and MES conformance 40 passed, 0 failed, MOTION-001 to 012 among them.

Known, and older than this release: a job cancelled just before it starts is still run by its worker, and the result is
thrown away (AB-T-0783).
