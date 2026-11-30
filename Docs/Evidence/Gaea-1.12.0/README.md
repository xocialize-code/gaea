# Gaea 1.12.0: the starter set (AB-T-0731, G-33)

A new Gaea opens on Get Started, which adds FLUX.2 Klein and the Forge processing pack and downloads their weights. A
client can open that window with `gaea://starter`, and can do nothing else. The design and its six decisions are in
[Docs/Gaea - Starter set.md](../../Gaea%20-%20Starter%20set.md).

All runs were on 2026-11-30, on an M5 Max (Mac17,14, 128 GB, macOS 27.3), with both plugins from their releases on
GitHub (FLUX.2 Klein 0.5.0, Forge 0.2.2). The pictures and the jobs' JSON are on
`/Volumes/DEV_VOL1/Evidence/gaea-1.12.0/`.

| Run | Build | Result | Log |
|---|---|---|---|
| On this Mac, from the command line (`tools/acceptance-starter.sh`) | this checkout's signed Release build | **21 passed, 0 failed** | [starter-local/acceptance.log](starter-local/acceptance.log) |
| In a clean VM: the window, the link, a second copy (`tools/acceptance-starter-vm.sh`) | the same build, copied in | **26 passed, 0 failed** | [starter-vm-local/acceptance.log](starter-vm-local/acceptance.log) |
| `gaea starter add` on an empty models root, both Klein downloads | a debug build | 16.1 GB and 16.0 GB, nothing loaded | [starter-add-full-download.log](starter-add-full-download.log) |
| Unit tests (`GAEA_TEST_SKIP_TRAP=1 swift test`) | this checkout | 133 passed in 23 suites | |
| The self-update, headless and as the app, and back (`tools/acceptance-update.sh`) | 1.11.0 → 1.12.0-rc.1, both from GitHub | **28 passed, 0 failed** | [rc1/update-from-1.11.0.log](rc1/update-from-1.11.0.log) |
| The clean-VM starter run again | 1.12.0-rc.1 from GitHub, CI-built and notarized | **26 passed, 0 failed** | [rc1/starter-vm.log](rc1/starter-vm.log) |
| A clean install (`tools/acceptance-clean-install.sh`) | 1.12.0-rc.1 from GitHub | **13 passed, 0 failed** | [rc1/clean-install.log](rc1/clean-install.log) |
| On this Mac again (`tools/acceptance-starter.sh`) | **1.12.0 as released**, from GitHub | **21 passed, 0 failed** | [released/starter.log](released/starter.log) |
| The installed server | `/Applications/Gaea.app`, 1.11.0 → 1.12.0 by `gaea update` | serves, its ten plugins kept, 1.11.0 kept for rollback, and it is the app that answers `gaea://` | |

1.12.0 is 1.12.0-rc.1 with its version bumped. The candidate was cut so the self-update from 1.11.0 ran before any
installed server could take the release: both launch paths now begin by asking the operator socket whether a Gaea is
already serving, and a relaunch after an update runs those lines first.

## What the runs showed

- **An empty server offers both plugins and installs nothing until asked.** `gaea starter` gave each with its release,
  its bundle size and its models' lanes ([a-empty.txt](starter-local/a-empty.txt)).
- **Weights download without loading.** `gaea plugins fetch` and the set's add use GPP's `materialize`, which no host
  code had used before.
  - After LaMa's download no worker was charged a model.
  - The two Klein downloads took 249 s and 247 s here, and the server's ledger showed 0.08 GB charged afterwards.
  - The figure compiled into the set, 16.1 GB a model, matched what was downloaded (16.1 and 16.0 GB).
- **On a models root the set filled, the first jobs run on Klein.** A Fill with a prompt ran on `klein-4b` and a draft
  Generate on `klein-4b-rdm`, neither naming a model. The GPU was shared, so the log's times aren't measurements.
- **A 24 GB budget gets Klein on its int8 lane** (22.7 GB), as a 32 GB Mac would.
- **An 18 GB budget gets the Forge pack alone.**
  - `gaea starter` says Klein needs a budget of 20.5 GB ([d.txt](starter-local/d.txt)); the add leaves it out and
    says why; adding it by id is refused.
  - A Fill with a prompt then runs on LaMa and warns `prompt_ignored`. That is the limit AB-A-0359 is for.
- **In the VM (16 GB, so a 12.9 GB budget):**
  - the first launch opened Get Started, which said Klein isn't offered on that Mac, read through accessibility;
  - `gaea://starter` brought the window forward. A link with a query, and `gaea://plugins/add`, opened the console,
    and none installed anything;
  - Add, pressed in the window, installed the Forge pack and downloaded LaMa, and a Fill ran on the guest's GPU;
  - with Gaea not running, the link started it on Get Started;
  - with Gaea running headless, the link started a second copy, which showed the commands to run and started no
    server in the running one's folder.

## What they didn't show

- **Klein in the VM.** The guest's budget can't hold it. The design had promised a prompted Fill on Klein in a clean
  VM; it was run on this Mac instead, and the design says so.
- **A real 32 GB or 24 GB Mac.** The budgets were set with `--budget-bytes`.
- **A second team's release of a set plugin**, end to end. `TrustTests.aPinnedAddTakesOnlyItsTeam` shows the refusal
  on the demo's stand-in release.
- **A volume without the room**, end to end. `StarterTests` shows the refusal on the preview.
- **1.12.0 itself in a VM.** The window, the link and the clean install ran on the candidate, which differs from the
  release by its version string only.
- **How a download ends when something waits on its worker.** Three paths in `Scheduler.fetch` have no test: a
  restart pending onto a new models root, a plugin update pending, and the worker dying mid-download (recorded as an
  idle worker's crash, with the download failing).
- **A second copy while the first is the app.** macOS hands the link to the running app, so this needs two copies of
  Gaea on one Mac. The second copy's window says the first "was started without a window", which would be wrong then.
- **A download cut short.** Gaea reads a model's weights as there when a folder for each source exists, so a half
  download looks done. The window lets such a model be ticked again, which checks and finishes it; that path was not
  staged.

- **An empty folder reads as weights that are there.** On the installed server LaMa's folder under the models root is
  empty, and `gaea starter` says "weights there". It is the same limit as the one above, in `GaeaHost.missingWeights`,
  which `gaea models` uses too. Not changed in this release.

## Found on the way

- **This checkout's build took the `gaea` scheme on this Mac** as soon as it was built with it: LaunchServices had
  `dist/Gaea.app` registered. It was unregistered (`lsregister -u`), and no app answered `gaea://` here before the
  release. This is why the link is tested in a VM. Each run that unpacked a 1.12.0 app here was unregistered
  afterwards, and `/Applications/Gaea.app` is now the one app that answers the scheme.
- **Before 1.12.0 a second Gaea opened the running server's database before it failed.** Both the app and
  `--headless` now ask the operator socket first.
