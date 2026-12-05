# gaea-plugin-trellis2 0.3.0: the card-collapse gate, on and reported (AB-A-0382)

mlx-3d's mlx-trellis2-swift 0.18.0 (`4419eda`, AB-T-0754) adds a structure gate, on by default. On a thin,
high-whitespace picture, TRELLIS.2 sometimes flattens the sparse structure into a sheet, and the mesh comes out a
zero-thickness card. When that happens, the gate redraws the structure at `seed + k·1,000,003`, up to 7 times, before
the mesh is made. It records the reseed only in the GLB's `asset.extras.trellis2`, because `ImageTo3DResponse` has no
seed field.

**The operator's decision (2026-12-05, the reply on AB-A-0382):** keep the gate on and report it.

**The release:** gaea-plugin-trellis2 **v0.3.0** (`cc75148`).
- Release page: https://github.com/xocialize-code/gaea-plugin-trellis2/releases/tag/v0.3.0
- Built by CI on `xcode-27`, notarized (submission `4f48914d-92f4-4598-95ae-ed375ddc9e87`, Accepted) and stapled.
- `spctl` on the downloaded bundle reports "Notarized Developer ID".

## What 0.3.0 changes

**The package.** mlx-trellis2-swift moves from 0.17.0 to 0.18.0, and `structureGate` keeps its default (on).
- The gate covers **every model** in the plugin. `Trellis2Package` passes `configuration.resolvedStructureGate` on the
  stock path (trellis2-512, -1024, -1536) and on the Pixal3D path (pixal3d-1024, -1536).
- Pixal3D's pipeline turns the gate off only when a caller forces structure noise or topology, which the plugin never
  does.

**The worker reads the GLB.** `StructureGateReport` reads `asset.extras.trellis2` (`seed`, `seed_used`,
`structure_gate`, `structure_retries`) from the mesh before it is written. On a reseeded run (`structure_retries > 0`)
the result carries:
- `x-trellis2.seed_used` and `x-trellis2.structure_retries` in `effective`;
- the warning `structure_reseeded`, with `param: seed` and a message such as "The first structure TRELLIS.2 512 drew
  at seed 42 came out flat (a zero-thickness card), so the mesh was drawn at the derived seed 1000045, after 1 retry.
  The same request gives the same mesh; seed 42 stays its reproduction key."
- `exhausted` (every attempt flat) gets the same code, but its message says the mesh may still be thin.

What stays as it was:
- `effective.seed` stays the request's seed. The same request gives the same GLB, so it remains the reproduction key.
- A run that passes first time adds nothing, and writes 0.2.2's bytes.

**Through Gaea, nothing changes in the host (1.14.0).**
- `GaeaEngine.attach` appends worker warnings to the MES job's `warnings`.
- `GaeaMesh` merges the worker's `effective`, undeclared `x-` keys included, into the result's top-level `effective`.
  They also appear under `model_params.x-gaea.worker.effective`.
- Gaea's re-export keeps `asset.extras.trellis2`. MESCore's `GLB.mesExtras` writes only `asset.extras.mes`, beside it.
- GPP-1 §3.3's `result` already carries `effective` and `warnings[]`. `tools/validate.py --transcript` accepts every
  session with the new keys and warning.

**The stack.** It moves onto the fleet's: mlx-engine-swift 0.83.0 (exact; contract 1.67.0) and `xocialize/mlx-swift`
0.33.2. 0.2.2 was on 0.82.1 and 0.33.1. 0.33.2 adds only ml-explore/mlx#4744 (GPU pad past 2^31 elements). The fox at
seed 42 gives the same GLB on both stacks (sha256 `395856e46a48186f…`). GaeaPluginKit 0.16.0 and mlx-birefnet-swift
0.4.3 are unchanged. `minGaea` stays 1.8.0.

**The manifest** ([manifest-diff.txt](manifest-diff.txt), release against release): only `version` (0.2.2 → 0.3.0)
and the engine's facts move: `engine.version` 0.83.0, `engine.contract` 1.67.0, and each model's `contractVersion`
minor 66 → 67. The raw diff also shows Pixal3D's `imageTo3D` feature lists in another order. That order varies from
build to build (CI's and the local build's differ too); the set is the same.

## Finding: 0.2.2's own golden had a card

The fox already cut out (`Tests/Fixtures/fox-cutout.png`, `background: alpha`, seed 42, trellis2-512), a golden and
acceptance case since 0.1.0, was a flat card in 0.2.2:
- **0.2.2:** min/max extent 0.011, extents 1.008 / 1.008 / 0.011.
- **0.3.0:** the gate reseeds it twice (seed_used 2000048), and it comes out volumetric at 0.825.

Every other 0.2.2 golden mesh measured 0.46 to 0.85 and is unchanged. The golden check now treats the cut-out as a
reseeded case (`RESEEDED`). Because the picture is a committed fixture, the acceptance shows the gate even without
mlx-3d's picture.

## The flat picture

mlx-3d's `collapsing-input.png` (sha256 `3a397e638176a092…`, 474×474 RGB) is the input of AB-R-1258.
- It is of unknown origin, so it stays on the archive volume and is passed by path (`FLAT`). It isn't in either repo.
- It runs kept whole (`background: keep`), as mlx-3d measured it with no matting.
- **trellis2-inproc probe at 512:** seed 42 reseeded once (seed_used 1000045), seed 0 once (1000003) and seed 1 three
  times (3000010). These are the retry counts mlx-3d measured with `trellis2-run-engine` (RESULTS.md, "the gate").

