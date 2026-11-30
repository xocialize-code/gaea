# Gaea: the starter set

The design for AB-T-0731. **The operator accepted all six picks on 2026-11-30** (G-33, AB-D-0310). Built in Gaea
1.12.0; two things below were corrected while building, and are marked.
PixelAgencyEditor's area requires this before the editor's built-in model can go on Macs of 32 GB and more
(AB-A-0352, reply 3).

## Why

A new Gaea has no plugins, so it offers nothing. A client can't install one or configure Gaea, by decision (G-3,
G-17). The editor's first Generative Fill would find an engine with no fill model, and all it could say is "open Gaea
and add these two repo URLs".

## What the operator would see

On a Gaea with no plugins, a **Get Started** window:

- **Where the weights go:** the models root, the free space on its volume, and a button to change it.
- **What this Mac can hold:** the memory budget (three quarters of memory unless the operator set one).
- **The set,** each plugin with what it is for, what it downloads, and whether it fits:

  | Plugin | For | Bundle | Weights fetched now | Needs a budget of |
  |---|---|---|---|---|
  | FLUX.2 Klein 0.5.0 | Fill, Expand and Edit with a prompt; Generate | 12 MB | Klein 4B, 16 GB; Klein 4B one-step (draft Generate), 16 GB | 20.5 GB (a 32 GB Mac) |
  | Forge pack 0.2.2 | Remove, and Fill and Expand with no prompt | 88 MB | LaMa, 0.2 GB | 4.5 GB |

  The sizes are today's: release assets on GitHub, and the weights as `gaea starter add` downloaded them on
  2026-11-30 (16.1 and 16.0 GB, about four minutes each here). About 32 GB in all.
- **One button** adds them. It shows each plugin's install and each download's progress, then opens the console's
  Plugins page.

Each model's download has its own checkbox. The Forge pack's other models (upscale, matte, restore) and Klein 4B Base
(Generate at the standard tier) download on their first job, as today.

## The decisions

All six picks were accepted. Decision 2 is less a choice than a consequence of G-32.

| # | Decision | Decided | The other way | What the other way costs |
|---|---|---|---|---|
| 1 | What is in the set | **Klein and Forge.** On a budget under 20.5 GB, Forge alone, and the window says prompted Fill needs a 32 GB Mac | Add Z-Image on Macs that hold it (a 64 GB Mac), for Generate at the standard tier in seconds, not Klein Base's two minutes | 15 to 20 GB more to download, and a second rule about which Mac gets what |
| 2 | Where the list lives | **Compiled into Gaea, each entry pinned to our team.** A set plugin signed by anyone else is refused | A file on the site, changed without a release | Under G-32 any notarized plugin installs unheld, so whoever can change that file decides what gets installed |
| 3 | Where it shows | **A window of Gaea's own,** beside the console, also under the app menu | In the console's Plugins page, where "No plugins yet" is | That page is MESEngineUI's: an ask to mlx-apps and a wait, as the update banner was. It can move there later |
| 4 | The link's form | **`gaea://starter`,** a URL scheme Gaea registers | An https page on gaea.xocialize.com with an "Open Gaea" button | A browser tab between the editor and Gaea. The page is still worth having for a Mac with no Gaea: the editor can tell (no app answers the scheme) and open the download page |
| 5 | When the weights download | **With the set, on by default,** a checkbox for each model | On a model's first job, as today | The person's first Fill in the editor waits for 16 GB, with only a progress line to say why |
| 6 | A Gaea running headless | **`gaea starter` and `gaea starter add` on the command line.** The link then opens a small window that says so | The app drives the headless server through the operator socket | More to build and test for the operator least likely to want a window |

## How it would work

- **One piece in GaeaCore,** used by the window and the CLI alike.
  - **A preview** reads each set plugin's newest release that suits this Gaea, as `gaea plugins add` does. From the
    release's manifest and the live budget it says which lanes fit. From the models root it says which weights are
    already there (`GaeaHost.missingWeights`) and the free space.
  - **The add** installs each plugin through the plugin manager, with every check an add has today plus the team pin.
    Then it fetches the chosen models one at a time.
