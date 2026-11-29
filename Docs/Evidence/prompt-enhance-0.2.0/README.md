# gaea-plugin-prompt-enhance 0.2.0: `text_only_tasks`, and the plugin on the fleet's mlx-swift 0.33 stack

2026-11-29, Mac Studio (Mac17,14, M5 Max, 128 GB, macOS 27.3). Released:
https://github.com/xocialize-code/gaea-plugin-prompt-enhance/releases/tag/v0.2.0 (`222fb5d`, signed and notarized by
CI; `prompt-enhance-0.2.0.gaeaplugin.zip` sha256 `845cf56f17da0be71ec4945633f6732110a33a58751173978408bcd30cb0625b`).

This is step 1 of AB-T-0496, the plugin's half of AB-A-0300's second ask. An edit's instruction is still not rewritten
through Gaea 1.10.0: its image normalizer (pixel-agency-normalizer 0.4.1) stops every edit before it asks the enhancer.
mlx-apps released the change as 0.5.1 the same day (AB-A-0303), so what is left is a Gaea release that pins it.

## What changed

- **The manifest states `text_only_tasks`** (GPP-1 §4.4, GaeaPluginKit 0.16.0): `["imageEdit"]` on `fibo2`, absent
  on the other six profiles. Gaea reads it from 1.9.1 (`GaeaPromptEnhancer.decision`).
- **The stack.** mlx-think tagged mlx-qwen-llm-swift 0.7.0 on 2026-11-19, which names `Quant.mxfp8` and `.nvfp4`, so
  the plugin could leave mlx-engine-swift 0.73.1.

  | Package | 0.1.3 | 0.2.0 |
  |---|---|---|
  | GaeaPluginKit | 0.3.0 | 0.16.0 |
  | mlx-engine-swift | 0.73.1 | 0.83.0 |
  | mlx-qwen-llm-swift | 0.6.2 | 0.7.0 |
  | mlx-swift | ml-explore 0.32.3 | xocialize 0.33.2, named at the root |
  | mlx-swift-lm | 3.32.3 | 3.33.0 |
  | prompt-enhance-kit-swift | 0.8.1 | 0.8.1 |

- **The engine is kept below 0.84.0.** Its contract (1.68.0) adds `Quant.int2`, and mlx-qwen-llm-swift 0.7.0 switches
  over `Quant` exhaustively (`QwenModel.swift`), so it doesn't build there. Read from the source, not built. Asked of
  mlx-think.
- **`min_gaea` 1.9.0** (it was 0.5.0). The released Gaea 1.9.0 and 1.10.0 both install the bundle; every run below
  was on 1.10.0.
- **The manifest against 0.1.3's** ([manifest-diff.txt](manifest-diff.txt)): the version, `min_gaea`, the engine's
  version and contract, and fibo2's `text_only_tasks`. Nothing else. The released manifest is byte for byte the
  local build's.

## Results

| Run | Result | Log |
|---|---|---|
| `scripts/check-plugin.sh`, the build folders hidden | passed; the bare worker finds no metallib | [check-plugin.log](check-plugin.log) |
| `scripts/golden.sh`: every profile greedy, the signed bundle over GPP against `prompt-inproc` | 8 passed, 0 failed | [golden.log](golden.log) |
| The enhancer's acceptance (Klein, Z-Image), local build through a stand-in, published Gaea 1.10.0 | 13 passed, 0 failed | [acceptance-profiles-standin.log](acceptance-profiles-standin.log) |
| The same, 0.2.0 from GitHub | 13 passed, 0 failed | [acceptance-profiles-github.log](acceptance-profiles-github.log) |
| Fibo's acceptance (`tools/acceptance-fibo-enhance.sh`, Fibo 0.3.0, 8 steps at 512²), local build | 13 passed, 0 failed | [acceptance-fibo-standin.log](acceptance-fibo-standin.log) |
| The same, 0.2.0 from GitHub | 13 passed, 0 failed | [acceptance-fibo-github.log](acceptance-fibo-github.log) |

The local build and the release gave the same Fibo caption ([caption.json](caption.json)) and the same picture.

## The texts moved, and one MOSS-Image prompt now fails greedy

