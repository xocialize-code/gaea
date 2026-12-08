# Gaea 1.15.1: a plugin option listed where it runs, and reported when the model doesn't take it (AB-A-0388)

vrmx-studio found it on 2026-12-07 with gaea-plugin-sensenova 0.3.0:
- `image.edit`, `image.fill` and `image.extend` listed `x-sensenova.think`.
- An edit sent with it succeeded, and its output was byte for byte the same edit without it.
- No warning was given.

**The cause.** For an operation the image normalizer serves, `GaeaEngine.descriptors()` took the `x-` options of every
offer of the operation's models, whatever operation each offer was for. Generate's think became edit's. At run time
`GaeaModelHost` sends a worker only the options of the offer it calls, so think never reached the plugin. The
plugin's own `param_ignored` for think on an edit never ran.

**The change.**
- **Listing.** An Image operation lists only the options of the offers the normalizer calls for it
  (`GaeaEngine.callable`). That is the operation's own offers, and for fill, extend and erase also `image.fill` and
  `image.edit`, as the normalizer's operation table has it. MES refuses an extension an operation doesn't list
  (Base §6.2), so an edit with think is now 422 `unsupported_parameter` at submit.
- **Warning.** A plugin option the request sent that no model call took now gets a `param_ignored` warning naming it
  (`GaeaEngine.ignoredExtensions`), on every profile. An example is think sent to a distilled SenseNova model.
  - Only options some plugin offer declares count. Gaea's (`x-gaea.*`) and the normalizer's (`x-pixelagency.creative`)
    are used without a plugin taking them.
  - An option the worker already warned about isn't repeated.

## Results

| Check | Build | Result | Record |
|---|---|---|---|
| Unit tests (`swift test`, `ExtensionOfferTests` new) | local 1.15.1 | 147 tests in 27 suites passed | — |
| [tools/acceptance-extensions.sh](../../../tools/acceptance-extensions.sh), Z-Image and SenseNova 0.3.0 from GitHub | local 1.15.1 | **11 passed, 0 failed** | [local/acceptance.log](local/acceptance.log) |
| The same | 1.15.1 from GitHub (the published zip: digest checked, notarized and stapled) | **11 passed, 0 failed** | [released/acceptance.log](released/acceptance.log) |
| The same, `ONLY=offers` (no generate jobs) | 1.15.0 from /Applications | 4 passed, 2 failed: think listed on edit and fill, and the edit with it succeeded with no warning (the bug) | [before/acceptance.log](before/acceptance.log) |
| Each operation's options, 1.15.0 against 1.15.1 | both | the only difference is `x-sensenova.think` leaving `image.edit` and `image.fill`; Z-Image's `x-zimage.steps` and `x-zimage.guidance`, which its edit offer takes, stay on edit | [before/extensions.txt](before/extensions.txt), [local/extensions.txt](local/extensions.txt) |
| MES conformance 0.18.0 with the demo from GitHub and `--origin http://127.0.0.1:5185` | local 1.15.1 | **60 passed, 0 failed, 63 skipped**, as on 1.15.0 | [local/conformance/report.md](local/conformance/report.md) |

The acceptance's jobs, 512² at seed 42:
- `sensenova-u1-fast` with think ran in 7.5 s and warned `param_ignored` for `x-sensenova.think`.
- `sensenova-u1` with think and 8 steps ran in 20.5 s with no warning. The worker reported `x-sensenova.think: true`.
- `z-image-turbo` with `x-zimage.steps: 6` ran with no warning, at 6 steps.

The job records are on `/Volumes/DEV_VOL1/Evidence/Gaea-1.15.1/`.

## Not changed

- **One picture for SenseNova's edit.** `image.edit` says `max_inputs: 4` while SenseNova's edit takes one picture,
  refused when the job runs. The ask notes this for the list only. A per-model input limit in the descriptor is
  MES's to add.
- **Think on edit.** SenseNova-U1.5's think plans a text-to-image render, and its package has no planning pass for an
  edit.
