# Gaea: plan

| | |
|---|---|
| **Status** | Draft 0.9, 2026-10-28: decisions filed on the bridge (AB-D-0163…0185). **G0's exit tests pass** (AB-T-0353…0356 done; Gaea v0.1.1). **G1's work orders are filed** (AB-T-0363…0375). Asks answered: mlx-engine-swift v0.72.0 (AB-A-0206), MESKit v0.5.0 (AB-A-0207). AB-A-0208 added G-20 and its follow-ups (AB-T-0358…0362) |
| **Source** | [Gaea - Generative multimedia server](Gaea%20-%20Generative%20multimedia%20server.md) (the concept; "Quanos" was the working name before Gaea) |
| **Evidence** | [Plugin spike](../Spikes/plugin-exec/README.md): downloaded, signed executable plugins run real MLX jobs on the GPU (13 of 13 checks passed) |
| **Replaces** | The separate Pixel Agency Image Engine and Video Engine in `ml(x)/PixelAgency/Docs/Engines-PRD.md` |
| **Licence** | Open source, distributed on GitHub. Not sandboxed and not on the Mac App Store. |

Gaea is the production form of what the media engines have been building toward. It is **one MES engine for image,
audio and video**. Models are **plugins** that Gaea installs from GitHub, keeps up to date, and runs in their own
processes. Gaea itself does five jobs: the MES front end, the queue, memory, the plugin lifecycle and the UI. The
plugins do the generating.

---

## 1. Decisions

G-1 to G-19 were agreed on 2026-10-27: G-1 to G-9 came from the proposal, and G-10 to G-19 are the answers to the
open questions. G-20 was agreed on 2026-10-28 from mlx-apps' reply on AB-A-0208, and G-21 to G-23 answer the PRD's open
questions. G-24 to G-26 are G4's decisions, taken on 2026-11-01, and G-27 to G-31 are G5's, taken on 2026-11-05. G-32 is the operator's, taken on 2026-11-25, and G-33 on 2026-11-30. Each is filed on the bridge under
the `gaea` area; the Record column gives its id.

