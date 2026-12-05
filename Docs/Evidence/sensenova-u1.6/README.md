# gaea-plugin-sensenova 0.3.0: SenseNova-U1.6's 4-step tier (AB-A-0362)

The operator decided on 2026-12-05 to offer SenseNova-U1.6's 4-step tier only, named-only, with int8 as the default
lane (the reply on AB-A-0362). gaea-plugin-sensenova 0.3.0 does that:
[release v0.3.0](https://github.com/xocialize-code/gaea-plugin-sensenova/releases/tag/v0.3.0), commit `aeade55`.

- **Release.** Published by CI on the xcode-27 runner (run 47476055744). It is a full release, not a pre-release.
  The downloaded bundle passes `stapler validate`, and `spctl` reports `source=Notarized Developer ID`, origin
  CFZS6RXUCP. Its `manifest.json` is identical to the local build's.
- **Golden:** 26 passed, 0 failed ([golden.log](golden.log)). Every output is the same PNG over GPP on the signed bundle
  and through `sensenova-inproc`, byte for byte.
- **Through Gaea:** 22 passed, 0 failed ([acceptance.log](acceptance.log)). The plugin was installed from GitHub into
  the installed `/Applications/Gaea.app` 1.14.0, run headless.

Pictures are kept off the repo: `/Volumes/DEV_VOL1/Evidence/sensenova-u1.6/{golden,acceptance}/`.

## What changed in the plugin

- **One new model, `sensenova-u1.6-turbo`** ("SenseNova-U1.6 4-step"):
  - sensenova-u1-swift 0.8.0's `u16Turbo8` / `u16Turbo4`, weights `mlx-community/SenseNova-U1.6-8B-MoT-4step-{8bit,4bit}`
    (Apache-2.0, terms page `sensenova/SenseNova-U1.6-8B-MoT`).
  - Lanes `int8` (default) and `int4`, charged 24.7 and 16.7 GB, the U1.5 tiers' footprints.
  - Offered on `image.generate` and `image.edit` (one reference), named-only, no default. Quality tiers draft and
    standard, speed class fast.
  - Runs 4 steps at guidance 1.
- **Not offered:** U1.6's 8-step tier (`u16Fast8` / `u16Fast4`), which the package also has.
- **Packages:**
  - sensenova-u1-swift exact 0.7.0 → 0.8.0.
  - mlx-engine-swift exact 0.82.1 → 0.83.0 (contract 1.66.0 → 1.67.0), the fleet's stack. It is pinned exactly, so it
    can't drift to 0.85+, whose GPU announce from inside a worker hasn't been checked.
  - The fleet's `xocialize/mlx-swift` moves from exact 0.33.1 to from 0.33.1, which resolves 0.33.2.
  - GaeaPluginKit stays 0.16.0.
  - In `Package.resolved`, only those three pins move (sensenova-u1-swift, mlx-engine-swift, mlx-swift).
- **Existing models.** Their manifest entries are unchanged apart from the engine's contract minor (below). Two runtime
  messages that every model shares now say "SenseNova" instead of "SenseNova-U1.5", because U1.6 uses them too: the
  size refusal and the edit's `negative_prompt_ignored` text. No warning code or behaviour changed.
- **Unit tests:** 5 passed, 0 failed. Their stale version expectation (0.2.0) is updated, and one test for the new model
  is added.

## Manifest diff against 0.2.1 (AB-L-0383)

[manifest-diff.txt](manifest-diff.txt) compares the 0.2.1 release's `manifest.json` with the 0.3.0 release's. Only
these changed:

- `version`: 0.2.1 → 0.3.0;
- `engine.version`: 0.82.1 → 0.83.0, and `engine.contract`: 1.66.0 → 1.67.0;
- the contract minor, 66 → 67, in each existing model's `package.contractVersion` and in each lane's
  `resolved.contractVersion`;
- the new model, `sensenova-u1.6-turbo`, and its two offers, `image.generate` and `image.edit`.

Nothing else changed: no `adapter_support`, lane, footprint, limit, licence, title or summary of an existing model.

## Golden (`scripts/golden.sh`), on the local build of 0.3.0

All runs are at seed 42.

| Case | Model, lane | Over GPP | Result |
|---|---|---|---|
| fast, 512² | sensenova-u1-fast int8 | 8.45 s | same PNG |
| tail, then two chained edits, 768² | sensenova-u1-tailsteer int8 | 5.3–6.2 s | same PNG ×3 |
| fast-edit1, 768² | sensenova-u1-fast int8 | 5.72 s | same PNG; differs from TailSteer's |
| u16, 512² | sensenova-u1.6-turbo int8 | 1.82 s | same PNG |
| u16-edit, 512² | sensenova-u1.6-turbo int8 | 2.09 s | same PNG |
| u16-int4, 512² | sensenova-u1.6-turbo int4 | 2.20 s | same PNG |
| u16-int4-edit, 512² | sensenova-u1.6-turbo int4 | 1.98 s | same PNG |

The table gives 15 passes:

- 8 byte-identity cases;
- the TailSteer-differs check;
- 4 steps checks: each U1.6 case ran 4 steps in-process and reported `x-sensenova.steps: 4` in the worker's
  effective;
- 2 differs checks: U1.6 int8 against sensenova-u1-fast at the same prompt and seed, and int4 against int8.

The other 11 passes are the U1.6 edits' int4-differs check and the 10 GPP transcripts, which all pass `validate.py`.

The run downloaded both U1.6 artifacts through the engine into `/Volumes/DEV_VOL1/Models`: 19 GB for int8 and 11 GB
for int4. The times are warm GPP runs, one run each, under the bridge's announce, and are not benchmarks.

## Through Gaea (`tools/acceptance-sensenova-u16.sh`)

This is a new script built from `tools/acceptance-tailsteer.sh`'s helpers; that script is unchanged.

**How it ran:**

- The installed Gaea 1.14.0, headless, with `GAEA_HOME=/tmp/gsu` (removed afterwards) on port 17686.
- `--models-root /Volumes/DEV_VOL1/Models`, and `GAEA_GITHUB_TOKEN` from `gh auth token`.
- gaea-plugin-flux2-klein 0.5.0 and gaea-plugin-sensenova 0.3.0 installed from GitHub.
- The run was wrapped in `bridge gpu announce --who gaea:sensenova-u16`. Another session's TRELLIS.2 job overlapped it
  for about a minute, so the times below are cold and contended. Pixel identity doesn't depend on timing.

**What passed:**

- **Install and weights.** Both plugins installed by repo URL. `gaea models` lists `sensenova-u1.6-turbo` with lanes
  `int8* 24.70 GB, int4 16.70 GB`, with its weights under the models root ([models.txt](models.txt)).
- **The offers.** `image.generate` and `image.edit` both list `sensenova-u1.6-turbo` as `named_only` and not default.
  Its licence is Apache-2.0 with the U1.6 terms page. The four U1.5 models are still listed, each named-only.
- **A request naming no model** ran `klein-4b-base` (FLUX.2 Klein), not a SenseNova model.
- **Generate by name, 768², seed 42.** On int8 (the default lane) it took 7.1 s, cold, including the load; on int4
  (`x-gaea.lane`) 3.3 s. Each reported 4 steps and no guidance. The two lanes gave different pictures, and int8 gave a
  different picture from sensenova-u1-fast's.
- **Edit by name.** The photo was the first input of mlx-image's cafe chain, 1024×672. On int8 the edit took 11.2 s,
  and on int4 5.6 s. Each was drawn at the photo's size in 4 steps and changed the photo (mean absolute change 8.5 and
  8.9).
- **Ignored parameters.** A negative prompt gave `negative_prompt_ignored`, and `x-sensenova.think` was not run.
- **Pixel for pixel against `sensenova-inproc`,** run after Gaea stopped, on the same lane: U1.6 int8 generate, int4
  generate, int8 edit and int4 edit. The control, sensenova-u1-fast at 512², matched too.
- **Transcripts.** Both recorded GPP sessions, Klein's and SenseNova's, pass `validate.py`.

## Not covered

- U1.6's 8-step tier, which is not offered by decision.
- Visual question answering on U1.6. It is not offered on any SenseNova model.
- Sizes past 768². The package's own receipts time 1024² and 2048² (AB-R-1229).
- Gaea's lane fallback from int8 to int4 under a tight budget.
- Conformance with the plugin.
