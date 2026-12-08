# Gaea 1.16.0: a question on image.describe (AB-A-0390), and launches macOS holds

vrmx-studio asked on 2026-12-07 to read a dress picture into its sewing-pattern schema with one call: a question to
Mage-VL, the answer as JSON (AB-A-0390). MES had no question on `image.describe`, so mlx-apps added one:
- media-engine-spec 0.19.0 (RFC 0014): the optional text input `question`; with it, `description` is
  `{answer, json?, language}`; `supports.question`; an empty question is 400; conformance test IMAGE-023.
- pixel-agency-normalizer 0.7.0: every describe offer states `supports.question`, and the question is sent as typed,
  with "Answer in the language with code X" when the language isn't English.

Gaea moves to both. Nothing else in the host was needed for the question: gaea-plugin-mage-vl 0.1.2 already reads the
text input `question` into the engine's prompt.

**Launches macOS held.** Building this release, after a reboot, every new launch that macOS had to assess was held
for about 45 minutes (21:20 to 22:05 on 2026-12-07): the process existed, never ran, and never exited.
`syspolicyd` was in an uninterruptible wait (`ps` state `U`) throughout and back to `Ss` afterwards; that it was
the cause is likely, not shown. A copied `/bin/sleep` in a scratch folder was refused at once, the same in a
`.gaeaplugin` layout was held, and the installed, notarized Mage-VL 0.1.2 worker launched normally. Gaea waited for
ever in two places:
- `WorkerProcess.start`: the 10 s hello timeout fired, but the task group also waits for the hello waiter, whose
  continuation nothing resumed. The timeout now releases the waiter, and a launch that times out is killed as Gaea's
  own stop (not a crash). `aRefusedLaunchFailsAtOnce` showed it: it hung before the change and failed at 10.08 s after.
- `GaeaUpdater.buildInfo`: `--version` on a staged or kept Gaea was read with `waitUntilExit`. It now waits at most
  60 s, kills the process and refuses the update. `UpdaterTests.anAppThatDoesNotAnswerIsRefusedAtTheTimeout` uses a
  1 s bound.

A demo worker from one of those held test runs was released at 22:05 with nobody reading its pipe. It aborted writing
its hello: GaeaPluginKit's stdout writer uses `FileHandle.write(_:)`, which raises on a broken pipe. That is the
kit's to harden (a worker whose host is gone should exit quietly), not this release's.

## Results

| Check | Build | Result | Record |
|---|---|---|---|
| Unit tests (`swift test`, `GAEA_TEST_SKIP_TRAP=1`) | local 1.16.0 | 147 tests in 27 suites passed; the updater's 10 tests with the new one passed | — |
| [tools/acceptance-describe-question.sh](../../../tools/acceptance-describe-question.sh), Mage-VL 0.1.2 from GitHub, vrmx-studio's step-2c dress picture | local 1.16.0 | **8 passed, 0 failed** | [local/acceptance.log](local/acceptance.log) |
| The same | 1.16.0 from GitHub (the published zip: digest checked, notarized and stapled) | **8 passed, 0 failed** | [released/acceptance.log](released/acceptance.log) |
| MES conformance 0.19.0 with the demo and Mage-VL from GitHub and `--origin http://127.0.0.1:5185` | local 1.16.0 | **61 passed, 0 failed, 63 skipped**; IMAGE-023 passes on Mage-VL. Mage-VL is added, so the counts aren't comparable to 1.15.1's 60/0/63 | [local/conformance/report.md](local/conformance/report.md) |
| Self-update of a scratch copy of local 1.16.0 to the published 1.15.1 and back (`gaea update 1.15.1`, `gaea update --rollback`) | local 1.16.0 | verified 1.15.1 (sha256, notarized, its `--version`), swapped and relaunched; rolled back to 1.16.0 the same way | — |

What Mage-VL answered (greedy, word for word `mage-vl-inproc`'s, the same on a second run):
- No question: the caption "A 3D-rendered character of a young girl in a blue dress with white accents.", alt text
  and seven tags, in 477 ms.
- "What colour is the dress? Answer with one word.": `navy blue`, in 380 ms.
- The schema question ([local/question-schema.txt](local/question-schema.txt)), in 1.46 s, `json`:
  `bodice` fitted, `neckline` round, `collar` yes, `sleeve` short puff, `cuff` yes, `waist_seam` yes,
  `sash_or_belt` yes, `skirt` A-line, `skirt_fullness` gathered, `length` below knee, `main_colour` navy blue.

The acceptance checks the answer's shape: every key asked, each value from its list. Whether the read of the dress is
right is vrmx-studio's to score. The picture stays on `/Volumes/DEV_VOL1/Evidence/Gaea-1.16.0/` and out of git.
