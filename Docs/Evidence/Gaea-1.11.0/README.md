# Gaea 1.11.0: an edit's instruction rewritten, and `supports.masked_edit`

2026-11-29, Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3). Gaea on pixel-agency-normalizer 0.5.1 (it was 0.4.1);
media-engine-spec 0.15.0, mlx-engine-swift 0.83.0 and GaeaPluginKit 0.16.0 as in 1.10.0.

mlx-apps answered two asks with the normalizer's 0.5.1 (AB-A-0303: the enhancer decides whether an edit's instruction
is rewritten; AB-A-0299: fill and extend through an edit model's own mask). This release is Gaea's side of both:
AB-T-0496 steps 2 and 3, and the host half of AB-T-0495.

## What changed

- **The pin.** `pixel-agency-normalizer` from 0.5.1. Gaea built with no source change.
- **An edit's instruction can be rewritten.** Nothing in Gaea had to change for it: `GaeaPromptEnhancer.decision`
  has answered from a profile's `text_only_tasks` since 1.9.1, and the normalizer now asks it.
  - New: a profile no enabled plugin states any more answers `needs_vision` for an edit
    (`decision(unknownProfile:)`). The normalizer's own guard is gone, so a nil there would have sent the edit to the
    helper.
  - Tests: the normalizer's probe (`skip("edit", …, task: .imageEdit, always: true)`) for a profile with a text-only
    edit task, one whose edit task needs the picture, one with no edit task, and prompt-enhance 0.1.x's facts.
- **`supports.masked_edit` on an `image.edit` offer** (GPP-1 §4.3, the manifest schema, `tools/test_validator.py`).
  - `GaeaModelHost.card` sets the normalizer's `ModelCard.maskedEdit` from it.
  - `GaeaEngine.finishable` keeps such a model on `image.fill` and `image.extend` even when it also says
    `image_to_image`, and still takes it off `image.erase`, which goes by the marker.
  - **It is inert in this release.** No released plugin declares the key, so it was checked in unit tests only
    (`FillOfferTests`): the card's fact, the three operations, extend's inpainter rule. A fill by a real model waits
    for a plugin that declares it (gaea-plugin-fibo2, mlx-image's).
- **Scripts.** `tools/acceptance-prompt-enhance.sh` has a Klein edit (`EDITS=no` skips it before 1.11.0);
  `tools/acceptance-fill-offers.sh` takes Z-Image's latest release, not 0.2.1 by name;
  `tools/acceptance-fibo-enhance.sh` with `EDIT=enhanced` also runs the edit with `prompt_enhance` off and on.

## Results before the release, on the local Release build

Every plugin from GitHub; one run at a time. Another session had a Ming-Image worker on the GPU through all of
them, so no time here is a measurement.

| Run | Result | Log |
|---|---|---|
| `swift test` (again after the version bump) | 123 passed | |
| `tools/validate.py`, `tools/test_validator.py` | OK; 80 of 80 cases behave | |
| Fibo's acceptance with `EDIT=enhanced` and the switch on an edit (Fibo 0.3.1, prompt-enhance 0.2.0) | 17 passed, 0 failed (13 of 13 before the off and on checks were added) | [acceptance-fibo-enhance-local.log](acceptance-fibo-enhance-local.log) |
| The enhancer's acceptance with the Klein edit (Klein 0.5.0, Z-Image 0.2.2, prompt-enhance 0.2.0) | 16 passed, 0 failed | [acceptance-prompt-enhance-local.log](acceptance-prompt-enhance-local.log) |
| Fill offers (Z-Image 0.2.2 and 0.2.0, Klein 0.5.0, Forge 0.2.2) | 16 passed, 1 failed: the script's own check for Z-Image 0.2.1 by name, since fixed | [acceptance-fill-offers-local.log](acceptance-fill-offers-local.log) |
| Conformance, the six G1 plugins | 46 passed, 0 failed, 75 skipped: Base 0.1 and Image 0.1 conform | [conformance-local.md](conformance-local.md), [conformance-plugins.txt](conformance-plugins.txt) |

What the runs show:

- **Fibo's edit is rewritten.** "make the sky a deep red sunset" under `auto` ran as
  `{"edit_instruction":"Change the sky to a deep red sunset."}` (0.9 s on the 9B). The job reports it in
  `effective.instruction`, warns `prompt_rewritten` with `param: instruction`, lists `qwen3.5-9b` as a helper with
  the role `prompt_enhance`, and says `prompt_enhancement.outcome: enhanced`. `fibo-2-dev`'s offer on `image.edit`
  carries the normalizer's note about the rewrite.
- **The switch works on an edit.** `prompt_enhance: off` ran the instruction as typed with no call to the helper;
  `on` rewrote it.
- **The edit is drawn as before**: at 1024² for a 512² picture and returned at 512², as on 1.10.0.
- **Other models' edits go as typed.** A Klein edit under `auto` ran "make it night" unchanged and the helper wasn't
  called. Its report is now `no_instruction` (Klein's profile has nothing for edits); 1.10.0 said `needs_vision` for
  every edit.
- **`image.edit` declares `prompt_enhance` with Klein and Z-Image alone, as it did on 1.10.0** (their adapters'
  templates). My first version of that check assumed otherwise and failed; the first run's log is on DEV_VOL1
  (`prompt-enhance-local-first`).
- **Fill and extend are unchanged with the installed plugins**: Klein's fill changes only the masked area, its
  extend keeps the original's pixels, Z-Image is still not offered there, and conformance's IMAGE-001 and IMAGE-003
  pass.

## The published release

https://github.com/xocialize-code/gaea/releases/tag/v1.11.0 (`93ccaa8`; `Gaea-1.11.0.zip` sha256
`8fed55548b67fb65aa9f5b001f8f89a849c1e87513310608b9e66e586ce249e6`). Downloaded and checked: the checksum matches,
`spctl` says Notarized Developer ID, the staple validates, and the app reports 1.11.0.

Through the published app, every plugin from GitHub. Both runs were announced on the fleet GPU lock
(`bridge gpu announce --who gaea:acceptance`, AB-D-0307), which showed no other tenant when they started.

| Run | Result | Log |
|---|---|---|
| Fibo's acceptance with `EDIT=enhanced` (Fibo 0.3.1, prompt-enhance 0.2.0) | 17 passed, 0 failed | [acceptance-fibo-enhance-released.log](acceptance-fibo-enhance-released.log) |
| Fill offers, the fixed script (Z-Image 0.2.2 and 0.2.0, Klein 0.5.0, Forge 0.2.2) | 17 passed, 0 failed | [acceptance-fill-offers-released.log](acceptance-fill-offers-released.log) |

The enhancer's own acceptance and conformance ran on the local build only.

## Not done

- **A masked fill by a real model.** See above; AB-T-0495 stays open.
- **Conformance with every plugin** (`ALL=1`). The last full run is 1.9.0's.
- **Audio, Video and Mesh** weren't run; the normalizer serves Image only.

The pictures and job files are on `/Volumes/DEV_VOL1/Evidence/gaea-1.11.0/`.
