# Gaea 1.13.0: what ran, and whether an offer uses the prompt (AB-T-0729, AB-T-0739)

The first release on media-engine-spec 0.17.0 (RFC 0012) and pixel-agency-normalizer 0.6.0, which answer AB-A-0357,
AB-A-0358 and AB-A-0359 for PixelAgencyEditor (AB-A-0352). Gaea's part: it reports the quant that ran and the port's
licence for every model call (`GaeaEngine.attach`), puts the port's licence on every offer, and adopts the console's
update banner (AB-A-0305).

All runs were on 2026-11-30, on an M5 Max (Mac17,14, 128 GB, macOS 27.3), with the plugins from their releases on
GitHub. The GPU was announced on the fleet's lock and not held exclusively, so no time in a log is a measurement. The
jobs' JSON and pictures are on `/Volumes/DEV_VOL1/Evidence/gaea-1.13.0/`.

| Run | Build | Result | Log |
|---|---|---|---|
| An offer says whether it uses the prompt, three cases (`tools/acceptance-prompt-key.sh`) | this checkout's signed Release build | **9 passed, 0 failed** | [local/prompt-key.log](local/prompt-key.log) |
| What ran, in a result (`tools/acceptance-what-ran.sh`) | the same | **7 passed, 0 failed** | [local/what-ran.log](local/what-ran.log) |
| The starter set (`tools/acceptance-starter.sh`) | the same | **21 passed, 0 failed** | [local/starter.log](local/starter.log) |
| Fill offers (`tools/acceptance-fill-offers.sh`) | the same | **17 passed, 0 failed** | [local/fill-offers.log](local/fill-offers.log) |
| MES conformance 0.17.0 with the six G1 plugins (`tools/conformance-with.sh`) | the same | **47 passed, 0 failed, 75 skipped**; Base 0.1 and Image 0.1 conform | [local/conformance.md](local/conformance.md) |
| The same suite with the demo plugin and Kokoro added | the same | **83 passed, 0 failed, 39 skipped**; Base, Image, Audio and Mesh 0.1 conform | [local/conformance-audio-mesh.md](local/conformance-audio-mesh.md) |
| Unit tests | this checkout | 135 passed in 24 suites | |
| The prompt key again | **1.13.0 as released**, from GitHub | **9 passed, 0 failed** | [released/prompt-key.log](released/prompt-key.log) |
| What ran again | **1.13.0 as released** | **7 passed, 0 failed** | [released/what-ran.log](released/what-ran.log) |

## What the runs showed

- **The 18 GB case (AB-T-0739), which only Gaea can show.** With FLUX.2 Klein and the Forge pack both installed and an
  18 GB budget, fill and extend offer `lama-inpaint` alone and it states `supports.prompt: false`. The Forge pack
  alone reads the same. With Klein at the default budget, `klein-4b` and `klein-4b-base` state `true`.
  - Before the pins, on 1.12.0, the same script passed the four checks on which models are offered and failed the
    five on the key ([../AB-A-0359/before-1.12.0.log](../AB-A-0359/before-1.12.0.log)).
- **A result says what ran (AB-T-0729), with no `x-gaea` key read.**
  - A Fill with a prompt: `klein-4b`, `quant: bf16`, `port_license: MIT`. Under a 24 GB budget: `int8`, with the
    `lane_fallback` warning.
  - A Fill with no prompt: `lama-inpaint`, `fp16`, its port's licence.
  - Every offer of fill, extend, edit and generate carries its plugin's `port_license`, and `plan.model` does too.
- **Both shapes of a prompted Extend turned up, in each of two runs.**
  - To the right by 256 px, Klein left the border unpainted and LaMa filled it: `provenance.model` is `lama-inpaint`,
    `substituted_for` is `klein-4b` with no licence, there is no seed, and the job warns `model_fallback` and not
    `prompt_ignored`.
  - On four sides by 128 px, Klein painted it: `provenance.helpers` lists `lama-inpaint` with the role `seam`, its own
    quant and its own port licence.
  - Which job falls back isn't fixed, so the script accepts either shape for each and logs which ran.
- **Conformance's new tests pass through Gaea:** IMAGE-022 (every fill and extend offer states `supports.prompt`) and
  BASE-020 as reworded (a plan and a provenance may name different models only for a fallback).

## What they didn't show

- **A lane whose quant differs from its id**, through a job. TRELLIS.2's `bf16-lowmem` is the case; the code reads the
  lane's `resolved.quant`, and no 3D job was run here.
- **A helper other than the seam's** (the prompt enhancer's backbone, matte's segmenter) carrying a quant.
  `GaeaEngine.attach` reports every call's, and those two weren't run.
- **Video results.** Audio and Mesh results were validated against 0.17.0's schemas by the conformance run with
  Kokoro and the demo plugin; no video job was run. Their offers go through the same `attach`.
- **The update banner in the running app.** It was seen in a console snapshot of a build that called itself 1.11.0,
  with 1.12.0 as the newer release.
- **A real 24 GB Mac.** The budgets were set with `--budget-bytes`.
