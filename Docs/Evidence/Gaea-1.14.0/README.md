# Gaea 1.14.0: mesh previews, worker_restarted, download progress, the fleet GPU lock

Host-only changes answering AB-A-0378, AB-A-0376 (part 2), AB-T-0700 and AB-T-0728, and a README note for AB-A-0377.
All runs were on 2026-12-04, on an M5 Max (Mac17,14, 128 GB, macOS 27.3), with plugins from their releases on GitHub.
Four other sessions were using the GPU, so no time here is a measurement.

| Run | Build | Result | Evidence |
|---|---|---|---|
| Unit tests (`GAEA_TEST_SKIP_TRAP=1 swift test`) | this checkout | 140 passed in 25 suites | |
| MES conformance 0.17.0 with the G1 plugins, the demo and Kokoro (`tools/conformance-with.sh`) | this checkout's signed Release build | **83 passed, 0 failed, 39 skipped**; Base, Image, Audio and Mesh 0.1 conform | [local/conformance.md](local/conformance.md) |
| A Klein job on the fleet's GPU lock | the same | `bridge gpu status` lists it as tenant `gaea`, keyed to the worker, with the job, model and plugin; the claim is gone after the job | [local/gpu-status-during.txt](local/gpu-status-during.txt), [local/claim.json](local/claim.json) |
| A Klein job whose worker was killed (SIGKILL) two seconds into its run | the same | `succeeded`, warning `worker_restarted`; `gaea crashes` has the crash as `requeued` | [local/job-restarted.txt](local/job-restarted.txt) |

| The GPU lock again (`tools/check-gpu-lock.sh`) | **1.14.0 as released**, from GitHub | listed as tenant `gaea` with its job, model and plugin; gone after | [released/gpu-status-during.txt](released/gpu-status-during.txt) |
| A Klein job whose worker was killed, again | **1.14.0 as released** | `succeeded`, warning `worker_restarted` | [released/job-restarted.txt](released/job-restarted.txt) |

## What each change was checked by

- **The mesh preview (AB-A-0378).** `MeshPartTests.theItemPreviewsInItsOwnColour` draws a real HairDeck item (the
  fixture `Tests/Fixtures/meshes/hairdeck-hair-item.glb`, MToon, a blonde atlas of mean sRGB 175, 144, 103):
  - the preview's mean opaque colour is now 155, 126, 88, the atlas's hue at 88 % of its brightness;
  - the test fails on 1.13.0's renderer, which made it dark olive.
  - Not run: a HairDeck job through Gaea, and pictures other than this one (vrmx-studio's light-blue hair).
  - A material that isn't MToon is lit as before, only brighter: TRELLIS.2's fox (`fox.glb` from its 0.2.0 acceptance)
    keeps its colours, drawn by both renderers side by side.
  - An MToon material without a shade texture now takes its shade colour from `shadeColorFactor` alone, as
    VRMC_materials_mtoon 1.0 defines it. No fixture has one.
- **`worker_restarted` (AB-A-0376).** A unit test on `GaeaEngine.attach`, and the killed-worker job above.
- **The GPU lock (AB-T-0700).** `GpuAnnounceTests`: the claim's fields, nothing written and nothing created without
  `announce/`, a demo job's claim present while it runs and gone after, and a killed worker's claim gone with the
  requeued run's naming the new worker. Then the Klein job above, read by `bridge gpu status`.
- **Download progress (AB-T-0728).** `TrustTests.aDownloadReportsItsBytes` (bytes reported, file in place, a missing
  asset an HTTP error with nothing left behind), the trust and update tests through the new downloader, and a real
  tokenless `gaea plugins add` of the Forge pack.

## Not shown

- A HairDeck job through Gaea with the new preview, and any picture but the fixture's.
- A self-update performed by 1.14.0 itself. Gaea's updater downloads through the same new downloader as a plugin
  install; its unit tests pass through it, and no real update has run on it.
- A slow download's log lines from a real slow download: every real download here was fast.

## AB-T-0728: what the stall was

It reproduced as slowness, not a hang, and not only without a token. On 2026-12-04 the Forge pack's 88 MB zip took:
- through Gaea 1.13.0 with no token, 5 s and then 82 s;
- with `curl` on the public link, 137, 162 and 119 s;
- through the API with a token, 133 s and then 20 s.

GitHub's release-asset storage varies that much. A `plugins add` gave no sign of progress, so a slow one looked stuck.
It now logs the download every ten seconds and moves the console's bar by the bytes. Not added: a timeout on a slow
but moving download, since a slow one does finish.
