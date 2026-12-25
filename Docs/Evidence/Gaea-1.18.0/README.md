# Gaea 1.18.0 evidence (AB-A-0440): the Motion profile

Run on 2026-12-25 before any release, on local builds: Gaea 1.18.0 (`scripts/build-app.sh`), gaea-plugin-demo 0.7.0
(`demo-motion`, a stand-in that follows a blue shirt), media-engine-spec's `motion-profile` branch (`e829d31`, to be
v0.21.0) and mlx-engine-swift's `motion-capture` branch (`2f243b8`, to be v0.88.0). No published version was tested.

| What | Result |
|---|---|
| `tools/acceptance-motion.sh`: [acceptance.log](acceptance.log) | 17 passed, 0 failed |
| MES conformance on the same Gaea: [report.md](report.md) | 71 passed, 0 failed, 66 skipped (operations the demo doesn't offer); MOTION-001 to 012 all pass |
| `swift test` | 160 tests, none failed; 3 skip themselves here, and the deliberate crash passed in the first run and was skipped in the reruns |
| `tools/validate.py`, `tools/test_validator.py` | OK; 80 of 80 cases behave |
| gaea-plugin-demo `scripts/check-plugin.sh` | all pass |

Not covered: a real motion model. GEM-X runs on the engine's `motionCapture` contract (AB-A-0439), and its Gaea plugin is a
later step.
