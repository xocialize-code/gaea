# gaea-plugin-ming-image 0.5.0 through Gaea (AB-A-0375, AB-A-0354)

mlx-image released gaea-plugin-ming-image 0.4.0 (AB-A-0354, ming-image-swift 0.4.1) and 0.5.0 (AB-A-0375, `0bbe554`,
ming-image-swift 0.5.0 = `a020edf`), and checked both over GPP only (golden 13/13). This is Gaea's half: the published
v0.5.0 installed into a running Gaea by repo URL, live MES jobs through it, and conformance with it installed. 0.5.0
supersedes 0.4.0, so 0.4.0 was not run on its own.

- **What changed:** `ming-image` reads Ming-Image 0.2 Design (0.4.0). An image that isn't
  `x-ming.background: transparent` comes back opaque, with whatever the model left clear filled white.
- **What changed (0.5.0):** `ming-image-layer` reads Ming-Image 0.2 Design-Layer, and `image.decompose` gains the
  warning `back_layer_translucent`.
- **What didn't change:** model ids, lanes, footprints, options and limits.

Run 2026-12-04 on a Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3) with the released `/Applications/Gaea.app`
1.13.0, headless on scratch `GAEA_HOME`s under `/tmp/gm`, from GitHub (`REPO_FROM=github`), never touching the operator's
server on 17630.
- **Models root:** `/Volumes/DEV_VOL1/Models` (`MODELS`) for both acceptances. See "Weights" for what had to be put
  there.
- **The GPU was shared** with up to three other sessions' jobs (`bridge gpu status`), so no time here is a measurement.
  The 4-layer decompose took 785 s against mlx-image's 413 s over GPP, and the 1280×720 one 1,020 s against 280 s.