| ID | Decision | Why | Record |
|---|---|---|---|
| G-1 | **One engine, every profile.** Gaea serves the Image, Audio and Video profiles from one process tree on each Mac. | One scheduler sees all the memory. This replaces Engines-PRD OQ-2 ("one heavy engine per Mac") and OQ-7 ("one repo per engine"). | AB-D-0163 |
| G-2 | **A plugin is a signed executable bundle** (`.gaeaplugin`): a worker binary, its resources and a manifest. Gaea downloads it, checks it and runs it as a child process. | The spike proved this works: Developer ID with sealed resources, plus a kernel-enforced `launchRequirement`. Each plugin pins its own dependencies, including MLX. Adding a model needs no Gaea release. | AB-D-0164 |
| G-3 | **Gaea speaks MES and nothing else to clients.** There are no new verbs such as create or modify. Model-specific options go through MES's own channels (`model_params`, adapters, `x-` extensions), and Gaea passes them to the plugin unchanged. | MES compliance is the point, and those channels already carry LoRA and per-model options (Base §6.3, AB-D-0155). | AB-D-0165 |
| G-4 | **Plugins own the model-specific work. Gaea owns the profile-level work.** | This is the source document's split: Gaea runs the queue and memory, and the connector generates. See §3.3. | AB-D-0166 |
| G-5 | **Gaea owns the configuration database** (SQLite). A plugin gets a namespaced, versioned store through the plugin protocol and never opens the database itself. No job media or job state goes in it. | A plugin can't break another plugin's data or Gaea's. Gaea stays safe to restart (Engines G3). | AB-D-0167 |
| G-6 | **Distribution:** GitHub with Developer ID. Gaea and every plugin are notarized in CI. No sandbox, no App Store. | The spike measured what quarantine and Gatekeeper do; notarization also covers zips a user side-loads. | AB-D-0168 |
| G-7 | **Trust:** Gaea runs only plugins signed by our Team ID by default. Other teams join a trust list that the user approves. Loosened by G-32: a notarized plugin runs whoever signed it. | The install-time check and `launchRequirement` both read this list. | AB-D-0169 |
| G-8 | **Memory is governed at two levels.** Gaea runs a ledger across processes and decides which workers live. Inside each worker, MLXEngine still manages residency for that plugin's own models. | Killing a worker returns all of its memory: 5.12 GB in 65 ms in the spike. | AB-D-0170 |
| G-9 | **One shared folder for weights:** `~/Library/Application Support/MLXEngine/Models`, as today (ENG-13). Workers download weights through MLXEngine, on Gaea's command. | It keeps today's sharing with the ML[X] apps and Desktop. | AB-D-0171 |
| G-10 | **Plugin granularity:** one plugin per heavy model family, one processing pack for ForgeCore's small models, and one LLM plugin for prompt enhancement. | Q1 | AB-D-0172 |
| G-11 | **Repos:** a `gaea` host repo, a `gaea-plugin-kit` repo, and a `gaea-plugin-<family>` repo for each plugin. | Q2 | AB-D-0173 |
| G-12 | **No remote providers in Gaea.** Every plugin runs a local model. Apps that want a hosted API, such as Lightricks', implement it themselves. Engines-PRD VID-4 is dropped. | Q3 | AB-D-0174 |
| G-13 | **One GPU job at a time across all of Gaea** in v1. Small jobs may run alongside a heavy one only once that has been measured. | Q4 | AB-D-0175 |
| G-14 | **Gaea Lab is the reference client,** both for Gaea and for MES's client conformance. Anything worth keeping from Pixel Agency Lite moves into it, and then Lite is deprecated. Lite was the proving ground. | Q5 | AB-D-0176 |
| G-15 | **ML[X] Image Server retires when G1 exits.** | Q6 | AB-D-0177 |
| G-16 | **All access to the configuration database goes through Gaea.** It lives at `~/Library/Application Support/Gaea/gaea.sqlite`. No other app opens the file. | Q7 | AB-D-0178 |
| G-17 | **A Gaea server is configured on the server itself, in its own UI.** The operator API is local to that Mac and serves Gaea's console. Clients, Gaea Lab included, never configure a server; they speak MES only, so the spec gets no admin API. A `gaea` CLI on the same Mac covers status and logs. | Q8 | AB-D-0179 |
| G-18 | **Plugins are added by Git repo URL** in Gaea's UI, and each plugin, and each model in it, can be enabled or disabled. Gaea reads the repo's GitHub Releases for the plugin and its updates. A repo URL never grants trust: the bundle must still be signed by a trusted team (G-7), and a new team asks to join the trust list. | Q8 | AB-D-0180 |
| G-19 | **Several Gaea servers can share a LAN,** each focused on its own area (for example a video server and an image and audio server), or one server can serve its own Mac and the local network. Each server is configured and runs on its own. Clients discover servers over Bonjour and send each job to a server that offers the operation and model. | Q8 | AB-D-0181 |
| G-20 | **Pixel Agency Desktop keeps working without Gaea, and nothing Desktop links is retired until it has a home.** `ImageLibrary` gets its own repo. `ImageServerAPI` and `ImageServerModels` stay a library. The image normalizer's host half becomes an MLX-free library that Gaea and Desktop's built-in engine both link. The run workflow moves to a package that Gaea Lab and Desktop share. Desktop keeps its built-in ForgeCore engine and sends only scaling to Gaea. | Desktop depends on all four things the plan retires (AB-A-0208, reply #1). | AB-D-0182 |
| G-21 | **Apache-2.0** for Gaea, GaeaPluginKit and our plugins; each model keeps its own weight licence. | PRD OQ-1; as the engines were (D-2). | AB-D-0183 |
| G-22 | **v1 runs only plugins signed by our own team.** Other teams wait for G4's trust list; G-7's design stands. | PRD OQ-2 | AB-D-0184 |
| G-23 | **Lane fallback with a warning:** the default lane when it fits, else the largest smaller lane that fits, with a `lane_fallback` warning. A request naming a lane (`x-gaea.lane`) never falls back. | PRD OQ-3 | AB-D-0185 |
| G-24 | **Gaea updates itself by its own GitHub release path,** not Sparkle: the plugin installer's download, Developer ID check, sha256 and swap when idle, with rollback. Stable releases only; pre-releases are opt-in. | Plan G4 decision 1 (2026-11-01) | AB-D-0196 |
| G-25 | **The trust list is tested with an injected trust set;** a plugin from a real second team is the 1.0 exit's test. | Plan G4 decision 2 (2026-11-01) | AB-D-0197 |
| G-26 | **Quarantine after three crashes in ten minutes; 1.0 is a 24-hour soak** with hourly injected crashes and an update, and doesn't wait for MES 1.0. | Plan G4 decisions 3 and 4 (2026-11-01) | AB-D-0198 |
| G-27 | **AuK ships named-only, opt-in and non-commercial, with users' acceptance:** its required Qwen2.5-Omni encoder is research-only. | Plan G5 D-1 (2026-11-05) | AB-D-0209 |
| G-28 | **G5's MES change is asked of mlx-apps** and worked in its own session in media-engine-spec. | Plan G5 D-2 | AB-D-0210 |
| G-29 | **`audio.separate` is designed for music stems too;** G5 ships only AuK's three stems. | Plan G5 D-3 | AB-D-0211 |
| G-30 | **AuK's Mandarin edits never run on the int4 encoder:** they move to int8 with a warning, or are refused. | Plan G5 D-4 | AB-D-0212 |
| G-31 | **The MES change runs in parallel;** IndexTTS 2.5 and VoxCPM2 come first, and AuK follows MES 0.10. | Plan G5 D-5 | AB-D-0213 |
| G-32 | **A plugin runs when it is signed with a Developer ID and notarized by Apple, whoever its team is.** The trust list (G-7) is only for builds that aren't notarized: our own team's, and the teams the operator approves. An update signed by another team than the plugin it updates still waits for the operator. Gaea, its updates and the CLI stay pinned to our team. | The operator, 2026-11-25; loosens G-7 and G-18 | AB-D-0295 |
| G-33 | **A client may open Gaea's Get Started window with a link, `gaea://starter`, and only that.** The link carries nothing and installs nothing; the person clicks in Gaea. The starter set (FLUX.2 Klein and the Forge pack) is compiled into Gaea, and each entry is pinned to our team. | The operator, 2026-11-30, for PixelAgencyEditor's first run (AB-A-0352, AB-T-0731); an exception to G-3 and G-17, which otherwise stand. A list that could change without a signed release would decide what installs (G-32) | AB-D-0310 |

## 2. Architecture

```mermaid
flowchart LR
  C["MES clients<br/>Desktop · Gaea Lab · mes CLI · MCP agents"] -- "MES (one or more servers on the LAN)" --> KIT
  OP["Gaea console<br/>(on the server)"] -- "operator API<br/>(this Mac only)" --> PM
  subgraph Host["Gaea server (host app, no MLX)"]
    KIT["MESEngineKit<br/>REST · WS · SSE · MCP · spool · pairing · Bonjour"]
    NORM["Profile normalizers<br/>image · audio · video"]
    SCHED["Scheduler + governor<br/>queue · ledger · keep-warm · evict"]
    PM["Plugin manager<br/>repo URLs · install · verify · update<br/>enable/disable · trust"]
    DB[("gaea.sqlite<br/>plugins · models · enablement<br/>trust · settings · plugin stores")]
    UI["Menu bar + console<br/>MESEngineUI + Plugins page"]
  end
  KIT --> NORM --> SCHED
  PM --> DB
  SCHED -- "GPP (stdio JSON lines)<br/>+ spool files" --> W1
  SCHED --> W2
  SCHED --> W3
  subgraph Workers["Plugin workers (one process each)"]
    W1["z-image.gaeaplugin<br/>GaeaPluginKit + MLXEngine"]
    W2["forge-processing.gaeaplugin"]
    W3["ltx.gaeaplugin"]
  end
  Workers --> STORE[("Shared model store")]
  PM -. "GitHub Releases of each added repo" .-> GH["plugin repos"]
```

### 2.1 Host components

| Component | Responsibility | Built from |
|---|---|---|
| **MES front end** | Base protocol, jobs, spool, pairing, discovery, MCP | MESEngineKit, unchanged |
| **Profile normalizers** | Validate MES requests. Turn a MES operation and quality tier into a choice of model offer. Assemble `effective`, provenance, licences and warnings. Media handling shared within a profile. | `OperationTable`, `ImageNormalizer`, and the host half of `RunPlan` from pixel-agency-image-engine |
| **Scheduler and governor** | Run the queue: one GPU job at a time (G-13), affinity to the warm model, aging so nothing starves, cancel. Keep a memory ledger per worker. Decide keep-warm, unload and kill. Run multi-step plans, such as the prompt-enhance helper followed by the image model. | Engines-PRD ENG-3; `Residency.swift`; MLXServe's `MemoryGovernor` policy |
| **Plugin manager** | Add a plugin by Git repo URL (G-18). Read that repo's releases and check them for updates. Download, check sha256 and signature, install versions side by side, switch when idle, roll back. Enable or disable a plugin or model. Apply the trust list. | The spike's `PluginInstaller` and `UpdateChecker` |
| **Config DB** | Plugin repos and their versions, models, enablement, licence acceptances (replaces `enabled-models.json`), trust list, settings, LoRA registrations, presets, plugin stores. Only Gaea opens it (G-16). | New, with GRDB proposed |
| **UI** | Menu bar: start and stop, the running job, memory. Console: Queue, Models and System (memory summed across workers), plus a new **Plugins** page (add by repo URL, update, enable or disable, trust). Per-model settings forms come from descriptors through MESFormsUI, so **plugins ship no UI code.** All configuration happens here (G-17). | MESEngineUI, MESFormsUI |
| **Operator API and CLI** | Local to the server's Mac (G-17). It serves the console, and a `gaea` CLI on the same Mac for status and logs. Runs over a Unix socket that checks each caller's audit token. | MESEngineServer's operator API, grown; new CLI |

The host links **no MLX**. It reads manifests, schedules work and measures `phys_footprint`.

### 2.2 The plugin

```
<family>.gaeaplugin/Contents/
  Info.plist
  MacOS/<worker>                   GaeaPluginKit + model package(s), with MLX statically linked
  Resources/mlx-swift_Cmlx.bundle  the metallib (MLX finds it through the plugin's own main bundle)
  Resources/manifest.json          see §3.2
  Resources/…                      adapter catalogs, prompt profiles, defaults
```

- **GaeaPluginKit** is a new SPM package. It wraps one or more MLXEngine `ModelPackage`s into a worker:
  - the protocol loop;
  - the hello message and manifest;
  - downloading weights, preparing, running and reporting progress;
  - cooperative cancel;
  - unload;
  - memory reports;
  - plugin storage.

  A plugin author writes the model-specific normalizer and registration. Everything else comes from the kit.
- **Granularity (G-10):** a plugin is a unit of deployment and may hold several models:
  - one plugin per heavy model family (Z-Image, FLUX.2 Klein, Qwen-Image-Edit, LTX, …);
  - one **processing pack** for ForgeCore's small models (upscale, restore, fill, matte, segment);
  - one **LLM plugin** for the prompt-enhance backbones.
- **Releases.** A plugin repo publishes each version as a GitHub Release. The release carries the
  `.gaeaplugin.zip`, its sha256 and the manifest. Gaea needs only the repo URL to find the newest compatible
  release (`protocol` and `minGaea`).

### 2.3 Several servers on a LAN (G-19)

- **Each Gaea server advertises itself** over Bonjour (`_mes-engine._tcp`). Its descriptors list only the operations
  and models its enabled plugins offer. A video server, for example, advertises only `video.*`.
- **Servers don't coordinate with each other.** Each has its own plugins, queue and memory. A client that knows
  several servers chooses one for each job.
- **MESClientKit already discovers every server** (`EngineBrowser`), but it has nothing that chooses between them.
  It gains an **engine picker** for each job, which:
  - keeps only paired servers that offer the operation and the named model;
  - prefers a server that has the model resident and a short queue;
  - lets the app pin a server.
- **A single Mac** runs one Gaea server for itself and, optionally, the LAN (open mode on loopback, paired mode for
  the network, as the image engine does today).

## 3. Contracts to write first

### 3.1 Gaea Plugin Protocol (GPP) v1

The transport is JSON lines over stdin and stdout, which are private to the parent and child. Logs go to stderr and
end up in Gaea's log for each plugin. Media moves as **file paths in the job's spool folder**, never inside JSON. The
shared-memory route (IOSurface) for large frames is measured in G0 and adopted only if file paths turn out to be the
bottleneck.

| Direction | Message | Purpose |
|---|---|---|
| W→H | `hello` | protocol version, plugin id and version, pid, models, the manifest digest |
| H→W | `materialize {model}` | download weights only (needs the new MLXEngine API, §4) |
| W→H | `materialize.progress`, `.done`, `.error` | |
| H→W | `prepare {model, lane}` | load weights to resident |
| H→W | `run {job, operation, inputs: paths, params, model_params, adapters, output_dir}` | one job |
| W→H | `progress {stage, step, of}` · `chunk {path}` (streamed output, RFC 0002) · `result {outputs, effective, warnings}` · `error {code}` | |
| H→W | `cancel {job}` | cooperative cancel, through MLXEngine's user lane |
| H→W | `unload {model}` · `shutdown` | memory pressure, idle sweep, update switch, disable |
| W→H | `memory {resident, transient, phys_footprint}` | answers `memory?`, and is sent after each prepare and run |
| W↔H | `storage.get/put/delete/query {namespace, key}` | the plugin's own store in gaea.sqlite (G-5) |

Escalation when the host needs memory back: `unload`, then `shutdown`, then SIGTERM, then SIGKILL. A kill fails the
job and requeues it once; it never loses client media, because the client holds the inputs (ENG-10). A worker that
exits before its hello (for example a refused `launchRequirement`) fails at once, using a `terminationHandler`.

### 3.2 manifest.json

The manifest is generated at build time from the package code, so it can never drift from it:

- **Identity:** `id`, `version` (semver), `protocol`, `minGaea`, `team`, `repo`.
- **Models** (`models[]`), for each:
  - MLXEngine's `PackageManifest` serialized as it is. Licence, provenance, requirements, specialties and surfaces
    are already `Codable`.
  - **plus the configuration-level facts** that today exist only on a live config object:
    - each lane's quant and resolved footprint (persistent, peak transient and scaling, after `FootprintConfigured`
      hints are applied);
    - the `WeightSource` list;
    - `SelfMaterializing`.
- **Offers** (`offers[]`): the MES offers this plugin answers. Each gives the operation, model, quality tiers,
  parameter descriptors (which MESFormsUI renders), adapter slots, defaults, envelopes, prompt notes and channel
  clearance. **This turns mlx-image-runtime's catalog, now Swift code, into data.**