## Runs

Run on 2026-12-04 (PST) on a Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3).
- **Gaea:** the released `/Applications/Gaea.app` 1.14.0, headless on a scratch `GAEA_HOME` under `/tmp/tg` (removed
  afterwards), ports 17674 and 17679, never the operator's 17630.
- **Models root:** `--models-root /Volumes/DEV_VOL1/Models`.
- **GPU:** each run was wrapped in `bridge gpu announce --who gaea:trellis2-gate` and started only on a quiet GPU.
  - The first golden run started a minute after the SenseNova session's acceptance. I stopped it and reran it alone.
  - The second was stopped after three cases to add the cut-out finding. The log below is the third, whole run.
  - Times are not measurements.

| Run | Script | Result | Log |
|---|---|---|---|
| Golden, local build over GPP against in-process, and against 0.2.2's golden GLBs | `scripts/golden.sh` in gaea-plugin-trellis2 (`REF=/Volumes/DEV_VOL1/Evidence/plugin-birefnet-0.4.3/trellis2/golden`, `FLAT=` the archive picture) | **47 passed, 0 failed** | [golden/golden.log](golden/golden.log) |
| Unit tests | `swift test` on `cc75148` (a synthetic GLB with and without the extras; `exhausted`) | **8 passed, 0 failed** | — |
| Gaea, the local build through the stand-in, section 9 only | [tools/acceptance-trellis2.sh](../../../tools/acceptance-trellis2.sh), `APP=/Applications/Gaea.app ONLY=gate` | **16 passed, 0 failed** | [acceptance-standin/acceptance.log](acceptance-standin/acceptance.log) |
| Gaea, the release from GitHub, every section but FULL | the same, `REPO_FROM=github` | **52 passed, 0 failed** | [acceptance-github/acceptance.log](acceptance-github/acceptance.log) |

GLBs, previews, in-process outputs and GPP transcripts are on `/Volumes/DEV_VOL1/Evidence/trellis2-gate/`. The settled
MES jobs of the gate section (`job-*.json`) are beside each acceptance log.

### Golden, 47/0

**First-try cases.** Each is the same GLB over GPP and in-process, reports no reseed, and is byte for byte 0.2.2's
golden GLB: `remove`, `keep`, `seed7`, `maps`, and Pixal3D 1024's `bf16`, `bf16-lowmem` and `fov49`.

**`cutout`.** Reseeded twice, reported consistently (seed_used = 42 + 2·1,000,003), and in-process reads the same. Its
min/max extent is 0.825, where 0.2.2's was 0.011.

**`flat`** (the archive picture, seed 42):
- the warning, with seed_used 1000045 = 42 + 1·1,000,003 and effective.seed 42;
- the mesh is volumetric (0.359), the GLB records the reseed, and in-process reads the same;
- a second run gives the same GLB and the same report;
- a plain run at seed 1000045 passes first time and gives the reseeded run's BIN chunk.

**Transcripts.** All 11 GPP transcripts pass `validate.py`.

### Gaea from GitHub

The published v0.3.0 was installed by repo URL into Gaea 1.14.0 (`GAEA_GITHUB_TOKEN`). Sections 1 to 5, 7, 9 and 8 ran;
section 6 is FULL=1.

**Sections 1 to 7 pass as they did on 0.2.0** (0.2.2 had only a smoke run through Gaea).
- The fox's buffers are trellis2-inproc's.
- So are Pixal3D 1024's. Its bf16-lowmem lane gives the same buffers, named or by fallback under a 70 GB budget.
- The cut-out still runs as `alpha`.

**Section 9, the gate in the MES job:**
- **The fox cut-out at seed 42:** the job's `warnings` carry `structure_reseeded`. `effective` has
  `x-trellis2.seed_used` 2000048 and `x-trellis2.structure_retries` 2, with `seed` 42. Its mesh is no longer a card.
- **The flat picture at seed 42:**
  - `structure_reseeded`, with `x-trellis2.seed_used` 1000045 and `x-trellis2.structure_retries` 1 in top-level
    `effective` and in `x-gaea.worker.effective`;
  - `effective.seed` and `provenance.seed` are 42;
  - Gaea's GLB carries `asset.extras.trellis2` beside `asset.extras.mes`.
- **The same request again** gives the same GLB, whole file, with the same warning and values.
- **A plain run at seed 1000045** passes first time: no warning, no values, and the same buffers.
- **trellis2-inproc** reads seed_used 1000045 and gives the same buffers.
- **The fox** (an ordinary picture): neither the warning nor the values, and no `asset.extras.trellis2`.
- **Transcripts:** all three GPP transcripts pass `validate.py`.

## Not run

- **FULL=1** (trellis2-1024 and -1536 in golden and the acceptance, Pixal3D 1536 in golden). These are 7 to 11 minutes
  each, and the gate's wiring is the same call on every stock tier. Nothing here shows a reseed at 1024 or 1536, or on
  Pixal3D: no Pixal3D case reseeded, so the gate on Pixal3D is shown by the package's code path, not by a run.
- An `exhausted` run. Its message is covered by the unit test only; no picture tried here exhausted 7 retries.
- Conformance. Mesh's MES surface is unchanged; the gate adds only result values and a warning.
