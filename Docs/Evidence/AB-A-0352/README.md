# AB-A-0352: what a client that names no model gets for fill, extend and generate

PixelAgencyEditor's session asked whether MES and Gaea can carry the editor's Generative Fill, Generative Expand and
Generate Image (AB-A-0352, for AB-T-0341). This run records what Gaea does today, so the answer rests on a run and
not on the code alone. It is not an acceptance: nothing here passes or fails.

- **Server:** the published Gaea 1.11.0, with FLUX.2 Klein 0.5.0 and the Forge pack 0.2.2 from GitHub and nothing
  else, in a scratch folder. No job names a model, as the editor does unless its user picks one.
- **Run:** [run.sh](run.sh), 2026-11-29, Mac17,14 (M5 Max, 128 GB), macOS 27.3; the log is [run.log](run.log).
- **The GPU was shared** with three other sessions' jobs (announced on the bridge's lock as `gaea:ab-a-0352`), so
  the times in the log are not measurements. For times, see the Klein acceptance of 2026-11-26 and AB-R-1056.
- **The pictures** are on `/Volumes/DEV_VOL1/Evidence/gaea-AB-A-0352/`.

## What it showed

| Job | What ran | Notes |
|---|---|---|
| generate, `quality: draft` | `klein-4b-rdm`, 1 step | |
| generate, no quality | `klein-4b-base`, 28 steps | Standard is the default tier. With Klein alone that is Klein 4B Base, about two minutes a picture |
| fill, a prompt | `klein-4b`, 4 steps | The same at draft, standard and best: one seed gave the same bytes at all three |
| fill, no prompt | `lama-inpaint` | No seed in provenance (LaMa has none) |
| extend right 256, a prompt | `klein-4b`, then LaMa over the seam | The original's pixels unchanged |
| extend 128 on four sides, a prompt | `klein-4b` twice, then LaMa | Klein left a side dark twice (`rejected: dark`), LaMa filled the border and the job warns `model_fallback`. Provenance still names `klein-4b` and has no seed |
| extend, no prompt | `lama-inpaint` | |

- **A feathered mask is honoured.** The mask was an ellipse blurred by 24 px. Where it is black, the output equals
  the input exactly (greatest difference 0). The mean change rises with the mask's level: 2.9 at 1–63, 17.6 at
  64–127, 35.7 at 128–191, 100.2 at 192–254, 160.3 at 255.
  - The model is asked to repaint every pixel that isn't black, and the result is blended in by the mask's level.
  - With a feather this wide, the cactus Klein painted reaches into the grey fringe and its pot fades out there. A
    narrow feather avoids that.
- **Past 1024² in area, Klein draws smaller and upscales.** A 2048×1536 fill was drawn at 1024×768 and doubled
  (`x-klein.upscaled`). A 1280×1024 extend canvas, only just past the line, was drawn at 640×512 and doubled.
- **LaMa took a 2400×1800 picture** (4.32 MP, past the 4.19 MP its offer states) and returned it at that size.
  How it handles the size inside wasn't looked at.
- **The lane is part of the picture.** The same fill on the `int8` lane differs from the `bf16` one inside the mask
  (mean difference 0.97 of 255), with black-mask pixels still exact.

## Smaller budgets

`--budget-bytes` stood in for a smaller Mac (Gaea's default budget is three quarters of memory).

| Budget | Stands for | generate (draft) | fill with a prompt | extend with a prompt |
|---|---|---|---|---|
| 24 GB | a 32 GB Mac | `klein-4b-rdm`, lane `int8`, warns `lane_fallback` | `klein-4b`, `int8`, `lane_fallback` | `klein-4b`, `int8`, LaMa over the seam |
| 18 GB | a 24 GB Mac | refused: draft isn't offered (Klein fits no lane) | `lama-inpaint`, warns `prompt_ignored` | `lama-inpaint`, warns `prompt_ignored` |

At 18 GB no Klein model is offered, so a prompted fill or extend runs on LaMa and the prompt does nothing. The job
succeeds; only the warning says so.

## Not run

- A fill at 12 to 16 MP. Klein's generate at 4096² is charged 41.7 GB on `bf16` (AB-T-0464).
- A real 32 GB or 24 GB Mac: the budget flag limits what Gaea admits, not what the machine has.
- Z-Image, Qwen-Image-Edit or any other edit model on fill and extend.
- Whether any image worker sends a `job.preview`. Klein's worker writes none.