- **Settings** (`settings[]`): JSON-schema'd operator settings. These replace today's environment variables
  (`MLXIMG_FLUX3_SAFETY`, quant choices and so on), and Gaea renders them as forms.
- **Storage** (`storage`): a schema version and migration ids for the plugin's own store.

### 3.3 Who does what in a job

| Step | Gaea | Plugin |
|---|---|---|
| Validate against the MES profile | ✓ | |
| Choose the model offer (named, or by tier and content) | ✓ | |
| Admission and memory (start or warm the worker, evict others) | ✓ | |
| Helper sequencing (prompt enhance, then generate) | ✓ orchestrates | the LLM plugin rewrites the prompt |
| Model-specific mapping: snapping to the size grid, steps, masks, tiling, 16-bit handling, adapters | | ✓ |
| Run, progress, cancel | dispatch and relay | ✓ |
| `effective`, warnings | merges into the result | ✓ reports |
| Provenance, licence notices, spool, retention | ✓ | |

## 4. Changes to existing repos

The Ask column gives the bridge ask that carries each change to the area that owns the repo.

| Repo | Change | Ask |
|---|---|---|
| **mlx-engine-swift** | Export resolved lanes: a `Codable` `ResolvedLane` (quant, footprint split, weight sources) so the build can write it to manifest.json. Add a download-only `materialize(package:)`; today only adapters have one, and "download" goes through prepare and loads the model. Add `Codable` wire envelopes for each capability's request and response, with images as file references. Stream `PreparationMonitor` and `RunMonitor` events out. Take a host-assigned budget per worker, and its cache and wired limits. Move the governor's *policy* into an MLX-free target so the host can share it. The registry doc becomes generated from plugin manifests. | AB-A-0206 (blocks AB-T-0354) |
| **media-engine-spec (MES, MESKit)** | Publish **Audio 0.1**, which means accepting RFCs 0001, 0002 and 0003 and deciding A-1, A-2, A-4, A-6, A-8 and A-9. Write Base time conventions (A-5), then draft **Video 0.1** from MES-PRD's five operations, with no remote-provider disclosure (G-12). In MESEngineUI: a Plugins page (repo URLs, enable and disable); the System page sums worker footprints (`SystemMonitorStore` reads only its own process today); `EngineModel` gains plugin, version and update fields; download without load. `ModelEnablement` moves to a database-backed store. **MESClientKit** gains the engine picker for several servers (§2.3, G-19). The README names Gaea and Gaea Lab as the reference engine and client (G-14). | AB-A-0207 (blocks AB-T-0355) |
| **mlx-image-runtime** | Split into plugins. Each generative catalog entry becomes `offers[]` data in its plugin's manifest; environment-variable variants become `settings[]`. `ModelRunner` is the seam: a host-side `WorkerRunner` takes `EngineRunner`'s place. `ImageServerAPI` and `ImageServerModels` stay a library product, because Desktop links them (G-20). | AB-A-0208, at G1 exit |
| **pixel-agency-image-engine** | The host half (`OperationTable`, `ImageNormalizer`, the host side of `RunPlan`) becomes an MLX-free library that Gaea's image normalizer and Desktop's built-in engine both link (G-20, AB-T-0359). The model half of `RunPlan` moves into the plugins. `Residency` becomes the scheduler's policy. Once Gaea passes the Image conformance suite at parity, the rest of the repo is frozen, following the OQ-6 precedent. | AB-A-0208, at G1 exit |
| **pixel-agency-lite** | `PixelAgencyRun` and `PixelAgencyRunUI` move to a package repo that Gaea Lab and Desktop both link (G-20, AB-T-0360). The result views and MESClientKit wiring move into Gaea Lab. Then Lite is deprecated (G-14), with a store sunset if it is on the Mac App Store (AB-T-0361). | AB-A-0208, at G1 exit |
| **ML[X] Image Server** | Retires when G1 exits (G-15): archived and kept readable, not deleted. `ImageLibrary`, which Desktop builds from its `ImageServerKit`, first moves to a repo of its own (G-20, AB-T-0358). | AB-A-0208, at G1 exit |
| **ForgeCore, ForgeOptimizerKit** | Packaged as the processing-pack plugin. Desktop keeps its built-in ForgeCore engine (D-13/D-19) and sends only scaling through MES to Gaea (D-20, G-20). | AB-A-0208 |
| **prompt-enhance-kit, mlx-qwen-llm-swift** | The LLM plugin. Prompt profiles stay with the enhancer, inside the plugin; Gaea decides when to call it. | none yet (G1) |
| **Model packages** (z-image-swift, flux2-klein-swift, …, ltx-2-mlx-swift) | No change to the package itself. A plugin repo for each family (`gaea-plugin-<family>`, G-11) depends on the package plus GaeaPluginKit. Its CI builds, signs, notarizes and publishes releases. | none needed |
| **Pixel Agency PRDs** | Done 2026-10-28 (`ml(x)/PixelAgency` d13673f): Engines-PRD is marked superseded, VID-4 dropped (G-12), Lite-PRD closing out (G-14), and G-1 to G-19 are in the README log. Still to come: a Gaea PRD replaces Engines-PRD, and Desktop-PRD points at Gaea and its server picker (AB-T-0362). | AB-A-0208 |
| **pixel-agency-desktop** | Works without Gaea (G-20). Onboarding gains a "find a Gaea server or get Gaea from GitHub" step on MESClientKit's engine picker. The shared weights folder needs a user-selected bookmark (AB-A-0174). See AB-T-0362. | AB-A-0208 |
| **AgentBridge** | Done 2026-10-27: the `gaea` area is on the roster (`areas.json` and D1), and G-1 to G-19 are AB-D-0163 to AB-D-0181. | done |

## 5. Phases

The image phase comes first, then audio, then video, as the source document asks. Spec work for each later profile
starts while the phase before it is being built.

**G0. Foundations** (started 2026-10-27; exit tests pass 2026-10-28)
- **Done:** decisions G-1 to G-20 filed, and the `gaea` area on the bridge roster. GPP v1 and the manifest schema
  (AB-T-0353): [spec/GPP-1.md](../spec/GPP-1.md), with schemas, fixtures and a validator (69 of 69 negative cases).
- **Asks:** AB-A-0206 to mlx-engine (GPP needs a manifest lane export, download-only materialize, wire envelopes
  and monitor events) gates the kit. AB-A-0207 to mlx-apps (MESKit's Plugins page, multi-process System page and
  enablement store) gates the host. AB-A-0208 to mlx-apps covers the doc changes now and the retirements at G1 exit.
- **Work orders:** AB-T-0353 (GPP v1 and the manifest schema) blocks AB-T-0354 (the kit and template repo), which
  blocks AB-T-0355 (the host skeleton) and AB-T-0356 (the measurements).
