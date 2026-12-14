# gaea-plugin-ming-image 0.5.1 through Gaea (AB-A-0375)

mlx-image released gaea-plugin-ming-image 0.5.1 on 2026-12-14 (`b65ac85`, the answer to the question in Gaea's reply on
AB-A-0375). The plugin's golden comparison passed 13/13, the same count as 0.5.0. This is Gaea's half: the published
v0.5.1 installed into the released Gaea by repo URL, and live MES decompose jobs through it.

- **What changed:** `back_layer_translucent` on `image.decompose` now counts only the pixels where the input is opaque
  (α ≥ 242). When less than 5% of the input is opaque, the warning doesn't fire. On an opaque input every pixel
  counts, so the verdict is the same as 0.5.0's. The change is `backLayerIsTranslucent` in the plugin's
  `LayerPlugin.swift`; ming-image-swift didn't change.
- **Why:** on a cut-out input, such as the transparent sticker, the back layer is clear wherever the input is clear. So
  0.5.0 warned even though "another seed or draft quality" couldn't help.
- **What didn't change:** model ids, lanes, footprints, options, limits, and the layers themselves.

Run 2026-12-14 on a Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3) with the released `/Applications/Gaea.app`
1.17.0, headless on a scratch `GAEA_HOME`, from GitHub (`REPO_FROM=github`), never touching the operator's server on
17630.
- **Models root:** `/Volumes/DEV_VOL1/Models` (`MODELS`), as for 0.5.0.
- **The GPU was shared** with an mlx-engine TRELLIS.2 job and another session's golden run of this plugin, so no time
  here is a measurement. The 4-layer decompose took 688 s from submit to settled, against 785 s on 0.5.0's shared run.

| Run | Script | Result | Log |
|---|---|---|---|
| Decompose | [tools/acceptance-ming-layer.sh](../../../tools/acceptance-ming-layer.sh), `PLAN_SEEDS=` | **21 passed, 0 failed** | [layer/acceptance.log](layer/acceptance.log) |

Job bodies, settled jobs (`job-*.json`), the ledger and the GPP transcript (`layer/sessions/`) are beside the log.
Pictures and in-process outputs are on `/Volumes/DEV_VOL1/Evidence/ming-image-0.5.1/layer/`.

## Decompose (Ming-Image 0.2 Design-Layer), 21/0

**The same results as 0.5.0:**
- **The offer:** `image.decompose` offers `ming-image-layer` with `layer_count` up to 12 and `composite`.
- **Parity:** the Gaea-written 1024² poster into 4 layers plus the composite (seed 7, int8) matched `ming-inproc`
  pixel for pixel, all five files.
- **Sizes, plan, draft:** 1280×720 gives four 1280×720 layers. A 3-layer plan without `layer_count` gives 3 layers.
  Draft runs the 512 bucket and returns 1024².
- **Refusals:** `layer_count` 13 is 422 `out_of_limits`. A 3-layer plan with `layer_count` 4 is 400, and so is outputs
  without `layers`.
- **The transparent input:** the sticker's clear pixels stay clear in every layer.

### back_layer_translucent, with 0.5.1's measure

**The check.** On every decompose job, the transparent input's included, the job's warnings carry
`back_layer_translucent` exactly when both of these hold for the back-most layer Gaea returned:
- at least 5% of the input is at α ≥ 242;
- more than 10% of the layer is below α 0.95 (α ≤ 241), counting only the pixels where the input is at α ≥ 242.

That is the plugin's own measure. [tools/png-alpha-stats.swift](../../../tools/png-alpha-stats.swift) now reads it when
given the input (`input_opaque`, `soft_within`).

**The sticker is checked now, not just logged.** Gaea's normalizer caps every layer at the input's alpha after the
worker returns (`alpha_reapplied`). Under 0.5.0 that meant the layer Gaea returned wasn't the one the worker judged, so
the sticker was logged and not checked. 0.5.1's measure counts only pixels where the input is at α ≥ 242, and the cap
can't push a layer's alpha below 242 at those pixels. So the returned layer gives the same verdict the worker's did.

| Job | Back layer below α 0.95, whole layer | Input opaque | Below α 0.95 where the input is opaque | Warned |
|---|---|---|---|---|
| 4 layers, Gaea poster, seed 7 | 0% | 99.99% | 0% | no |
| 4 layers, 1280×720, seed 7 | 0% | 99.99% | 0% | no |
| **3-layer plan, poster-1024, seed 7** | **100%** | 99.98% | **100%** | **yes** |
| 4 layers, draft, seed 7 | 0% | 99.98% | 0% | no |
| **2 layers, transparent sticker, draft, seed 7** | 67.7% | 32.7% | **1.33%** | **no** (0.5.0 warned) |

- **The sticker:** the job carries only `alpha_reapplied`. Under 0.5.0 the same job carried `back_layer_translucent`
  too. Its back layer is translucent only where the input is clear: 1.33% of the opaque part, the same figure 0.5.0's
  layer gives with the new measure (`/Volumes/DEV_VOL1/Evidence/ming-image-0.5.0/layer/gaea-alpha/layers-1.png`).
- **The plan at seed 7** still warns, exactly as on 0.5.0. That is the case mlx-image found and the one the warning is
  for.
- **Where it lands:** in the job's top-level `warnings`, with nothing under `x-gaea.worker.warnings`. No host change was
  needed.

## Not run here

- **Generate:** 0.5.1 changes nothing on `image.generate` (the change is in `LayerPlugin.swift` only, and the golden's
  8 generate cases are byte for byte the same between GPP and in-process). 0.5.0's generate acceptance (29/0) stands.
- **Plan seeds 1–3:** `PLAN_SEEDS=` left them out, as in 0.5.0's committed rerun. None of them fired on 0.5.0, and on
  an opaque input the measure is unchanged. mlx-image's in-process check of 0.5.1 also had seeds 1–3 at 0%.
- **Conformance:** not rerun. The offer and the decompose results are 0.5.0's, which conformed (50/0/72).
- **bf16 and int4** decompose lanes: not run, as in 0.5.0.

## Tools

`ming-inproc` is the plugin repo's build at `b65ac85` (2026-12-14 07:28), the commit v0.5.1 is tagged on. Pixel parity
against the published worker on all five compared outputs is the evidence the two match.

## What changed in the scripts

- **`tools/png-alpha-stats.swift`:** an optional second argument, the job's input. With it the tool also prints
  `input_opaque` (the share of the layer's pixels where the input, sampled nearest to the layer's size, is at α ≥ 242)
  and `soft_within` (of those pixels, the share at α ≤ 241). That is the sampling `backLayerIsTranslucent` uses.
- **`tools/acceptance-ming-layer.sh`:** `translucent` takes each job's input and applies 0.5.1's rule. The transparent
  input (`job-alpha`) is in the checked loop. The script now expects 0.5.1 or later: run against 0.5.0, the sticker
  check fails, since 0.5.0 warns there.