| Run | Script | Result | Log |
|---|---|---|---|
| Generate | [tools/acceptance-ming-image.sh](../../../tools/acceptance-ming-image.sh) | **29 passed, 0 failed** | [generate/acceptance.log](generate/acceptance.log) |
| Decompose | [tools/acceptance-ming-layer.sh](../../../tools/acceptance-ming-layer.sh) | **22 passed, 1 failed** (the failure was the script's, below; the check by hand passes) | [layer/acceptance.log](layer/acceptance.log) |
| Decompose, the committed script | the same, `PLAN_SEEDS=` | **20 passed, 0 failed** | [layer-rerun/acceptance.log](layer-rerun/acceptance.log) |
| Conformance | [tools/conformance-with.sh](../../../tools/conformance-with.sh) with the G1 plugins and `gaea-plugin-ming-image` | **50 passed, 0 failed, 72 skipped**; Base 0.1 and Image 0.1 conform | [conformance/conformance-open.txt](conformance/conformance-open.txt) |

Job bodies, settled jobs (`job-*.json`), ledgers and GPP transcripts (`sessions/`) are beside each log. Pictures and
in-process outputs are on `/Volumes/DEV_VOL1/Evidence/ming-image-0.5.0/`.

## Generate (Ming-Image 0.2 Design), 29/0

The plugin and Z-Image 0.2.2 were installed from GitHub. `ming-image` is offered on `image.generate` and isn't a default,
and a request naming no model still reaches Z-Image Turbo.

**Pixel parity.** Every image below matched `ming-inproc` pixel for pixel, on the same weights.
- The int8, int4 and bf16 lanes, poster at 1024², seed 42. bf16 is the first bf16 run of 0.2 that we know of: mlx-image's
  golden didn't run it.
- The terse poster.
- The transparent sticker.
- The full-bleed scene.

Other facts:
- A warm run repeats the bytes.
- 768×512 is drawn at 1248×832 and returned at 768×512.
- count 2 gives two seeds.
- `negative_prompt_ignored` is reported.

**Opaque requests come back opaque, with a white fill (0.4.0).**
- **The case:** "a poster for a jazz festival" at seed 3, int8, 1024². It was picked from six seeds probed in-process,
  of which seeds 3 and 4 had pure-white areas (45.8% and 0.95%).
- **What Gaea returned:** a PNG with no alpha channel, α = 255 everywhere, 45.81% of the frame exactly
  (255, 255, 255), and no background warning. Visually it is the poster card centred on white.
- **What was checked across requests:** all six images of opaque requests in the run (the poster, both 768×512 images,
  the terse poster, int4, bf16) are opaque.
- **What is inferred:** "left clear" is inferred, not seen. The flatten happens inside ming-image-swift
  (`MingNativeAlpha.flattenOverWhite`) before anything leaves the worker, so no tool here shows the alpha before it.
  Pure white over 46% of the frame, matching in-process to the pixel, is the evidence.

**Transparent backgrounds still work on 0.2.**
- `x-ming.background: transparent` gives native alpha at 1024², and at 768×512 resized by Gaea.
- The full-bleed scene comes back opaque with `background_opaque`, exactly as in-process does.
- `checkerboard` is refused.
- The old 3:2 seed note was 0.1's: on 0.2, seeds 7 and 8 both come back with alpha.

Times (shared GPU): cold 47.6 s from submit to settled, warm 31.6 s, int4 31.6 s, bf16 34.5 s.

## Decompose (Ming-Image 0.2 Design-Layer), 22/1, then 20/0

**Two runs.**
- **The first** (22 passed, 1 failed) ran plan seeds 1–3 as well.
- **The second** (20 passed, 0 failed) is the script as committed, with the alphacap path fixed and the transparent
  input logged rather than checked. It reran everything except the extra seeds, from GitHub, 2026-12-04 20:24Z. It
  repeated every result of the first, including `back_layer_translucent` on the seed-7 plan (1 of 4 decompositions).


**Offer and parity.**
- `image.decompose` offers `ming-image-layer` with `layer_count` up to 12 and `composite`.
- The Gaea-written 1024² poster into 4 layers plus the composite (seed 7, int8, 1024 bucket) matched `ming-inproc`
  pixel for pixel, all five files.

**Sizes, plans, draft.**
- 1280×720 gives four 1280×720 layers.
- A 3-layer plan without `layer_count` gives 3 layers.
- `quality: draft` runs the 512 bucket and returns 1024².

**Refusals.** `layer_count` 13 is 422 `out_of_limits`, a 3-layer plan with `layer_count` 4 is 400, and outputs without
`layers` is 400.

**The failure was the script's.** The transparent-input check was left with its relative path
(`../gaea-plugin-ming-image/scripts/alphacap.swift`), which doesn't resolve from a worktree, so `swift` couldn't open it.
Fixed in the committed script (`$PLUGIN_REPO`). The same check, run by hand on the layers this run returned, passes:
0 pixels above the input's alpha in either layer ([layer/alphacap-by-hand.txt](layer/alphacap-by-hand.txt)). The job
also warned `alpha_reapplied`.

### back_layer_translucent reaches the client

**The check.** On every decompose job, the job's warnings carry `back_layer_translucent` exactly when the back-most
layer Gaea returned has more than 10% of its pixels at α ≤ 241. That is the plugin's own measure, read by
[tools/png-alpha-stats.swift](../../../tools/png-alpha-stats.swift).

| Job | Bucket | Back layer below α 0.95 | Warned |
|---|---|---|---|
| 4 layers, Gaea poster, seed 7 | 1024 | 0% | no |
| 4 layers, 1280×720, seed 7 | 1024 | 0% | no |
| **3-layer plan, poster-1024, seed 7** | 1024 | **100%** (min α 3) | **yes** |
| 4 layers, draft, seed 7 | 512 | 0% | no |
| 3-layer plan, seed 1 / 2 / 3 | 1024 | 0% / 0% / 0% | no / no / no |
| 2 layers, transparent sticker input, draft | 512 | 67.7% after the normalizer's cap | yes, from the worker ([layer/alpha-backlayer-by-hand.txt](layer/alpha-backlayer-by-hand.txt)) |

- **Seed 7 matches mlx-image.** The plan at seed 7 is the case mlx-image saw it on over GPP (`dist/warn-check/plan.gpp`),
  and it fires through Gaea too, although the normalizer re-encodes the input.
- **Where it lands.** In the job's top-level `warnings`, which is what a client reads, and nothing is under
  `x-gaea.worker.warnings`. No host change was needed.
- **Seeds 1–3.** None of them fired.
- **The transparent-input job is logged, not checked.** pixel-agency-normalizer caps a decomposition's layers at the
  input's alpha after the worker returns (`alpha_reapplied`, `Decompose.swift`). So the layer Gaea returns isn't the one
  the worker judged, and the exact-when check doesn't apply to it.
- **A note for mlx-image, not a Gaea defect.** On a cut-out input the worker's own back layer came back translucent
  (the GPP transcript has the warning), presumably following the input's transparency. The normalizer then caps it at
  the input's alpha anyway. Either way that back layer can't be opaque where the input is clear, so the warning's advice
  ("another seed or draft quality") can't help: this job was already at draft, and mlx-image had said the warning never
  fires at 512. Asked on AB-A-0375.

## Conformance

`tools/conformance-with.sh` (port 17694, because another session's Gaea held the default 17690) against a fresh Gaea
1.13.0 on the default models store. Installed from GitHub: Z-Image 0.2.2, FLUX.2 Klein, Qwen-Image 0.2.2, Forge 0.2.3,
the prompt enhancer 0.2.1, Mage-VL 0.1.2 and Ming-Image 0.5.0
([conformance/plugins.txt](conformance/plugins.txt), [conformance/models.txt](conformance/models.txt)).

**Result.** 50 passed, 0 failed, 72 skipped, and Base 0.1 and Image 0.1 conform. The skips are profiles and features
none of these plugins offer: Audio, Video, Mesh, `image.locate`, streaming, and pairing in open mode.

**Ming-Image's part.**
- **Decompose ran on Ming.** `ming-image-layer` is the only `image.decompose` offer, so IMAGE-014, 015 and 016 ran on
  0.2 Design-Layer (int8). All three pass, and 4 layers recompose to the input with a mean absolute error of 2.44/255
  per channel (the composite's is 2.33/255).
- **Generate didn't.** `ming-image` is named-only, so no generate test ran on it.
- **Reruns.** None was needed: nothing failed, so no failure had to be traced to the plugin.

## Weights

**The task named `/Volumes/DEV_VOL1/Models`, but the 0.2 weights weren't there.**
- 0.2 Design and Design-Layer int8 and int4 were only in MLXEngine's default store (`~/Library/Application
  Support/MLXEngine/Models`, from mlx-image's golden).
- **Symlinks:** four were added, `models--mlx-community--Ming-Image-0.2-Design{,-Layer}-{8bit,4bit}`, pointing at the
  default store's folders, so that Gaea and `ming-inproc` both read DEV_VOL1. `gaea plugins fetch` reported each one
  already there.
- **bf16:** 0.2 Design bf16 existed nowhere. `gaea plugins fetch com.xocialize.gaea.ming-image ming-image bf16` from a
  scratch Gaea on DEV_VOL1 downloaded 49.8 GB in 769 s (46 GB on disk) before the runs, so no job waited on it.
- **Not downloaded:** Design-Layer bf16, since no decompose ran bf16.

## Tools

`ming-inproc` is the plugin repo's build of 2026-12-03 09:05. It contains the 0.2 Design and Design-Layer names, and
mlx-image's 0.5.0 golden (13/13 at 09:21) ran against it. A rebuild here failed on a Metal toolchain error, so it wasn't
rebuilt. Pixel parity against the published worker on every compared output is the evidence the two match.

## What changed in the scripts

Both scripts, for 0.5.0 and so they run from a worktree:

- **Paths:** `PLUGIN_REPO` replaces the hardcoded `../gaea-plugin-ming-image` for the plugin's helper scripts and
  fixtures. `PLUGIN_DIST` and `MING_INPROC` default under it. Relative defaults are from the repo's root, so pass them
  absolute from a worktree.
- **Models root:** `MODELS` gives Gaea and `ming-inproc` the same models root.
- **Token:** `GAEA_GITHUB_TOKEN` is kept when set. The scripts used to unset it, and anonymous GitHub allows 60 calls an
  hour.

The generate script:

- **Lanes:** `LANES` (default `int4 bf16`) lists the other lanes compared.
- **Opaque checks (new):** the terse poster at seed 3 is opaque, over 20% pure white and in-process pixel for pixel; and
  every image of an opaque request is opaque.
- **Seed note:** the 3:2 sticker seed note now says what 0.2 does.

The layer script:

- **Plan seeds:** `PLAN_SEEDS` (default `1 2 3`) runs the 3-layer plan at 1024 at more seeds.
- **Exact-when check (new):** `back_layer_translucent` must be present exactly when the back layer is translucent, on
  every decompose job.
- **Fetches:** the 1280×720 and draft outputs are now fetched for that check.

[tools/png-alpha-stats.swift](../../../tools/png-alpha-stats.swift) is new: one JSON line of a PNG's alpha and white
facts.

## Not checked

- **0.4.0:** not run on its own, since 0.5.0 supersedes it and `ming-image` is unchanged between them except the
  manifest notes.
- **New plan forms:** a layer named by a box (0–999 xyxy) and a character-parts plan, 0.5.0's new kinds of plan.
- **Other lanes on decompose:** its bf16 and int4 lanes. mlx-image's golden covers int4 at 512 over GPP.
- **Prompt enhancer:** its structured prompt, the README's other way to avoid the white surround. No enhancer was
  installed.
- **Times:** no time is a receipt. The GPU was shared throughout.
- **Ledger wording:** the generate ledger reports the worker "OVER its declaration": peak 50.14 GB against int8's
  32.30 GB. The same worker had run the bf16 lane (declared 57.60 GB) just before, so the peak is bf16's, judged against
  the current lane's declaration. That is the host's ledger wording, not a plugin overrun.
