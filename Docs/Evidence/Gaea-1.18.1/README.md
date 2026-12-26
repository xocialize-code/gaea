# Gaea 1.18.1: a job cancelled while its model loads never runs (AB-T-0783)

Seen on 2026-12-25 in MES's conformance suite on GEM-X: a job cancelled while Gaea got its model ready was sent to the
worker as `cancel` and then `run`. A worker ignores a `cancel` for a job it doesn't have, so it ran the whole job. The
client already saw `cancelled`; the GPU stayed busy, and the next job waited.

**The change** (`6bfb45e`, the only change to the host since 1.18.0). `WorkerProcess.run` sends nothing for a job
cancelled before its `run`, and sends the `cancel` of one cancelled while the `run` is on its way right behind it. GPP-1
§3 states the order.

## Before the release

Run on 2026-12-25 on a Mac17,14 with 128 GB, macOS 27.4.

| Check | Build | Result | Record |
|---|---|---|---|
| `GAEA_TEST_SKIP_TRAP=1 swift test` | local 1.18.1 | 162 tests in 29 suites passed; three skipped, among them the one that crashes the demo on purpose | [local/swift-test.txt](local/swift-test.txt) |
| `tools/test_validator.py` | local 1.18.1 | 80 of 80 cases behave | — |
| MES conformance 0.21.0 with the demo 0.7.0 from GitHub | local 1.18.1 | **71 passed, 0 failed, 66 skipped**; the demo's session passes `tools/validate.py --transcript` | [local/conformance.md](local/conformance.md), [local/conformance.txt](local/conformance.txt) |
| The cancel check, two rounds | 1.18.0 from GitHub | **the bug, both times** | [before/cancel-check.txt](before/cancel-check.txt) |
| The cancel check, three rounds | local 1.18.1 | **fixed, all three times** | [local/cancel-check.txt](local/cancel-check.txt) |

## The published release

[v1.18.1](https://github.com/xocialize-code/gaea/releases/tag/v1.18.1), built by CI from `aaa5213`, downloaded into an
empty folder.

| Check | Result | Record |
|---|---|---|
| The release | the latest, not a pre-release; the zip's sha256 `2b0c7c2b…` matches its `.sha256` and `release.json` | [released/release.txt](released/release.txt) |
| The app | signed by CFZS6RXUCP with the hardened runtime, notarized and stapled; Gatekeeper accepts it | the same |
| MES conformance 0.21.0 with the demo 0.7.0 from GitHub | **71 passed, 0 failed, 66 skipped**; the session is valid | [released/conformance.md](released/conformance.md), [released/conformance.txt](released/conformance.txt) |
| The cancel check, three rounds | nothing sent for job 1, job 2's `run` 0.0 s after the load, sessions valid | [released/cancel-check.txt](released/cancel-check.txt) |
| A cancel while the model is drawing | `cancelled` by the worker within 1.0 s, job 2 at once | [released/cancel-while-drawing.txt](released/cancel-while-drawing.txt) |

## The cancel check

[cancel-check.py](cancel-check.py) runs a fresh headless Gaea with gaea-plugin-flux2-klein 0.5.0 from GitHub and the
weights already on disk. Job 1 is `klein-4b-base` at 512² in 28 steps, cancelled over MES once its `prepare` is out and
MES says `preparing`. Job 2 is the same model in 4 steps, submitted right after. Each round starts a new Gaea, so the
model isn't loaded. Seconds are from job 1's submit, by when each line appeared in the worker's session.

| | 1.18.0 | 1.18.1 |
|---|---|---|
| Job 1, as the client sees it | `cancelled` | `cancelled` |
| Job 1 in the worker's session | `cancel` and `run` at 0.6, its `result` at 23.4 | nothing |
| Job 2's `run` after the load finished | 22.8 s | 0.0 s |
| `tools/validate.py --transcript` on the session | "cancel names job …, which never ran" | OK |

At 1024², 1.18.0 ran the cancelled job for 81 s ([before/session-1024.gpp](before/session-1024.gpp)).

The load itself isn't cut short: it took about half a second here, with the weights in the file cache, and the model
stays loaded for the next job.

**A cancel while the model is drawing** (`AT=run`) works as before: `run`, `cancel` 0.1 s later, the worker's `cancelled`
1.0 s after that, and job 2's `run` at once ([local/cancel-while-drawing.txt](local/cancel-while-drawing.txt)).

**The demo alone doesn't show the bug reliably.** Conformance on the published 1.18.0 gave 71 passed, 0 failed, with a
session the validator accepts ([before/conformance.txt](before/conformance.txt)). The session that did the fix had seen
1.17.0's refused. Whether the suite's cancel lands before the `run` is a matter of timing with a model that loads at once.

## Not checked

- A cancel that lands while the `run` line itself is being written: only `CancelTests` does that, with the demo (60
  cancels in the first 118 µs, 51 of which reached the worker).
- Any real model but Klein 4B Base, and a load of more than a second or so.