`golden.sh` compares GPP with in-process on one build, so it can't see what the stack change did to the texts. Against
the 0.1.2 run's texts (`/Volumes/DEV_VOL1/Evidence/prompt-enhance-0.1.2/golden`): every greedy text differs except
fibo2's edit instruction, which is the same 80 characters. Each new text was read: the prose profiles give prose, the
three structured ones parse as JSON with the keys their models expect, and none carries thinking text.

**The first golden run was 7 passed, 1 failed** ([golden-water-cycle.log](golden-water-cycle.log)). The case was
MOSS-Image's "an infographic about the water cycle": on 0.2.0 the 9B's greedy layout is invalid twice ("items[0].text
must be nonempty text", then after the retry "items[5].bbox must have positive width and height"), so the prompt
goes as typed. Over GPP and in-process alike. On 0.1.3 the same greedy rewrite is valid at the first attempt.

Whether MOSS-Image layouts fail more often on the new stack, measured on the released 0.1.3 bundle and the 0.2.0
build with the kit's check host ([moss-sample-0.1.3.txt](moss-sample-0.1.3.txt),
[moss-sample-0.2.0.txt](moss-sample-0.2.0.txt), [moss-sample-water.txt](moss-sample-water.txt)):

| Sample | 0.1.3 | 0.2.0 |
|---|---|---|
| Six prompts, greedy | 6 enhanced, all at the first attempt | 5 enhanced, 1 failed (water cycle) |
| Six prompts at the profile's sampler (0.3), one seed each | 6 enhanced, 1 after a retry (water cycle) | 6 enhanced, 1 after a retry (water cycle) |
| Water cycle at the profile's sampler, five more seeds | 5 enhanced, 1 after a retry | 5 enhanced, 2 after a retry |

- The weak prompt is weak on both stacks, with the same first error. Through Gaea the profile's sampler runs, and
  there nothing failed in 11 runs on either bundle.
- The one outright failure is the greedy rewrite, which Gaea doesn't send. The samples are small: 17 runs a bundle.
- `golden.sh`'s MOSS-Image case is now "a menu board for a coffee shop with three drinks and prices", valid at the
  first attempt on both bundles; the script says why. A failed rewrite through Gaea sends the prompt as typed, with
  a warning.
- The profile's empty-text item is mlx-think's (prompt-enhance-kit-swift), and is asked of them.

## Times

On this Mac with nothing else on the GPU, from the recorded sessions.

| Step | 0.1.2 (2026-11-15) | 0.2.0 |
|---|---|---|
| One Fibo caption through Gaea (warm backbone, sampled at 0.2) | 79 to 93 s, 5,231 characters | 14.9 s, 3,107 characters |
| One Fibo caption in `golden.sh` (greedy, cold worker) | 48.8 s, 1,321 tokens | 15.1 s, 800 tokens |
| SenseNova's Render JSON in `golden.sh` | 100.0 s, 1,502 tokens | 28.6 s, 1,613 tokens |
| Fibo's edit instruction in `golden.sh` (23 tokens) | 2.6 s | 1.1 s |

The 9B decodes at about 54 tokens a second over whole calls, against about 22 before, and Fibo's caption is shorter.
What made the difference (mlx-swift-lm 3.33, mlx-swift 0.33, or a busier GPU on 2026-11-15) wasn't isolated.

## Not done

- **An edit's instruction rewritten through Gaea.** Fibo's edit still reports `needs_vision` (checked above, as
  expected, on Gaea 1.10.0). The normalizer's change is out as pixel-agency-normalizer 0.5.1 (AB-A-0303, 2026-11-29);
  it needs a Gaea release that pins it, then `tools/acceptance-fibo-enhance.sh` with `EDIT=enhanced`.
- **A run on Gaea 1.9.0.** The released 1.9.0 installs the bundle; no job ran on it.
- **SenseNova's, MOSS-Image's, Qwen-Image's and Mage-Flow's profiles through Gaea.** `golden.sh` covers their text
  over GPP; Klein's, Z-Image's and Fibo's ran through Gaea.
- **Whether the new texts make better or worse pictures than 0.1.3's.** Nothing here judged that.

The pictures and the full job files are on `/Volumes/DEV_VOL1/Evidence/gaea-plugin-prompt-enhance-0.2.0/`.