- **Fit follows the live budget,** not a constant: the operator can change the budget, and the charges are in each
  release's manifest.
- **Weight sizes aren't in a manifest.** The set would carry an approximate figure for each model it fetches, and the
  acceptance would check it against what was downloaded.
- **Fetching downloads and loads nothing** (corrected while building). I first wrote that a download-only step
  would need a change to the plugin protocol, and that the set would reuse `gaea plugins warm`. The protocol already
  has one, `materialize` (GPP-1 §3.2), which no host code used. The set uses it, as `gaea plugins fetch`:
  - it takes no memory beyond the worker and doesn't hold the GPU, so jobs run beside a download;
  - a first Fill then waits for a load, not for a download;
  - two Klein models on a 24 GB budget are no question, since neither is loaded.
- **Weights that read as there can be ticked again.** A folder for each source is all Gaea can see, and a download cut
  short looks the same. Ticking such a model checks it and finishes it.
- **The link carries nothing.** `gaea://starter` brings up the window; anything else after `gaea://` opens the
  console. It names no plugin and installs nothing, so a web page that opens it gets a window and no more.

  | Gaea is | The link |
  |---|---|
  | running as the app | brings the Get Started window forward. With plugins already installed, it shows what of the set is missing |
  | not running | macOS starts Gaea.app, which shows it |
  | running headless | macOS starts Gaea.app, which finds the running server (today it fails with "already running") and shows the two commands |
  | on another Mac | means nothing. That Mac's operator adds the set there |

- **Two windows on first launch.** The console opens on Plugins today, with "No plugins yet". Get Started would open
  in front of it, and closing it leaves the console as it is now.
- **For checking:** a `--snapshot` page of the window, and the operator commands under the CLI's two verbs.

## The exception this makes

A link is the first thing a client does to Gaea outside MES, so it is a decision of its own (G-33): **a client may
open Gaea's own window, and only that.** It still can't install, configure or read
anything, so G-3 and G-17 stand.

## What it doesn't do

- **A client never installs.** The person clicks in Gaea.
- **No list from the network** (decision 2).
- **It doesn't stop a prompted Fill from quietly running on LaMa** where Klein doesn't fit. On such a Mac the window
  says so, and AB-A-0359 is what lets a client see it.

## Acceptance

Corrected while building: the design promised a prompted Fill on Klein in a clean VM. The golden VM has 16 GB, so its
budget is 12 GB and Klein isn't offered there. The acceptance is two runs instead, and the VM is the small Mac.

- **On this Mac** (`tools/acceptance-starter.sh`), from the command line:
  - on an empty server, `gaea starter` offers both plugins and installs nothing; `gaea starter add --no-weights`
    installs both; `gaea plugins fetch` downloads LaMa and loads nothing;
  - on a models root the set filled, a Fill with a prompt and a draft Generate, neither naming a model, run on Klein;
  - on a 24 GB budget Klein is offered on its int8 lane;
  - on an 18 GB budget the set is Forge alone, adding Klein by id is refused, and a Fill with a prompt runs on LaMa
    and warns `prompt_ignored`.
- **In a clean VM** (`tools/acceptance-starter-vm.sh`; a development build on this Mac would compete with the
  installed Gaea for the scheme):
  - the first launch opens Get Started, which says Klein isn't offered on that Mac;
  - `gaea://starter` brings the window forward; a link with a query, and any other `gaea://` link, opens the console,
    and none installs anything;
  - the window's Add installs the Forge pack and downloads LaMa, and a Fill runs;
  - with Gaea not running the link starts it on Get Started; with Gaea running headless it starts a second copy that
    shows the commands and starts no server.
- **In unit tests:** a set plugin signed by another team is refused (`TrustTests.aPinnedAddTakesOnlyItsTeam`, on a
  stand-in release); a volume without the room is refused before anything downloads, and only `gaea://starter`
  itself is the link (`StarterTests`).
- The link's form is in the README and posted on AB-A-0352.