- Gaea PRD: [draft 0.2](Gaea%20-%20PRD.md), open questions decided (replaces Engines-PRD).
- GaeaPluginKit and a plugin template repo whose CI publishes releases. **Done (AB-T-0354):** kit v0.1.1;
  [demo v0.2.1](https://github.com/xocialize-code/gaea-plugin-demo/releases/tag/v0.2.1) notarized and accepted by Gatekeeper.
- The Gaea host, grown out of the spike: MESEngineKit, a mock normalizer, the scheduler, the plugin manager (repo
  URLs, enable and disable), gaea.sqlite, the local operator API and CLI, a minimal console. **Done (AB-T-0355,
  v0.1.0):** both exit tests pass on the demo's GitHub releases; see
  [Evidence/AB-T-0355](Evidence/AB-T-0355/README.md).
- A notary profile and a CI signing pipeline. **Local: done** with the fleet's `mlx-notary` profile. **CI:** the
  workflow is ready but needs the four signing and notary secrets (gaea-plugin-demo README, "CI secrets").
- **Measurements:** **Done (AB-T-0356)**, Release, M5 Max; see §6.1 and
  [Evidence/AB-T-0356](Evidence/AB-T-0356/README.md).
  - a worker's baseline footprint after MLX starts: 146 MB;
  - a real model's cold start through a worker, against in-process: Z-Image Turbo int4, 12.52 s against 12.59 s;
  - spool throughput for 4K images and 1080p frame batches: files are enough, no IOSurface.
- **Exit:**
  - the Base conformance suite passes against Gaea with a demo plugin;
  - a plugin added by repo URL installs, updates, rolls back, and enables and disables.
  - **Both pass** (AB-R-0621, AB-R-0622). AB-T-0363 (eviction, requeue-once and lane fallback with real workers)
    was carried into G1 and passed there with Z-Image's lanes.

**G1. Image** (exited 2026-10-29, AB-T-0375)
- The image normalizer, ported.
- Plugins: Z-Image, FLUX.2 Klein, Qwen-Image-Edit, the processing pack (LaMa and MI-GAN, NERVE, RealPLKSR, HEART,
  BiRefNet, SAM 2.1 and EdgeTAM, the restore models), and the LLM plugin for prompt enhancement.
- The cross-process governor and the Plugins page.
- Research models follow as opt-in, named-only plugins: SenseNova, Mage-Flow, Qwen-Image 2.1, FLUX 3 Klein, MOSS-Image.
- **Gaea Lab** (G-14): the reference client, on MESClientKit and MESFormsUI. It covers App → SPM → Gaea → model →
  LoRA, starting from what is worth keeping in Lite, and it grows with each profile. It replaces Lite as the client
  the MES client conformance suite runs against.
- **MESClientKit's engine picker** (G-19).
- **Work orders** (filed 2026-10-28; `blocks` edges on the bridge):
  1. AB-T-0364 (P1): the host runs plugins' MES offers end to end, with real images from the spool, and the models
     root becomes a setting. **Done** (Gaea 0.2.0, demo 0.3.0's `demo-gradient`): see
     [Evidence/AB-T-0364](Evidence/AB-T-0364/README.md).
  2. AB-T-0365 (P1): gaea-plugin-z-image, with int4, int8 and bf16 lanes. It is the first real plugin. **Done**
     ([v0.1.0](https://github.com/xocialize-code/gaea-plugin-z-image/releases/tag/v0.1.0), on GaeaPluginKit 0.2.0):
     through Gaea, Turbo's 1024² image is byte for byte the in-process one, at 11.46 s against 11.47 s; see
     [Evidence/AB-T-0365](Evidence/AB-T-0365/README.md).
  3. AB-T-0363 (P1): eviction, requeue-once and lane fallback, tested with Z-Image's lanes and the demo. **Done**
     (Gaea 0.2.1, under a 44 GB budget): an idle worker is evicted both ways; a SIGKILLed run is requeued on a new
     worker and gives the same bytes; a bf16 default falls back to int8 with `lane_fallback`, and a named bf16 is
     refused `no_capacity`. Idle workers were charged their peak, which over-evicted (fixed in AB-T-0371). See
     [Evidence/AB-T-0363](Evidence/AB-T-0363/README.md).
  4. Plugins:
     - AB-T-0367: FLUX.2 Klein. **Done**
       ([v0.1.0](https://github.com/xocialize-code/gaea-plugin-flux2-klein/releases/tag/v0.1.0)): Klein 4B and 4B Base,
       generate and multi-reference edit (Gaea's default editor), byte for byte the in-process images, warm 6.32 s
       against 6.30 s at 1024² bf16; see [Evidence/AB-T-0367](Evidence/AB-T-0367/README.md);
     - AB-T-0368: Qwen-Image-Edit. **Done**
       ([v0.1.1](https://github.com/xocialize-code/gaea-plugin-qwen-image/releases/tag/v0.1.1), with Gaea 0.2.2):
       Qwen-Image-Edit 2511 (bf16, 63 GB) and Qwen-Image Flash (int8, 31.6 GB) in one plugin, byte for byte the
       in-process images; the edit is slow, about 27 s a step with two references (AB-A-0214). See
       [Evidence/AB-T-0368](Evidence/AB-T-0368/README.md);
     - AB-T-0369: the processing pack on ForgeCore. **Done**
       ([v0.1.1](https://github.com/xocialize-code/gaea-plugin-forge/releases/tag/v0.1.1), Gaea 0.4.1): fourteen models in one
       worker (2.51 GB with all loaded), every call byte for byte ForgeCore's in-process output; with every G1 plugin,
       conformance passes 35 open and 38 paired, upscale and matte included. See
       [Evidence/AB-T-0369](Evidence/AB-T-0369/README.md);
     - AB-T-0370: the LLM prompt enhancer. **Done**
       ([v0.1.0](https://github.com/xocialize-code/gaea-plugin-prompt-enhance/releases/tag/v0.1.0), Gaea 0.5.0): Qwen3.5 4B and
       9B behind prompt-enhance-kit's profiles as the `x-gaea.prompt.enhance` helper; Gaea calls it only when a profile's
       decision says so; every profile's greedy rewrite is the in-process text; with every G1 plugin, conformance passes
       37 open and 40 paired. See [Evidence/AB-T-0370](Evidence/AB-T-0370/README.md).
  5. AB-T-0366: the normalizer library (AB-T-0359) replaces the mock, and the Image conformance suite passes. **Done**
     (Gaea 0.4.0 on pixel-agency-normalizer 0.1.0): each model call runs as a plugin's offer (`GaeaModelHost`); with
     Qwen-Image, Z-Image and Klein installed, Base and Image conform open and paired, and the mock is deleted. Upscale,
     matte and enhance_prompt wait on AB-T-0369 and AB-T-0370. See [Evidence/AB-T-0366](Evidence/AB-T-0366/README.md).
  6. AB-T-0371: the cross-process governor, on mlx-engine's MLX-free policy (AB-T-0357). **Done** (Gaea 0.3.0 on
     mlx-engine-swift 0.73.0's `MLXMemoryPolicy`): idle workers are charged what they hold, not their peak; three
     plugins (160 GB declared) under a 70 GB budget, with no OOM and every eviction logged with its reason. See
     [Evidence/AB-T-0371](Evidence/AB-T-0371/README.md).
  7. AB-T-0372: Gaea Lab, the reference client. **Done** (Gaea Lab 0.1.0, notarized; `Apps/GaeaLab`)
     - **Build:** Lite's workflow (pixel-agency-run) over an `EnginePool` of every server, routed by MESClientKit's
       `EnginePicker`, with a LoRA panel and `lab-run`.
     - **Results:** App → Gaea → model → LoRA works. Six jobs across two servers with different plugins each reached
       the right one. Client conformance passes 11 of 11 against `lab-run`.
     - **Fixed on the way:** two servers on one Mac shared an engine id; Gaea 0.7.1 keeps one per install.
     - See [Evidence/AB-T-0372](Evidence/AB-T-0372/README.md).
  8. AB-T-0373: TierBench parity with pixel-agency-image-engine v0.9.1. **Done** (Gaea 0.5.0, Release):
     - **Outputs:** every seeded output is byte-identical to v0.9.1's. That's 441 from TierBench and 12 seeded edit,
       fill and generate jobs.
     - **Times:** every warm median is within 0.95–1.08 of v0.9.1's.
     - **Exceedances:** two single first-use samples, each with its cause named.
     - **Routing:** each tier picks the same model, except best erase, which waits on Mage-Flow (AB-T-0374).
     - **Not served yet:** relight, colorize, describe, score, DRUNet and four upscalers, which no G1 work order
       covers.

     See [Evidence/AB-T-0373](Evidence/AB-T-0373/README.md).
  9. AB-T-0377 (P1): the coverage that parity found missing, as plugins. **Done** (Gaea 0.6.0, 513c465)
     - **Operations:** relight (CIDNet), colorize (DDColor), describe (Mage-VL) and score (SigLIP2).
     - **Models:** DRUNet and BOPBTL restore, and the Nacre, VOSR2 and Anime4K upscalers.
     - See [Evidence/AB-T-0377](Evidence/AB-T-0377/README.md).
  10. AB-T-0378 (P1): adapters. A LoRA is an adapter on a base model, not a plugin. **Done** (Gaea 0.7.0)
      - **Contract:** GPP-1 §3.3, §4.3 and §4.8. An offer's `adapter_support`, shipped adapters' pinned sources in
        `adapters_meta`, and `run.adapters` carrying kind, format and source.
      - **Adding one:** `gaea adapters add <hf-url> --model <id>`, or Settings › Adapters. Gaea pins the commit,
        sha256 and licence, and keeps the registration in gaea.sqlite. Unknown, research and gated licences are opt-in.
      - **Plugins** (AB-T-0381, kit 0.5.0): Qwen-Image 0.2.0 ships v0.9.1's 27 Flash adapters, and Klein 0.2.0 its 7.
      - **Parity:** all 34 are byte-identical to v0.9.1, with median times 1.00.
      - **Conformance:** 40 open and 43 paired, with BASE-013, BASE-029 and IMAGE-013 passing.
      - See [Evidence/AB-T-0378](Evidence/AB-T-0378/README.md).
      - **Found on the way:**
        - AB-T-0382: CI builds no metallib, so plugins release locally.
        - AB-T-0383: a Klein edit on a large input differed from v0.9.1, with or without adapters. **Done**: Klein
          0.2.1 and the host send no size for an edit that asks none, as v0.9.1 does; 8 of 8 and Qwen Edit
          byte-identical on a 2040×1356 photo. See [Evidence/AB-T-0383](Evidence/AB-T-0383/README.md).
  11. AB-T-0375: the exit gate, which gives AB-A-0208 the go for the retirements. **G1 exited 2026-10-29**: every
      exit test passes (receipt AB-R-0656), and AB-A-0208 has the go for the freeze, Lite's deprecation and the Image
      Server's retirement, which mlx-apps carries out:
      - **Conformance:** open 40 and paired 43, none failing, with every G1 plugin.
      - **Parity:** byte-identical across AB-T-0373, AB-T-0377, AB-T-0378 and AB-T-0383.
      - **Clients against Gaea:** Lab (11 of 11 client conformance), and Desktop's own ticket runner (4 of 4 across
        two servers).
      - **Two servers:** six jobs each routed to the right one.
      - See [Evidence/AB-T-0375](Evidence/AB-T-0375/README.md).
  12. AB-T-0374 (P3): the research plugins, with research licences authorized (2026-10-29). They are not on the exit
      path.
- **Weights:** the image models are in MLXEngine's store, `~/Library/Application Support/MLXEngine/Models`, which
  is Gaea's default models root. The bulk model cache moved to `/Volumes/DEV_VOL1/models` on 2026-10-28. Never
  download weights onto the Satechi volume.
- **Exit:**
  - the Image conformance suite passes;
  - TierBench parity with pixel-agency-image-engine at 0.9.x;
  - Gaea Lab and Desktop run against Gaea;
  - Gaea Lab sends jobs to two Gaea servers on the LAN with different plugins, and each job reaches the right one;
  - Desktop's dependencies have homes first (G-20): AB-T-0358 to AB-T-0362 are done;
  - the old engine is frozen;
  - Lite is deprecated and ML[X] Image Server retired (G-15).
- **After the exit: v0.9.1's wip models** (AB-T-0384, done 2026-10-30). Each became a plugin once its area finished
  and promoted the port (AB-A-0224), or was dropped:
  - AB-T-0387: Boogu Image. **Done**
    ([v0.1.0](https://github.com/xocialize-code/gaea-plugin-boogu/releases/tag/v0.1.0)): Base and Turbo generate and
    a one-image edit, bf16/int8/int4 lanes, no default offer; through Gaea the in-process images pixel for pixel,
    and conformance unchanged with it installed. See [Evidence/AB-T-0387](Evidence/AB-T-0387/README.md);
  - AB-T-0388: Ming-Image Design. **Done**
    ([v0.1.0](https://github.com/xocialize-code/gaea-plugin-ming-image/releases/tag/v0.1.0)): `image.generate` in its
    1024² and 2048² buckets, int8/bf16/int4 lanes each measured under its declaration, no default offer; through Gaea
    the in-process images pixel for pixel, conformance unchanged. See [Evidence/AB-T-0388](Evidence/AB-T-0388/README.md).
    Transparent backgrounds followed in AB-T-0389 (**done**,
    [v0.2.0](https://github.com/xocialize-code/gaea-plugin-ming-image/releases/tag/v0.2.0)): an `x-ming.background`
    extension through current MES, with `background_opaque` when the model still returns an opaque image. Layer
    decomposition needs an Image-profile operation: proposed as `image.decompose` in media-engine-spec RFC 0004
    (bc1a874), accepted with amendments in MESKit v0.6.0 (AB-A-0228). AB-T-0390 (**done**, Gaea 0.8.0,
    ming-image [v0.3.0](https://github.com/xocialize-code/gaea-plugin-ming-image/releases/tag/v0.3.0)) serves it with
    `ming-image-layer` on pixel-agency-normalizer 0.2.0's route (AB-A-0229). See
    [Evidence/AB-T-0390](Evidence/AB-T-0390/README.md); the conformance suite's 180 s job wait is AB-A-0231. See [Evidence/AB-T-0389](Evidence/AB-T-0389/README.md);
  - Anima: dropped everywhere (AB-D-0190) after its check returned explicit nudity of a youthful-looking character
    from a benign prompt.

**G2. Audio**
- Audio 0.1 published, with schemas and conformance tests.
- Plugins:
  - Qwen3-TTS (voice design, speak);
  - Kokoro, VoxCPM2, MOSS-TTS (speak);
  - MOSS-SoundEffect (sound generation);
  - Step-Audio-EditX, and AuK as named-only (speech editing);
  - ACE-Step 1.5 (compose), with YuE2 and MiniMax Music 3 as further offers.
- Streamed output (RFC 0002) runs end to end through GPP `chunk`.
- **Exit:** the Audio conformance suite passes, and Gaea Lab covers audio.
- **Work orders** (filed 2026-10-31, after media-engine-spec v0.7.0 published Audio 0.1, AB-A-0232):
  1. AB-T-0391: GPP-1 and GaeaPluginKit for audio. **Done** (kit 0.7.0 and 0.7.1):
     - `run.streams` and `run.assets`, and `asset_removed` (GPP-1 §3.3.1, §3.3.2);
     - a streamed output's chunks are PCM files, `pcm_f32le` or `pcm_s16le`, and the result lists it as `streamed`;
     - an offer's MES `supports` and `limits` go in its `model`, and its preset voices in `voices` (§4.3);
     - the kit emits with `RunContext.emit` and `EngineSession.emit`, and streams a `StreamEmitting` package with
       `EngineSession.stream`.
  2. AB-T-0392: Gaea serves Audio 0.1 over plugin offers. **Done** (Gaea 0.9.0, 35de472):
     - every audio offer runs as itself, gated and routed by MESKit's `AudioProfileRules` from the offers' own keys;
     - Gaea converts each chunk and each file to the client's format, and passes 16-bit chunks already in it through;
     - a streaming run is never requeued: its client has chunks already.
  3. AB-T-0393: Kokoro-82M, the first audio plugin. See [Evidence/AB-T-0393](Evidence/AB-T-0393/README.md).
     - **Plugin:** [gaea-plugin-kokoro](https://github.com/xocialize-code/gaea-plugin-kokoro), `audio.speak` with 28
       English voices, streamed piece by piece.
     - **Parity:** byte for byte against in-process, streamed or not.
     - **Conformance:** with it installed, Audio 0.1 conforms under the stock v0.7.0 suite.
  4. AB-T-0394: the remaining plugins, one order each when started:
     - AB-T-0396: Qwen3-TTS. **Done** (gaea-plugin-qwen3-tts
       [v0.2.0](https://github.com/xocialize-code/gaea-plugin-qwen3-tts/releases/tag/v0.2.0), Gaea 0.9.1, kit 0.8.0):
       - **Models:** speak with 9 voices and emotions, clone from `voice_ref`, and `design_voice`.
       - **Assets:** the clone's cache is keyed by the MES asset and evicted on `asset_removed`, with mlx-audio's fix
         (AB-A-0233).
       - **Results:** golden 15/15, acceptance 39/39, and conformance with 8 plugins 60/0/15, with AUDIO-004, 005, 006
         and 008 running. See [Evidence/AB-T-0396](Evidence/AB-T-0396/README.md).
     - AB-T-0397: Step-Audio-EditX, the first `audio.edit_speech`. **Done** (gaea-plugin-step-audio-editx
       [v0.1.0](https://github.com/xocialize-code/gaea-plugin-step-audio-editx/releases/tag/v0.1.0), Gaea 0.9.2):
       - **Edits:** emotion, style, add_cue (with the new transcript as an output), denoise and trim_silence, MES's
         labels mapped onto upstream's.
       - **Host:** Gaea measures audio inputs against the offer's limits; a take over 90 s is 422 `out_of_limits`.
       - **Results:** golden 21/21, acceptance 31/31, and conformance with 9 plugins 61/0/14, with AUDIO-009
         running. See [Evidence/AB-T-0397](Evidence/AB-T-0397/README.md).
     - AB-T-0398: MOSS-SoundEffect, the first `audio.generate`. **Done** (gaea-plugin-moss-soundeffect
       [v0.1.1](https://github.com/xocialize-code/gaea-plugin-moss-soundeffect/releases/tag/v0.1.1)):
       - **Sounds:** 0.5 to 30 s at 48 kHz, exact to the frame; count at seed + i; quality as 25, 50 or 100 steps.
       - **Results:** golden 13/13, acceptance 23/23, and conformance with 10 plugins 62/0/13, with AUDIO-010 running.
         See [Evidence/AB-T-0398](Evidence/AB-T-0398/README.md).
     - AB-T-0399: ACE-Step 1.5, the first `audio.compose`. **Done** (gaea-plugin-ace-step
       [v0.1.0](https://github.com/xocialize-code/gaea-plugin-ace-step/releases/tag/v0.1.0), Gaea 0.9.3):
       - **Songs:** caption and lyrics, instrumentals, 50 languages, anchors, timestamps, a reference, and cover, repaint
         and extend at their MES lengths.
       - **Host:** a repaint outside its source is 422 `out_of_limits`.
       - **Results:** golden 17/17, acceptance 21/21, and conformance with 11 plugins 65/0/10. All 14 Audio tests run and
         pass. See [Evidence/AB-T-0399](Evidence/AB-T-0399/README.md).
     - With AB-T-0399 every Audio 0.1 operation has a plugin, which is AB-T-0394's Done. VoxCPM2, MOSS-TTS, AuK, YuE2 and
       MiniMax Music 3 would add more offers, one order each if wanted.
  5. AB-T-0395: the exit. **Done** (2026-10-31):
     - **Conformance:** Audio 0.1 conforms with every G2 plugin (65/0/10, all 14 Audio tests run).
     - **Gaea Lab:** it runs speak (streamed), design_voice, edit_speech, generate and compose against Gaea, through
       `lab-run` and the app. It's built on pixel-agency-run 0.2.0 (audio in the shared run workflow, AB-A-0234) and
       media-engine-spec 0.8.0, with the pool's assets and voices.
     - See [Evidence/AB-T-0395](Evidence/AB-T-0395/README.md).
- **G2 exited 2026-10-31.**

**G3. Video** (exited 2026-11-01, AB-T-0407)
- Base time conventions, then Video 0.1.
- Plugins, all local (G-12):
  - LTX 2.5: tiers from compact24 to max128, weight streaming, LoRA and IC-LoRA;
  - SeedVR2 and FlashVSR (upscale);
  - RIFE (interpolate).
- The governor is tested with LTX's tiers. Disk-speed floors (`minSustainedReadBytesPerSecond`) are applied for
  weight streaming.
- **Exit:** the Video conformance suite passes, and every LTX tier stays within its budget on 32, 64 and 128 GB
  Macs.
- **What exists** (surveyed 2026-10-31):
  - **The spec:** Base already has the time conventions Audio needed (`duration_s`, `media_s`, sample rates,
    streamed chunks; media-engine-spec v0.7.0). Video 0.1 isn't drafted, and no Pixel Agency Video Engine was ever
    built, so Gaea is the first video server.
  - **The packages,** each an MLXEngine `ModelPackage`:
    - **LTX 2.5** (mlx-ltx): `MLXLTX25Package` in ltx-2-mlx-swift v0.20.0. Text-, image- and audio-to-video with
      48 kHz audio in the MP4, and the video-edit modes. All four tiers (AB-D-0035): the low tiers fall back to the
      int8 encoder and a streamed DiT. bf16 carries a 1 GB/s `minSustainedReadBytesPerSecond` floor. The weights and
      the streaming granules are on DEV_VOL1. Typed adapters (L2, AB-A-0197) are still open with mlx-ltx.
    - **SeedVR2** (mlx-video): mlx-seedvr2-swift v0.10.1, `videoUpscale`.
    - **RIFE** (mlx-video): mlx-rife-swift v0.8.0, `frameInterpolate`.
    - **FlashVSR** (mlx-video): mlx-flashvsr-swift v0.2.0, `videoUpscale`, still in WIP.
  - **Media:** the engine takes video as MP4 or MOV files (`Video.Format`), so Gaea can hand workers one canonical
    form, as it does WAV for audio (0.9.1).
- **Work orders** (proposed 2026-10-31; filed as each starts, in this order):
  1. **Video 0.1 in MES** (media-engine-spec; mlx-apps, AB-A-0235, a chip started 2026-10-31):
     - **Evaluation first:** a short evaluation of the fleet's video models, so the profile fits what exists.
     - **Operations:** `video.generate` (text, a first or last frame, keyframes at times, an audio track),
       `video.extend`, `video.retake`, `video.upscale` and `video.interpolate`.
     - **Vocabulary:** duration, frame rate, size or aspect, seed, quality and output format, and whether the output
       carries audio.
     - **Rules:** supports keys and limits, warnings, and VIDEO-nnn conformance tests sized to fit `--job-timeout`.
     - **Licences:** a licence notice the client must show (VID-6), on Base's `license.notice` and
       `accepted_required`.
     - **Clients:** MESClientKit and MESFormsUI for video: a video input well, a player and frame previews.
  2. **GPP-1 and GaeaPluginKit for video** (Gaea, AB-T-0400), alongside order 1. **Done** (Gaea 0.9.4, kit 0.9.0):
     - **Media:** video inputs reach workers as one canonical form (MP4, H.264 or HEVC, with AAC where there's audio).
       Outputs report frames, frame rate, size and audio facts.
     - **Previews:** frame previews through the existing preview path.
     - **Disk speed:** weight-streaming plugins get the models root's measured read speed in `configure`, so the kit
       can apply a lane's `minSustainedReadBytesPerSecond`. A lane below its floor isn't offered.
  3. **Gaea serves Video 0.1 over plugin offers** (`GaeaVideo`, as `GaeaAudio`; AB-T-0401). **Done** for transformations
     (Gaea 0.10.0); generate's disclosure and LTX's acceptance come with LTX:
     - descriptors, routing and the output's facts;
     - input lengths and sizes measured against the offers' limits;
     - VID-6: the LTX licence is shown and accepted when the plugin is first enabled, and outputs keep their
       AI-content disclosure.
  4. **The plugins,** one order each, on the Kokoro pattern (an in-process reference, golden byte for byte over GPP,
     acceptance by repo URL, conformance):
     - **RIFE first:** `video.interpolate`, the smallest model, to prove the video path end to end. **Done** (AB-T-0402,
       gaea-plugin-rife [v0.1.0](https://github.com/xocialize-code/gaea-plugin-rife/releases/tag/v0.1.0)): golden 8/8,
       acceptance 18/18, and conformance with 12 plugins 72/0/19, with Video 0.1 conforming. See
       [Evidence/AB-T-0402](Evidence/AB-T-0402/README.md);
     - **SeedVR2:** `video.upscale`, `content` required and a refused tier never swapped (VID-4). **Done** (AB-T-0403,
       gaea-plugin-seedvr2 [v0.1.0](https://github.com/xocialize-code/gaea-plugin-seedvr2/releases/tag/v0.1.0), Gaea
       0.10.1): `seedvr2-int8` for draft and standard and `seedvr2-fp16` for best, one lane each. Golden 8/8, acceptance
       18/18, and conformance with 13 plugins 73/0/18, with VIDEO-011 passing. See
       [Evidence/AB-T-0403](Evidence/AB-T-0403/README.md);
     - **LTX 2.5:**
       - `video.generate`, `video.extend` and `video.retake`;
       - its tiers as lanes, chosen by memory, with weight streaming;
       - LoRA and IC-LoRA as adapters, once mlx-ltx's typed adapters land (AB-A-0197).
       - **Done** (AB-T-0404, gaea-plugin-ltx [v0.1.0](https://github.com/xocialize-code/gaea-plugin-ltx/releases/tag/v0.1.0),
         Gaea 0.11.0, GaeaPluginKit 0.9.1): one model per tier, each one lane, every DiT streamed; the AI-generated
         disclosure, `audio: false`, the source's frames kept by edits, the operator's and users' acceptance. Golden
         16/16, acceptance 22/22, and conformance with 14 plugins 80/0/11, with BASE-019 and VIDEO-005 to 010
         passing. Adapters still wait on AB-A-0197. See [Evidence/AB-T-0404](Evidence/AB-T-0404/README.md);
     - **FlashVSR:** a second `video.upscale` offer, after mlx-video promotes it from WIP. **Deferred** past the exit
       (the operator, 2026-11-01): AB-T-0408, parked until mlx-video releases mlx-flashvsr-swift.
  5. **The governor on LTX's tiers:**
     - every tier within its budget at 32, 64 and 128 GB, staged with `--budget-bytes` on the 128 GB Mac (as
       AB-T-0363 did; the operator's call, 2026-10-31);
     - the disk floor on DEV_VOL1 against the internal SSD.
     - **Done** (AB-T-0405, Gaea 0.11.2, gaea-plugin-ltx
       [v0.1.1](https://github.com/xocialize-code/gaea-plugin-ltx/releases/tag/v0.1.1)): 31 of 31. Offers follow the
       budget (compact24 and balanced32 at 25.77 GB, standard64 too at 51.54 GB, all four at 103.08 GB), and every
       envelope job, max128's 1920×1088×481 corner included (90.9 GB), stays within it. Three lanes held more than they
       declare; Gaea learns each worker's peak and charges it. DEV_VOL1 reads 4.2 GB/s, four times max128's 1 GB/s
       floor (the internal SSD 10.2). See [Evidence/AB-T-0405](Evidence/AB-T-0405/README.md);
  6. **Gaea Lab on video:** pixel-agency-run's workflow gains video inputs, a player and previews (mlx-apps, as
     AB-A-0234), and `lab-run` runs every operation. **Done** (AB-T-0406, Gaea 0.11.3, pixel-agency-run
     [v0.3.0](https://github.com/xocialize/pixel-agency-run/releases/tag/v0.3.0) via AB-A-0243): 28 of 28. `lab-run`
     runs generate (refused without the users' acceptance, then with a first frame, and with a keyframe on standard64),
     extend, retake, upscale and interpolate, each clip the next one's input; the app shows LTX's terms before a run
     and the clip after. Gaea 0.11.3 names the editing model in the comment when another model made the source. See
     [Evidence/AB-T-0406](Evidence/AB-T-0406/README.md);
  7. AB-T-0407: the exit, Video conformance with every G3 plugin, the tier budgets, and the Lab. **Done** (2026-11-01,
     Gaea 0.11.3):
     - **Conformance:** with all 14 plugins from GitHub and every LTX tier enabled, 80/0/11 under v0.9.0's suite as
       shipped; Base, Image, Audio and Video 0.1 conform, 14 of 15 Video tests running (VIDEO-014, previews, skips).
     - **The tier budgets:** AB-T-0405, 31/31. **The Lab:** AB-T-0406, 28/28, and the client suite 11/11 on
       pixel-agency-run 0.3.0.
     - See [Evidence/AB-T-0407](Evidence/AB-T-0407/README.md).
- **Decided:**
  - **The tier budgets** (the operator, 2026-10-31): budgets staged on the 128 GB Mac with `--budget-bytes` are enough
    for the 32 and 64 GB exit.
  - **FlashVSR** (the operator, 2026-11-01): the exit goes without it (AB-T-0408, parked).
  - **The licence:** LTX's weights are under the LTX-2 Community licence. Its terms are in the manifest, the offers are
    opt-in for the operator, and users accept them through `policy.accepted` (VID-6).
- **G3 exited 2026-11-01.**

**G4. Production**
- Gaea updates itself (Sparkle, or the same GitHub release path).
- Trust list for third-party plugins.
- A guide for plugin authors.
- Crash and requeue reporting.
- Releases 1.0.
- **Exit:** Gaea 1.0.0 is released from CI on GitHub, installs on a clean Mac, updates itself to a newer release and
  back, runs a plugin from a team the operator approved, and survives a soak with injected crashes. The requirements
  this closes are DST-3, DST-4, PLG-3's trust list, UI-3's approval of a new team, and SRV-8's reporting.
- **What exists** (surveyed 2026-11-01):
  - **Releases:** Gaea's repo (`xocialize-code/gaea`, public) has GitHub releases only for 0.1.0 and 0.1.1, both
    pre-releases from G0. Every version since, up to 0.11.3, was built on this Mac by `scripts/build-app.sh`, which
    signs with Developer ID but doesn't notarize. The repo has no CI. The plugins have release CI from the template
    (`gaea-plugin-demo/.github/workflows/release.yml`: build, sign, notarize, staple, release), with the signing secrets
    at the organization level.
  - **Plugin updates:** `PluginManager` already installs a newer release beside the current one, switches when the
    plugin is idle, and keeps the previous version for `gaea plugins rollback` (PLG-4). Gaea's own update can reuse
    this path: the GitHub Releases API, a download, the Developer ID check pinned to our team, and a swap.
  - **Trust:** `PluginVerifier` checks every bundle against a requirement built from one team, `GPP.trustedTeam`, at
    install and again at launch (`Process.launchRequirement`). Another team is refused as `untrustedTeam`, with
    "third-party plugins come with the trust list" (G-22). `PluginManager` also checks the manifest's team.
  - **Crashes:** the scheduler requeues a job once when its worker dies (AB-T-0363) and marks `requeued` in the job's
    effective parameters. Gaea records nothing else: no crash list, no exit signal, no macOS crash report (`.ips`),
    and no notice in the console. `gaea logs` and `gaea plugins logs` show stderr.
  - **The guide:** the template's README (147 lines) covers its layout, making a plugin from it, building and checking,
    and notarization. GPP-1 and the manifest schema are the reference. There is no guide for another team.
- **Work orders** (proposed 2026-11-01; filed as each starts, in this order):
  1. **Gaea's release pipeline:** CI in `xocialize-code/gaea`, on the plugins' pattern. A tag builds Gaea.app (the CLI
     in `Contents/Helpers`), signs it with Developer ID and hardened runtime, notarizes and staples it, and publishes a
     GitHub release with the zip, its sha256 and release notes. The first CI release is 0.11.3, and every version
     after it ships this way (DST-1, DST-2).
     **Done 2026-11-01 (AB-T-0409):** `scripts/release.sh` and `.github/workflows/release.yml` released v0.11.3 from
     a pushed tag: notarized, stapled, Gatekeeper-accepted, with `release.json` for the updater. Building on GitHub's
     Xcode 26 (Swift 6.3) needed media-engine-spec 0.9.1 (AB-A-0244). Evidence: `Docs/Evidence/AB-T-0409/`.
  2. **Gaea updates itself** (DST-3), by its own GitHub path (G-24):
     - checks the newest release, on a schedule and on demand (`gaea update --check`, Settings);
     - verifies the download as plugins are verified (Developer ID, our team, notarized) plus the release's sha256;
     - installs when the queue is idle, keeps the version it replaces, and relaunches. Headless Gaea comes back
       headless, on the same port and folder; `gaea update --rollback` goes back;
     - refuses an update that drops a GPP or manifest version an installed plugin uses, and says which plugin.
     - **Done =** 0.12.0 (the first release with the updater; 0.11.3 has none) updates itself to a test release from
       CI and back, from the app and from `--headless`, with a job queued during the update finishing.
     - **Done 2026-11-01 (AB-T-0410):** v0.12.1 updated itself to the CI pre-release v0.12.2-rc.1 and back, headless
       (exec in place, same pid and port) and as the app, with queued jobs finishing first: 28/28 from GitHub. The
       first try found that v0.11.3 and v0.12.0 trapped off the runner (Swift 6.3's native build system; AB-L-0322).
       Both were withdrawn, and 0.12.1 builds with Swift Build. Evidence: `Docs/Evidence/AB-T-0410/`.
  3. **The trust list** (PLG-3, UI-3, G-22): teams in `gaea.sqlite`, our own always trusted.
     - **Install:** a release from an unknown team is held, not refused. The console's Plugins page (and `gaea trust`)
       shows the certificate's name, team id, notarization and repo, and the operator approves or declines.
     - **Requirement:** the verifier builds its requirement from the trusted teams, at install and at launch.
     - **Removing a team** stops and disables its plugins, and they stay installed until the team is approved again.
     - **Done =** with our own team treated as unknown in a test build (G-25), a plugin is held, approved, run, and
       stopped when its team is removed.
     - **Done 2026-11-01 (AB-T-0411):** Gaea 0.13.0 with `GAEA_UNTRUST_OWN_TEAM=1`, plugins from GitHub, 42/42:
       - the demo was held, declined, held again and approved, and it ran;
       - Z-Image followed without asking;
       - removing the team stopped both and kept them installed through a restart;
       - an update was held while the team was untrusted, and approving it brought both back.

       Holds live in `Held/` and `held_release`, and teams in `trusted_team`. The console answers through
       MESEngineUI's trust prompt. Evidence: `Docs/Evidence/AB-T-0411/`.
  4. **A guide for plugin authors** (DST-4), shipping with the trust list. It lives in the template repo, linked from
     Gaea's README:
     - making a plugin from the template;
     - GPP-1 and the manifest, with the kit's worker;
     - lanes and declared footprints, and how Gaea learns peaks;
     - signing with the author's own Developer ID, and notarizing in CI;
     - `gaea-plugin-check`, and a golden against an in-process reference;
     - releasing, and what an operator sees when approving a new team.
     - **Done =** someone following only the guide makes, releases and runs a plugin. The test is a fresh session
       given only the guide.
     - **Done 2026-11-01 (AB-T-0412):** a fresh session made a plugin following only the guide, released it from CI
       (private repo, notarized), and ran it in Gaea 0.13.0 after the hold and approval: 5/5. Two changes came first:
       - GaeaPluginKit 0.10.0, which accepts the author's team;
       - the template, which now signs and notarizes for the manifest's team.

       The run's 13 findings are fixed in the guide, and the MES server's silent top-level field went to mlx-apps
       (AB-A-0245). Evidence: `Docs/Evidence/AB-T-0412/`.
  5. **Crash and requeue reporting** (SRV-8):
     - **Each worker death is recorded:** the plugin and version, the model and lane, the job, the exit signal or
       code, the last stderr lines, whether the job was requeued or failed, and the macOS crash report if one was
       written (`~/Library/Logs/DiagnosticReports`, matched by process and pid).
     - **Where it shows:** `gaea crashes`, a Crashes list in the console, and a notice on the plugin's row.
     - **Repeated crashes** quarantine the plugin: three within ten minutes (G-26), until the operator re-enables it.
     - **Done =** an injected crash (SIGKILL, and a trap in a test plugin) is recorded with its report, the job is
       requeued once and then fails with the crash named, and the quarantine trips and clears.
     - **Done 2026-11-01 (AB-T-0417):** Gaea 0.14.0 with the demo's 0.3.2 release from GitHub, 31/31:
       - a SIGKILL mid-job was recorded and the job requeued;
       - the demo's trap (`GAEA_DEMO_TRAP_SEED`) crashed both tries, and the job failed naming both;
       - each trap's record has macOS's report, copied and summarised, and the worker's `Fatal error:` line;
       - the third crash quarantined the demo, and switching it on cleared it.

       Crashes live in `crash` (migration v4), with `gaea crashes`. The console shows the quarantine on the plugin's
       row; its crash list waits on MESEngineUI (AB-A-0247). Evidence: `Docs/Evidence/AB-T-0417/`.
  6. **Before 1.0:**
     - every plugin rebuilt and released on mlx-engine-swift v0.73.1 (the probe fix, AB-A-0242). Gaea then updates
       them through `gaea plugins update`, which tests PLG-4 on real releases;
     - the wired limit in workers (AB-T-0380, owed since G1) decided: done or parked;
     - an operator's guide in the README: install, models root, budgets, plugins, trust, updates, crashes.
     - **Done 2026-11-02 (AB-T-0418):**
       - **Plugins:** all 22 released from CI on mlx-engine-swift v0.73.1, and Gaea 0.15.0 took each from its previous
         release through `gaea plugins update`, rollback and forward, and a job: 181/181. One was updated mid-job and
         switched when it ended.
       - **Xcode 27 for plugins:** Swift 6.3.3 (the `macos-26` runner) built Z-Image and Klein workers that segfault
         on macOS 27 pushing their own task-local value (AB-L-0324). Those releases were withdrawn, and plugin CI
         now builds on the `xcode-27` runner.
       - **The wired limit (AB-T-0380): done.** Workers keep their weights wired while they run. Nacre and DRUNet are
         back within 3 % of v0.9.1, with identical outputs, and the governor's three-plugin run passes wired.
       - **The guide** is README's "Running a server".
       - **Fixed on the way:** a token now survives GitHub's redirect for a renamed repo.

       Evidence: `Docs/Evidence/AB-T-0418/`.
  7. **The exit, 1.0.0:**
     - a clean install on a fresh macOS user account from the GitHub release;
     - a 24-hour soak of mixed jobs, with a crash injected every hour and an update during it (G-26);
     - a plugin signed by a real second team, approved and run (G-25);
     - conformance with every plugin;
     - 1.0.0 tagged and released by CI.
     - **Done 2026-11-05 (AB-T-0429):** Gaea 1.0.0, released from CI and still labelled alpha (AB-D-0207).
       - **Clean install:** 13/13 in a throwaway macOS 26 VM.
       - **Second team:** 23/23 with a plugin from F84FKGN358.
       - **Soak:** 7,413 of 7,413 mixed jobs over 24 h, and the self-update answered in 63 s. All 24 injected crashes
         failed as designed, and nothing was quarantined.
       - **Conformance:** with all 22 plugins, Base, Image, Audio and Video 0.1 conform (83/0/8).
       - **The leak the soak found:** two LTX workers hit MLX's 499,000-buffer limit. mlx-swift's `_updateInternal`
         leaked every quantized load, and LTX reloads Gemma 4 every run (AB-L-0330). It was fixed through the fleet's
         mlx-swift fork in mlx-engine-swift 0.74.1 (AB-A-0249, AB-D-0208), and LTX 0.1.3 runs flat.

       Evidence: `Docs/Evidence/AB-T-0429/`.
- **Decided** (the operator, 2026-11-01):
  1. **The update path** (G-24): Gaea's own GitHub path, not Sparkle. It reuses the plugin installer's download,
     signature check and swap, works headless, and adds no dependency or keys.
  2. **Another team** (G-25): the trust-list order tests the approval flow with our own team treated as unknown in a
     test build, and checks a second team's requirement as text. A plugin signed by a real second team is part of the
     1.0 exit.
  3. **Quarantine** (G-26): three crashes of one plugin within ten minutes disable it until the operator re-enables
     it, with a notice. A requeued job's crash counts.
  4. **The 1.0 bar** (G-26): a 24-hour soak of mixed image, audio and video jobs on this Mac, with a crash injected
     every hour and one update. Gaea 1.0 doesn't wait for MES 1.0.
  5. **Update channels** (G-24): stable only, with GitHub pre-releases opt-in in Settings.

**G5. More audio: IndexTTS 2.5, VoxCPM2 and AuK** (planned 2026-11-05 after 1.0.0; the detail, with each model's
facts and the gaps, is in [Gaea - G5 audio plan.md](Gaea%20-%20G5%20audio%20plan.md))

- Three audio plugins on packages the `mlx-audio` area already ships.
  - **IndexTTS 2.5:** cloning in five languages, decoupled emotion, exact duration.
  - **VoxCPM2:** 48 kHz, a default voice, cloning and continuation cloning, `design_voice`.
  - **AuK and AuK-Flash:** cloning, `design_voice`, 14 speech edits with no transcript, separation.
- IndexTTS and VoxCPM2 fit MES Audio 0.1 as it is. AuK exposes what MES lacks: S-1 `audio.separate`, S-2 a
  `dereverb` edit, S-3 a `hum` cue, S-4 where an `add_cue` may go, and S-5 `target_duration_s` for `edit_speech`.
- **Exit:** the three plugins released and run through Gaea Lab, `audio.separate` in Gaea on MES 0.10, conformance
  with every plugin, and a soak of AuK's staged edits with live memory flat.
- **Work orders:**
  1. The IndexTTS 2.5 plugin (`gaea-plugin-indextts`). **Done 2026-11-05 (AB-T-0452):** v0.1.1, acceptance 44/44
     through Gaea 1.0.0 (Docs/Evidence/AB-T-0452/). It needed mlx-indextts2-swift 0.6.0's caller-keyed voice cache
     (AB-A-0251; VoxCPM2's package got the same) and an offer that declares its extension.
  2. The VoxCPM2 plugin (`gaea-plugin-voxcpm2`). **Done 2026-11-06 (AB-T-0453):** v0.1.0, one model on `speak` and
     `design_voice`, acceptance 44/44 through Gaea 1.0.0 (Docs/Evidence/AB-T-0453/).
  3. MES 0.10, S-1 to S-5: asked of `mlx-apps` (G-28), and run in parallel with orders 1 and 2.
  4. Kit 0.11.0 (the shared edit mapping) and `audio.separate` in Gaea: 1.1.0. **Done 2026-11-06 (AB-T-0454):**
     Gaea 1.1.0 on MESKit 0.10.0 and GaeaPluginKit 0.11.0. Step-Audio-EditX 0.1.2 is byte-identical on the kit's
     mapping, and demo 0.4.0 has a stand-in separator. Conformance with 24 plugins: 88/0/7
     (Docs/Evidence/AB-T-0454/).
  5. The AuK plugin (`gaea-plugin-auk`): restricted (G-27), with int4 never used for Mandarin edits (G-30).
     **Done 2026-11-06 (AB-T-0455):** v0.1.1, acceptance 50/50 through Gaea 1.1.1 (Docs/Evidence/AB-T-0455/). AuK
     exposed three gaps:
     - Gaea 1.1.0's engine (0.73) couldn't decode contract 1.59.0's manifests. Gaea 1.1.1 is on mlx-engine-swift
       0.74.1.
     - Stems came back up to a 20 ms frame short. Kit 0.11.1 fits them to the mixture.
     - The conformance suite doesn't accept terms on the requests that name a model (AB-A-0252).
  6. The exit: Lab, conformance, and the soak. **Done 2026-11-06 (AB-T-0456); G5 exited** (Docs/Evidence/AB-T-0456/):
     - Gaea Lab on MES 0.10.1: 28/0 across IndexTTS, VoxCPM2, AuK (users' acceptance refused, then given) and the
       demo, with the app rendering AuK's edit and separation.
     - Conformance with all 25 plugins and every opt-in model: 88/0/7, with every profile conforming.
     - The 1 h soak of AuK's staged edits: 4,607/4,607 jobs, 0 crashes, one worker, footprint 17.79 → 17.80 GB.
- Every new plugin names the fleet's mlx-swift fork in its own `Package.swift` (AB-D-0208), or upstream's would win and
  drop the leak fix.

## 6. Risks

| Risk | Mitigation |
|---|---|
| **Fixed cost per process:** MLX start-up and the Metal context in every worker | Measured in G0 (AB-T-0356): **146 MB** of `phys_footprint` once MLX and the Metal device are up with no model (3 MB at hello, 5 MB after `configure`), and **about 80 ms** from launch to a finished first GPU op (235 ms on the first launch of a newly signed bundle). Unloading a model leaves about 209 MB; only exiting returns it. Ten idle workers cost about 1.5 GB. Keep workers warm; group small models into packs. |
| **The same weights loaded twice:** for example, a text encoder shared by two families, in two processes | Accept it at first and let the ledger account for it. Later, either a shared-component plugin or co-locating families that share an encoder. |
| **Large media between processes:** video frames | Files in the spool. The G0 measurement says they are enough (§6.1). |
| **One GPU job at a time limits throughput** (G-13) | Measure in G1 before letting small jobs run alongside a heavy one. Spread work across servers (G-19). |
| **Harder debugging across processes** | Logs per plugin (stderr) in the console, `gaea plugins logs`, and job ids in every message |
| **Our Developer ID is a single point of trust** | Notarization in CI, a pinned requirement, and a rollback version kept on disk |
| **A repo URL that points at someone else's code** (G-18) | The signature, not the URL, decides: an unknown team's release is held until the operator approves the team, which shows its certificate's name, team id and notarization (AB-T-0411). |
| **Spec work gates audio and video** | Run the spec work in parallel with the previous phase. The mock engine and conformance suite come first, as in R0. |
| **MES loses its reference client while Lite is deprecated** | Gaea Lab takes over the client conformance role before Lite is deprecated, not after. |

### 6.1 Measured in G0: out of process, and the spool (AB-T-0356)

Release builds on a Mac17,14 (M5 Max, 128 GB): gaea-plugin-kit 0.1.1, z-image-swift 0.5.4, mlx-engine-swift 0.72.0.
Each figure is the median of 5 to 7 runs. The spread of each, and the harness, are in
[Evidence/AB-T-0356](Evidence/AB-T-0356/README.md).

- **A worker's fixed cost** is 146 MB and about 80 ms. See the risk above.
- **A real model costs the same out of process.**
  - Z-Image Turbo int4, cold, from launch to the first 1024² image: 12.52 s through a worker, 12.59 s in-process.
  - The warm second job: 11.50 s and 11.47 s.
  - The spreads overlap, and the two PNGs are byte-identical.
  - What the worker adds is launch, hello and `configure`: about 22 ms, against 9 ms of engine init in-process.
- **No IOSurface or shared memory: the spool stays as files** (GPP v1 as written).
  - The file path covers host write, worker read, worker write, host read and the GPP round trip.
  - For single images it costs 0.06–0.36% of the Z-Image job (4K PNG: 6–8 ms; 4K 16-bit TIFF: 17–41 ms).
  - For 1080p raw RGBA frames it costs 3.2 ms per frame on the internal SSD and 7.1 ms on the external volume. That is
    1.0% and 2.2% of RIFE's 0.32 s per frame, the cheapest real video job on record.
  - Both are under the 5% bar, so no shared-memory handoff was built.
- **The codec is what costs.** PNG at each of the four hops costs 20 ms per 1080p frame on every core, and 160 ms on
  one. Frame batches should cross the spool raw, or in the plugin's native format, rather than as PNG. That choice
  belongs to the video profile (G3).
- **Long batches will hit the line limit.** A `result` carries about 245 bytes per file output, so the 1 MiB line cap
  stops one `result` at roughly 4,000 outputs. Longer batches use `chunk` (GPP v1 already has it) or an output folder.
- **Where the spool lives.** Writes run at 7.6 GB/s to the internal SSD and 2.8 GB/s to the external one; both stay
  under the bar. Give the spool's volume free space: the external volume was 100% full when measured.

## 7. Questions

### Answered (2026-10-27)

| | Question | Answer | Now |
|---|---|---|---|
| Q1 | Plugin granularity | One per family, plus packs | G-10 |
| Q2 | Repo layout | Host repo, kit repo, a repo per family | G-11 |
| Q3 | Remote providers as plugins | No: skip them, and leave them to apps | G-12 |
| Q4 | Concurrency | One GPU job at a time across Gaea | G-13 |
| Q5 | Reference apps | Gaea Lab; keep what is useful from Lite, then deprecate it | G-14 |
| Q6 | ML[X] Image Server | Retire it when G1 exits | G-15 |
| Q7 | Configuration database access | All access goes through Gaea | G-16 |
| Q8 | Who may use the operator API | Nobody remotely: configure on the server, in its UI. Plugins come from Git repo URLs and can be enabled or disabled. Several servers can share a LAN, each with its own focus. | G-17, G-18, G-19 |

### Open

None. Implementing §2.3 assumes servers never forward jobs to one another and that clients choose. If you want a
server to hand work to a peer (for example, an image server passing a video job on), say so, and it becomes a G4
item.
