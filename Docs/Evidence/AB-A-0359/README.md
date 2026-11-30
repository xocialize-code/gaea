# AB-A-0359 through Gaea: an offer says whether it uses the prompt

mlx-apps is adding `supports.prompt` to `image.fill` and `image.extend` offers (MES Image §2.1, set by
pixel-agency-normalizer). Its acceptance has three cases, read from the descriptors alone. The third is Gaea's to show:
at an 18 GB budget Klein fits no lane, and only Gaea has a budget.

`tools/acceptance-prompt-key.sh` runs the three through Gaea with the plugins from GitHub. It sends no job.

| Run | Gaea | Result | Log |
|---|---|---|---|
| Before the key exists, 2026-11-30 | 1.12.0 as released (media-engine-spec 0.15.0, pixel-agency-normalizer 0.5.1) | 4 passed, 5 failed: every check on the key fails, as it must | [before-1.12.0.log](before-1.12.0.log) |

## What the run before shows

- **The offers in each case are already what the acceptance expects.**
  - Forge only: fill and extend offer `lama-inpaint` alone.
  - Klein added: `klein-4b` and `klein-4b-base` beside it.
  - The same two plugins at 18 GB: `lama-inpaint` alone again, with both plugins installed.
- **No offer states `supports.prompt` yet**, so the five checks on the key fail.

## Why the 18 GB case is the Forge-only case to the normalizer

Gaea leaves a model that fits no lane out of what it hands the normalizer (`PluginOffers.isLive`, which calls
`fits(model, budget:)`). So at 18 GB the normalizer is never told Klein exists, and builds the same descriptors as with
the Forge pack alone. The case tests Gaea's budget, not a new path in the normalizer.

## Still to run

The same script on a Gaea that pins the releases answering AB-A-0359. It passes when all nine checks do.
