# AB-T-0495: Fibo 2.0's masked edit on image.fill and image.extend

Closes AB-T-0495 and AB-A-0299. Gaea's host half shipped in 1.11.0 (`supports.masked_edit`, GPP-1 §4.3, on
pixel-agency-normalizer 0.5.1). The plugin half is gaea-plugin-fibo2 v0.4.0 (`5c87b8d`), which declares the key on
both `image.edit` offers and reads the `mask` input (AB-A-0353).

**This acceptance is mlx-image's run, taken as Gaea's (AB-A-0353 offered it).** Gaea did not run a separate fill
check. 2026-11-29, Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3), the released Gaea 1.11.0 headless on its own
`GAEA_HOME`, Forge 0.2.2 beside it, int8 lane. The GPU was shared, so no time here is a measurement. Receipt AB-R-1226.

| Log | Plugin from | Model | Picture | Result |
|---|---|---|---|---|
| [acceptance-standin-turbo.log](acceptance-standin-turbo.log) | locally signed bundle, release stand-in | fibo-2-edit-turbo | 900×600 | 12 passed, 0 failed |
| [acceptance-standin-dev.log](acceptance-standin-dev.log) | the same bundle | fibo-2-dev, 50 steps | 900×600 | 11 passed, 0 failed |
| [acceptance-released-turbo.log](acceptance-released-turbo.log) | published v0.4.0, GitHub | fibo-2-edit-turbo | 900×600 | 11 passed, 0 failed |
| [acceptance-released-turbo-small.log](acceptance-released-turbo-small.log) | published v0.4.0, GitHub | fibo-2-edit-turbo | 200×200 | 11 passed, 0 failed |

Script: [gaea-masked.sh](gaea-masked.sh). In every run, a fill with a prompt, a fill without one and an extend
(300 px right) each ran on the named model with `model_params.masked_edit` true, no `model_fallback`, first attempt
kept. No pixel outside the mask changed (max difference 0), the extend kept the original's pixels, and an `image.edit`
with no mask stayed an ordinary edit.

**Not run:** the bf16 lane, Dev from the published zip (same commit as the local bundle), a soft mask, a picture over
1.1 megapixels, and a re-run on Gaea 1.13.0.

Full evidence (job bodies, pictures, GPP transcripts, in-process A/B): `/Volumes/DEV_VOL1/fibo2-masked-0.4.0/`.
