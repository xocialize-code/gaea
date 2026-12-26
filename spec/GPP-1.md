# Gaea Plugin Protocol, version 1

| | |
|---|---|
| **Status** | Draft 1.0, 2026-10-28 (AB-T-0353) |
| **Schemas** | [`schemas/v1/gpp.schema.json`](../schemas/v1/gpp.schema.json) (one line), [`schemas/v1/manifest.schema.json`](../schemas/v1/manifest.schema.json) (manifest.json) |
| **Builds on** | mlx-engine-swift ≥ 0.72.0 (contract 1.57.0, AB-A-0206); MES Base 0.1, Image 0.1, Audio 0.1, Video 0.1 and Mesh 0.1, MESKit 0.12.0 (vendored in [`schemas/vendor/mes-v0`](../schemas/vendor/mes-v0)) |
| **Plan** | [Gaea - Plan.md](../Docs/Gaea%20-%20Plan.md) §3; decisions G-2 to G-5 and G-18 (AB-D-0164 to AB-D-0167, AB-D-0180) |

GPP is how the Gaea host talks to a plugin's worker process. The worker is a signed executable in a `.gaeaplugin`
bundle (G-2). It links GaeaPluginKit and MLXEngine; the host links neither MLX nor any model. The manifest tells the
host everything it needs before launching anything; the protocol carries jobs once the worker runs.

## 1. Transport

- **Lines over stdio.** The host writes to the worker's stdin; the worker writes to its stdout. Both pipes are
  private to the parent and child. Every line is one JSON object in UTF-8, at most 1 MiB, ended by `\n`.
- **Logs go to stderr.** Gaea keeps them in the plugin's log. Nothing else may be written to stdout.
- **Media never travels in JSON.** Inputs and outputs are absolute paths. The host only sends paths inside the job's
  spool folder or the plugin's `cache_root`, and only accepts output paths under the run's `output_dir`. Small
  structured outputs (a caption, a checksum) are a result's `value`.
- **Requests and replies.** A request carries an `id`, unique per sender for the life of the connection. Every reply
  carries that id back as `re`. Both sides send requests: the host for work, the worker for its store (§3.6).
- **Unknown lines.** A line that isn't valid JSON, or whose `type` is unknown, is answered with an `error` of code
  `protocol` and no `re`, and otherwise ignored. A known type with invalid fields is answered with `invalid_request`.

## 2. Lifecycle

```mermaid
sequenceDiagram
  participant H as Gaea host
  participant W as Worker
  H->>H: verify bundle signature (team requirement)<br/>launch with Process.launchRequirement
  W->>H: hello
  H->>W: configure {budget, folders, settings}
  W->>H: configured
  H->>W: materialize / prepare
  W-->>H: materialize.progress …
  W->>H: prepared + memory
  H->>W: run {job, inputs, params, output_dir}
  W-->>H: progress / chunk …
  W->>H: result (or error) + memory
  H->>W: unload / shutdown
```

1. **Launch.** The host checks the bundle's signature, and that Apple notarized it or its team is on the trust list
   (G-7, G-32), then starts the executable named
   in the manifest with `Process.launchRequirement` pinned to the same team. The working directory is the plugin's
   `cache_root`.
2. **Hello.** The worker's first line is `hello`. The host fails the launch if:
   - no hello arrives within **10 s**;
   - the process exits first (a refused `launchRequirement` is a SIGKILL, so the host watches `terminationHandler`
     rather than waiting out the timeout);
   - `plugin`, `models` or `engine` differ from the verified manifest, or `manifest_sha256` isn't the digest of the
     bundle's `manifest.json`.
3. **Configure.** The host sends `configure` once, before any other request: the memory budget (`WorkerBudget`, which
   the kit passes to `MLXServeEngine(workerBudget:)`; Gaea sends its whole budget, since it admits every lane across
   workers itself), `models_root` (the shared store, G-9), `cache_root`, and the
   operator's settings. It sends `configure` again only for settings whose `apply` is `live`.
4. **Work.** `materialize`, `prepare`, `run`, `unload` and `memory.query` in any order the host's scheduler chooses.
   **One run at a time per worker**, and one GPU job at a time across Gaea in v1 (G-13): the host never sends a second
   `run` before the first has ended. A worker that gets one anyway answers `busy`.
5. **Stop.** `shutdown`, or the escalation ladder (§5).

## 3. Messages

The schema is normative; this section says what each message means. H→W is host to worker; W→H is worker to host.

### 3.1 Start

| Message | Dir | Fields | Meaning |
|---|---|---|---|
| `hello` | W→H | `protocol` (1), `plugin {id, version}`, `pid`, `models[]`, `manifest_sha256`, `kit {version}`, `engine {version, contract}` | The worker is up. `models` lists `models[].id` from the manifest, in order. |
| `configure` | H→W | `id`, `budget`, `models_root`, `cache_root`, `settings {key: value}` | Build the engine with this budget and these folders. |
| `configured` | W→H | `re` | Applied. |

### 3.2 Weights and memory

| Message | Dir | Fields | Meaning |
|---|---|---|---|
| `materialize` | H→W | `id`, `model`, `lane` | Download the lane's weights without loading them (`MLXServeEngine.materialize(package:)`). Only for lanes whose `resolved.materialization` is `engine`; for `package`, the host sends `prepare` instead. |
| `materialize.progress` | W→H | `re`, `model`, `lane`, `fraction`, `bytes_done`, `bytes_total` | Byte-weighted across every source. Also sent during a `prepare` that has to download first. |
| `materialize.done` | W→H | `re`, `model`, `lane`, `bytes`, `seconds` | Every source is on disk. |
| `prepare` | H→W | `id`, `model`, `lane` | Load the lane to resident, downloading first if needed. |
| `prepared` | W→H | `re`, `model`, `lane`, `seconds`, `storage`? | Resident. `storage` is what the engine measured about the volume the lane's weights are on (§3.2.1). |
| `unload` | H→W | `id`, `model`, `lane`? | Drop the model (every lane, without `lane`). |
| `unloaded` | W→H | `re`, `model` | Gone. |
| `memory.query` | H→W | `id` | Report now. |
| `memory` | W→H | `re`?, `report` | The engine's `WorkerMemoryReport`, unchanged. Sent with `re` in answer to `memory.query`, and **unprompted after every `prepared`, `unloaded` and `result`**, and after a run's `error` once the run had reached the model (not after a refusal such as `busy`, `unsupported_operation` or `not_materialized`, and not after `shutdown`). |

A model that isn't an MLXEngine package (the plugin's own code, like the demo's matmul) can't be resident in the
engine, so GaeaPluginKit charges its lane's declared footprint to the engine's governor as an external tenant while
it is prepared. The report then shows it only in `availableBytes`: `residents` and `transientReserveBytes` count
engine packages alone.

The host compares `report.physFootprintBytes` with its own `proc_pid_rusage` reading of the worker, and the declared
charge (`residentBytes + transientReserveBytes`) with the lane's manifest figures. A worker whose measured footprint
runs well past its declaration is a manifest bug, logged against the plugin version.

#### 3.2.1 The weights' volume

A lane that streams its weights from disk, or loads them lazily, can crash mid-run when the volume reads too slowly:
MLXEngine declares that floor as the lane's `QuantFootprint.minSustainedReadBytesPerSecond` (manifest
`resolved.minSustainedReadBytesPerSecond`), measures the volume at `prepare` with the page cache bypassed, and refuses
the load below the floor.
- **The measurement** comes back on `prepared` as `storage`: `volume` (its mount point), `read_bytes_per_s`, `protocol`?
  and `removable`? when known, and the engine's `advisories` (`kind`, `message`), such as a projected I/O time.
- **A refusal** is `error` code `storage_below_floor`, with `detail` `{volume, read_bytes_per_s, floor_bytes_per_s}`. It
  isn't retryable on that lane. Gaea remembers the volume's speed for the lane, and the scheduler falls back to the
  next lane that fits, with the `lane_fallback` warning (G-23). A lane named by the client is refused instead
  (`no_capacity`, saying the volume is too slow).
- Gaea also skips, before admitting a job, any lane whose floor is above a speed it has already measured for that
  models root.

### 3.3 Jobs

| Message | Dir | Fields | Meaning |
|---|---|---|---|
| `run` | H→W | `id`, `job`, `operation`, `model`, `lane`, `inputs {name: path or [paths]}`, `params`, `model_params`?, `adapters[]`?, `seed`?, `streams[]`?, `assets`?, `output_dir` | One job. `streams` names the outputs to stream (§3.3.1); `assets` gives the MES asset id behind each input value (§3.3.2). |
| `progress` | W→H | `re`, `job`, `stage`, `step`?, `of`?, `fraction`?, `message`?, `preview`? | `stage` is the worker's own phase (`encode_prompt`, `denoise`, `decode`). Gaea reports MES stage `running` with this detail. `preview` is `{path, media_type}`, an image the worker wrote under `output_dir` (a frame, a draft): Gaea sends it as the MES job's preview (Base §11) and deletes it. |
| `chunk` | W→H | `re`, `job`, `output`, `index`, `path`, `media_type`, `final`?, `encoding`?, `sample_rate`?, `channels`? | One piece of a streamed output, already written. For a stream the run asked for, a PCM file (§3.3.1). `result` still follows. |
| `result` | W→H | `re`, `job`, `outputs[]`, `effective`, `warnings[]`, `seconds` | Success. Each output has `path` and `media_type`, or a `value`. |
| `cancel` | H→W | `id`, `job` | Stop cooperatively. The run ends with `error` code `cancelled`, or with its `result` if it finished first. Nothing answers `cancel` itself. The host sends it only after the job's `run`: a worker ignores one for a job it doesn't have, and a job cancelled before its `run` is never sent. |
| `asset_removed` | H→W | `id`, `asset` | An MES asset is gone (§3.3.2). Nothing answers. |

`inputs` are paths even for text and data: Gaea writes a text input (an MES `prompt`, an `instruction`) to a UTF-8
`.txt` file and a data input (`points`) to a `.json` file in the job's spool, one file per value, and sends a list
when an input has several values. `params` arrive with the offer's `defaults` under what the request sent.

What the host has already done before `run` (plan §3.3): validated the MES request against the profile, chosen this
model and lane, admitted it to memory, and normalized `params` to the profile vocabulary. `model_params` (only `x-`
extension keys) and `adapters` reach the worker exactly as the client sent them (G-3). Each adapter keeps the client's
`id` and `strength`, and an `ic` adapter's images arrive as `inputs {role: path}`. Gaea adds what the worker needs to
fetch and apply it, so a worker keeps no adapter catalog of its own: `kind`, `format` and `source` (§4.3), taken from
the offer's `adapters_meta` or from the operator's registration (§4.8). Triggers and prompt templates have already
been applied to the text inputs. The worker owns the
model-specific mapping (size grid, steps, masks, tiling) and reports what it actually used in `effective`, which
Gaea merges into the MES result along with provenance and licences.

#### 3.3.1 Streamed outputs

An MES client may ask for an output as a stream (MES Base §7.2, RFC 0002): its samples arrive as `job.output_chunk`
events while the job runs, and MESKit writes the output's file from them. Gaea asks the worker with `run.streams`, the
names of the outputs to stream, and only for an offer whose `model.supports.stream` is true.

- **Each chunk is a file.** The worker writes the samples to a file under `output_dir` and sends `chunk` with its
  `path`, `media_type` `audio/pcm`, `encoding` `pcm_f32le` (32-bit float) or `pcm_s16le` (16-bit integer, for samples
  a model already made as integers), little-endian and interleaved, the model's own `sample_rate` and `channels`, and an `index` counted from 0 per output with no gaps. The last chunk has `final`, and
  an empty final chunk is allowed. Media still never travels in JSON (§1).
- **Gaea converts, forwards and deletes.** It converts each chunk to the client's stream format (encoding, rate,
  channels), forwards it, and deletes the file. A `pcm_s16le` chunk already in the client's format passes through
  untouched. MESKit splits and numbers what the client sees, and holds the final
  chunk until the job succeeds.
- **The result lists the output as `streamed`.** `{name, streamed: true}`, with no path or value. A worker that can't
  stream an output it was asked for returns it as a file instead, and Gaea sends that file's samples as the stream.
- **Cancelling.** A client that releases a streaming job (barge-in) has it cancelled. The worker must stop within one
  chunk.

`GaeaPluginKit` emits chunks with `RunContext.emit` and `EngineSession.emit`, and `EngineSession.stream` runs a
`StreamEmitting` package (MLXEngine contract 1.25) and sends each of its chunks as it arrives.

#### 3.3.2 Assets

An MES input may name an asset, a file a client keeps on the engine for reuse (Base §8.1): a voice reference cloned
from again and again. `run.assets` gives the asset id behind each input value, by input name, with `null` for a value
that isn't an asset. A worker may cache what it derives from an input (an encoded reference) only under that id, never
under the file's bytes, and only while the asset exists (Base §13 rule 6). When the asset is deleted or expires, or
its client unpairs, Gaea sends `asset_removed` to every running worker of a plugin with an Audio offer, and the
worker drops the cache within 60 s. A value that isn't an asset is never cached past its job.

#### 3.3.3 Video

Video reaches a worker in one form, as audio does (canonical 16-bit PCM WAV, Gaea 0.9.1), so a worker never decodes
what a client happened to send:
- **Inputs** are MP4 files (`video/mp4`): H.264 or HEVC video, and AAC audio when the input has sound. Gaea passes one
  already in that form through untouched, and converts anything else AVFoundation reads (QuickTime, ProRes, M4V, …)
  without changing its frame rate, size or length.
- **Outputs** are MP4 or QuickTime files (`video/mp4`, `video/quicktime`). Gaea reads their facts (duration, frame rate,
  frames, width, height, whether there's audio and its rate and channels) from the file, and converts to the client's
  `output` where the profile asks.
- Frames as images, when a model works on them, travel as PNG files (`image/png`) in a list input or output, in order.

#### 3.3.4 Meshes

Meshes travel as glTF 2.0 binary files (`model/gltf-binary`), MES Mesh 0.1's form (AB-T-0467):
- **Outputs** are GLBs by Mesh §1.1 and §1.2: one JSON and one BIN chunk, nothing outside the file, triangles with
  normals, +Y up. The worker writes the model's own placement and scale; Gaea centres or grounds the result and scales it
  to the request's `size_m` (§1.4) with a root node over the scene, writes the disclosure and licences into
  `asset.extras.mes` and `asset.copyright` (§1.11, §1.12), and renders the `preview` itself (§1.7). A worker needn't
  write a preview; one it writes is replaced.
- **Inputs**: a mesh input (`mesh.rig`) is passed as the client sent it, a GLB Gaea has read. An image input is
  upright (no orientation tag left to apply, Gaea 1.17.0): a PNG or JPEG as the client sent it, anything else, or a
  picture an orientation tag turns, as an upright PNG with its alpha kept. `params.background` tells the worker what to
  do with it: `alpha` (it has transparency and is already cut out: use its alpha as the mask), `remove` (cut the object
  out first) or `keep` (use the whole picture).
- **The camera** (`mesh.generate`, Mesh §3.1, RFC 0015, media-engine-spec v0.20.0; Gaea 1.17.0). An offer that states
  `supports.camera: true` reports, on every successful run, `effective.camera`: `{fov_x_deg, to_mesh, crop}`, the
  pinhole through which the model read the picture. `to_mesh` is the camera-to-world matrix, 16 numbers row-major,
  rigid, glTF's camera convention, **in the scene frame of the GLB the worker wrote**: Gaea composes its placement into
  it (`MeshCamera.placed`) and reports the placement itself as `effective["x-gaea.placement"]`, `{scale, offset}`.
  `crop` is `[x, y, w, h]` in pixels of the image input the worker received, which is upright. A worker that can't
  report a square-pixel camera for a run reports none and says so with a warning. Gaea refuses a camera that isn't
  rigid as the worker's error, and drops `effective.camera` from an offer that doesn't state the key.
- `params.resolution` is always set for an offer that lists `supports.resolutions`: the request's, or the offer's first.

**A part made to fit a body** (`mesh.generate_part`, Mesh §3.3, RFC 0009, media-engine-spec v0.14.0; AB-T-0482). A model makes one part of a character (hair first) for the body it goes
on, and the result is already placed on that body, so the rules above change:
- **`inputs.image`** is the picture, always upright (no orientation tag left to apply): a PNG or JPEG as the client sent
  it, anything else as a PNG with its alpha kept. `params.background` is `alpha` (the picture has transparency and is
  already cut out: use its alpha as the matte) or `remove` (it is opaque: cut the character out first). Gaea refuses an
  opaque picture for an offer without `supports.background_removal`, so a worker never sees `keep`.
- **`inputs.body`** is the body as the client sent it: a GLB, which a `.vrm` is. Gaea has read it as a GLB and checked
  nothing else, so it may break Mesh §1.1–1.2. It may be an MES asset (`run.assets.body`, §3.3.2).
- **`params.subject_box`**, when the request has one, is `{x, y, width, height}`: shares of that upright image from its
  top-left corner, each 0 to 1, with some area and inside the image. The worker turns it into pixels of the file it
  received (`GaeaPluginKit`'s `CharacterParts.pixelBox`: edges rounded outwards to whole pixels).
- **`params.part`**, **`params.physics`** and **`params.texture`** are always set: the request's, or the offer's first
  `supports.parts`, whether it has `supports.physics`, and its first `supports.textures` (else `atlas`). `physics` asks for chain bones and
  `VRMC_springBone`; `texture` is `atlas` or `none`.
- **The output** `mesh` is the part alone, in the body's coordinates, and otherwise a GLB by Mesh §1.1 and §1.2 (so
  extensions go in `extensionsUsed`, never `extensionsRequired`). Gaea writes `asset.generator`, `asset.copyright` and
  `asset.extras.mes` and renders the `preview`. It adds no root node and never moves, scales, grounds or decimates the
  part: every other member of the file's JSON and its BIN chunk reach the client as the worker wrote them (the JSON is
  re-encoded, so compare parsed values, not bytes). Its skin's root joint has the name and the place of the body's bone
  the part hangs from (§3.3; `MESCore`'s `GLB.bodyBone(for:)` finds it as the conformance suite does).
- Gaea reports `effective.background` (`alpha` or `remove`), and `part`, `physics`, `texture` and `subject_box` where the
  worker didn't.
- `GaeaPluginKit`'s `CharacterParts.request` maps such a run to MLXEngine's `CharacterPartRequest` (contract 1.63).

#### 3.3.5 Boxes

`image.locate` (MES Image §3.4, media-engine-spec v0.15.0; AB-T-0483) is an Image operation Gaea serves from MESKit's
table, each offer run as itself, because the image normalizer has no entry for it:
- **Inputs**: `image`, upright (an upright PNG or JPEG as sent, anything else as an upright PNG), and `prompt`, a text
  file.
- **`params.count`** is always set: the request's, else 1.
- **Output**: `boxes`, a value and not a file: `{"name": "boxes", "value": [{x, y, width, height, label?, score?}]}`.
  Each number is a share of the upright image from its top-left corner. An empty list means nothing was found, and is
  a result, not an error.
- **What the worker needn't do**: MESKit keeps each box inside the image, drops one with no area, sorts by score, cuts
  the list to `count`, and warns `nothing_found` on an empty one. A worker returns what its model gave.
- The offer's `model.limits.max_count` is the most boxes it returns; `model.supports.scores: false` says its boxes
  carry no score.

#### 3.3.6 Motions

A `motion` offer (MES Motion 0.1, RFC 0016, media-engine-spec v0.21.0; AB-A-0440) runs as itself. `motion.capture` takes a
video of one person and gives their motion as a clip:
- **Input**: `video`, an MP4 (§3.3.3). It may carry a rotation: read it upright. The request's shares of the picture are
  shares of the upright picture.
- **`params.start_s` and `params.end_s`** are always set: the span to read, in seconds of the input, inside it and within
  the offer's `max_duration_s`. Gaea has refused anything else before the worker runs. Read exactly that span.
- **`params.camera`** is always set: the request's, else the first the offer supports, `still` when it says nothing.
- **`params.subject`** `{time_s, x, y}`, when the request points at someone, always has its `time_s`. Follow the person
  at that point at that moment. With nobody there, fail; don't follow somebody else.
- **`params.fov_x_deg`** is there only when the request gave it.
- **Outputs**: `motion`, one file: a VRM Animation 1.0 GLB by Motion §1 (a T-pose at rest, facing +Z, feet on the
  floor; keys from 0, evenly spaced, for the whole span; one rotation track per bone and the hips' way; no finger bones
  unless the offer says `supports.fingers`). And `contacts`, exactly when the offer says `supports.contacts`: Motion
  §3.1's object as a value, or as a JSON file, since a minute of it doesn't fit one line (§1).
- **`effective`**: `fov_x_deg` (the request's or the model's guess), `lost` (the gaps where the person was out of sight,
  `[{start_s, end_s}]`, absent when there are none), and `subject` and `camera` as they ran. Gaea fills in the span, the
  camera and the subject where the worker says nothing.
- **Warnings** the worker may add: `several_people`, when others were in view and the request named nobody, and
  `cut_found`. `person_lost` is Gaea's, from `lost`.
- **`progress`**: a `stage` with one of Motion's names (`track`, `points`, `features`, `motion`, `export`) is the MES
  `phase`, with `step` and `of` counting in it. `fraction` is the whole run's, so it never starts over.
- **Nobody to follow** is an `error` with code `invalid_request` and `detail` `{"mes_code": "input_invalid",
  "reason": "person_not_found", "param": "video"}`, `param` `subject` when the request pointed at someone (§3.5).
- **What Gaea does**: it reads the clip and refuses one that breaks Motion §1, that isn't as long as the span, or whose
  contacts don't match it (`engine_error`), and writes the disclosure and the licence into its `asset`. It never moves,
  turns, smooths or resamples a clip.

GaeaPluginKit's `MotionCaptures` does the worker's half for a package with MLXEngine's `motionCapture` capability
(contract 1.72.0).

### 3.4 Stop

| Message | Dir | Fields | Meaning |
|---|---|---|---|
| `shutdown` | H→W | `id` | End any run with `cancelled`, flush, exit 0. Nothing answers. That `cancelled` error is the only line a worker may send after `shutdown`. |

### 3.5 Errors

`error` goes either way: `re` (the failed request), `job` (for a run), `code`, `message`, `retryable`, `detail`?.
Without `re` it is a protocol error about a line that couldn't be attributed.

| Code | Meaning |
|---|---|
| `cancelled` | The run was cancelled or the worker is shutting down. |
| `invalid_request` | The message was well formed but its fields don't make sense to this worker. For a `run`, `detail` may name the MES refusal: `mes_code` (`out_of_limits`, `input_invalid` or `unsupported_parameter`), `param`, and a `reason` the profile names (`person_not_found`, Motion §3.1; Gaea passes on no other). Gaea fails the job with that code; without one it is 400 `invalid_request`. |
| `unsupported_operation` | The model doesn't do that operation. |
| `unknown_model` | No such model or lane. A host that reads the manifest never causes this. |
| `not_materialized` | A run on a lane whose weights are missing (deleted behind Gaea's back). Retryable after `prepare`. |
| `materialize_failed` | A download failed. `detail` names the repo, revision and URL (MLXEngine's `MaterializeError.source`). |
| `out_of_memory` | The engine refused the load or run within its budget. |
| `storage_below_floor` | `prepare` refused: the weights' volume reads slower than the lane's floor (§3.2.1). `detail` has `volume`, `read_bytes_per_s` and `floor_bytes_per_s`. Not retryable on that lane. |
| `model_error` | The model failed. |
| `storage_failed` | A storage request failed (host to worker). |
| `busy` | A second run arrived during the first. |
| `protocol` | An unparseable or unknown line. |
| `internal` | Anything else. |

### 3.6 The plugin's store

A plugin keeps its own data (presets, caches of small derived facts) in a namespaced, versioned store inside
`gaea.sqlite` and never opens the database itself (G-5, G-16). The plugin id is implied by the connection.

| Message | Dir | Fields | Answer |
|---|---|---|---|
| `storage.get` | W→H | `id`, `namespace`, `key` | `storage.result {re, found, value?}` |
| `storage.put` | W→H | `id`, `namespace`, `key`, `value` (any JSON, ≤ 1 MiB) | `storage.result {re}` |
| `storage.delete` | W→H | `id`, `namespace`, `key` | `storage.result {re}` |
| `storage.query` | W→H | `id`, `namespace`, `prefix`?, `after`?, `limit`? (≤ 1000) | `storage.result {re, items[{key, value}], more}`, in key order |

A failure answers `error` with code `storage_failed`. The store's schema version and migrations are declared in the
manifest (§4.6); Gaea runs a plugin's migrations before it launches the new version.

## 4. manifest.json

`Contents/Resources/manifest.json`, sealed by the bundle's signature. **It is generated at build time** from the
plugin's code, so it can't drift from it: GaeaPluginKit's build step encodes `models[]` with MLXToolKit's own
`PackageManifest` and `ResolvedLane` (this repo's `tools/manifest-gen` does the same for the examples), and the plugin
declares the rest in code. Gaea keys are snake_case, like MES; objects the engine owns keep the engine's camelCase.

### 4.1 Identity

`manifest_version` (1), `id` (reverse-DNS; also the bundle id), `version` (semver), `protocol` (1), `min_gaea`,
`team` (the signing Team ID; it must match the signature), `repo` (the GitHub repo the plugin was added from, G-18),
`title`, `summary`, `license` (SPDX of the plugin's own code), `executable` (its file in `Contents/MacOS`), and
`engine {package, version, contract}` when the worker links MLXEngine.

### 4.2 models[]

One entry per MLXEngine package: `id`, `title`, `package` (the `PackageManifest`, unchanged), and `lanes[]`. A lane is
one configuration the plugin can run the package in, usually one per quant: `id`, `default`, and `resolved` (the
engine's `ResolvedLane`). The host schedules from `resolved` alone: `persistentBytes` and `peakTransientBytes` (and
where each came from), `activationScaling`, the weight sources, who materializes them, and which capabilities the
lane backs at its quant. Exactly one lane per model is the default; an operator setting may pick another.

### 4.3 offers[]

What Gaea advertises to MES clients. Each offer is one model for one operation:

- `operation`, `profile`, and `model` (a MES `ModelOffer`: licence, tiers, memory and speed class, adapters, notes);
- `lanes` that may serve it (default: all);
- `params`: the model's own options as `x-` extension parameters, rendered by MESFormsUI. Plugins ship no UI code.
  Gaea lists an option only on the operations whose offers declare it (fill, extend and erase also take the
  `image.fill` and `image.edit` offers they run on). An option the request sent that the model which ran doesn't
  declare never reaches the worker, so Gaea warns `param_ignored` for it (Gaea 1.15.1, AB-A-0388);
- `defaults` for profile-vocabulary params, and `limits` (pixels, sides, size multiple, images, seconds, frames,
  sample rates, and `max_layer_count` for `image.decompose`);
- `supports`: what the model does beyond the operation's required behaviour, by key, absent keys false:
  - `composite`, for an `image.decompose` model that returns its own reconstruction of the canvas (MES Image §3.2);
  - `image_to_image` (Gaea 1.7.1, AB-A-0267), for an `image.edit` model that can't paint a marked region of a picture
    in place. Gaea's fill, extend and erase show an edit model the region in magenta, tell it what to paint there,
    bring its result back to the picture's size and keep it only inside the region. Two kinds of model can't do that,
    and neither is offered on those operations: one that re-generates the picture from the input at a strength and
    doesn't follow an instruction about a region (Z-Image), and one whose result isn't the same framing as its input,
    such as an editor that crops to a trained aspect ratio (Fibo 2.0, AB-A-0297);
  - `masked_edit` (Gaea 1.11.0, AB-A-0299), for an `image.edit` model that takes a mask of its own. For `image.fill`
    and `image.extend` Gaea then shows it no marker. The `run` for such a job is an `image.edit` whose inputs are
    `images`, one picture as it is (for extend, the new canvas with its border filled from the edge pixels), and
    `mask`, one PNG at that picture's size, white where the model is to repaint and black elsewhere (any pixel the
    request's mask doesn't leave black is white); `instruction` is, on a fill, the request's prompt as typed (a sentence
    asking for a seamless fill when there is none) and, on an extend, a sentence asking to continue the scene into the
    masked area with the prompt in it; and `size` is the picture's, fitted to the offer's limits. The result
    must be at that size or at the picture's own (within 2 % of the aspect ratio): Gaea brings it to the picture's
    size and keeps it only inside the request's mask. A result at another framing, or a fill that hands the region
    back unchanged, is retried once with the next seed and then done by the inpainter (`model_fallback`). A model
    with this key is offered on fill and extend even when it also says `image_to_image`; `image.erase` still goes by
    the marker, so there `image_to_image` decides. An `image.edit` with no `mask` input is an ordinary edit;
- **the MES offer's own `supports` and `limits`** (Base §6.4, RFC 0003) go inside `model`, which is an MES
  `ModelOffer`, and Gaea serves them as given. An Audio offer declares there the facts and gates its profile names
  (Audio §4): `sample_rate` and `channels`, `languages`, `stream`, `seed: false` for an unseeded model, `voices` (a
  count), the per-operation keys (`voice_ref`, `emotions`, `cues`, `edits`, …), and limits such as `max_text_chars`
  and `max_duration_s`. MESKit gates, routes and warns from them;
- `voices`: the model's preset voices for this operation, MES `Voice` objects (`id`, `title`, `languages`, `tags`,
  `notes`, `sample`, `license`). Gaea serves them as the model's voice list (Base §6.5), and routes `voice` by it;
- `adapter_support`: which adapters the model takes for this operation, from its package's `AdapterSupport`:
  `base_model` (the package's adapter base id), `formats`, `kinds`, `max_count` and `strength {min, max}`. An offer
  without it takes no adapters, and Gaea attaches none of the operator's to it (§4.8);
- `adapters_meta`: host-side facts per adapter the plugin ships (trigger, prompt template, status, clearance per base
  model, size), with its `format` and its `source`: the Hugging Face `repo`, a pinned 40-hex `revision`, the `file`,
  its `sha256` and `bytes`.

A plugin may offer nothing (G-10's LLM plugin serves only helpers). The manifest declares no remote providers (G-12):
MES allows a `remote_provider` on an offer, so this is Gaea's policy, which the host enforces at install.

### 4.4 helpers[]

Operations Gaea itself calls and never offers to clients, named `x-<vendor>.<name>`: the prompt rewrite before a
generate, a smoke test. Each names its model and declares its params.

A prompt-enhance helper (`x-gaea.prompt.enhance`, G-10) also lists its `profiles`: for each, the image models it
rewrites prompts for, its policy (`required`, `recommended`, `optional`), the tasks it has instructions for, whether
it answers JSON, suggests a size or lays out a canvas, whether it needs the large backbone, and when a prompt goes as
typed (already JSON, or `detailed_at_words` long). The instructions stay in the plugin. Gaea reads these facts to
decide whether a prompt needs the model at all, and calls the helper only when it does.

The helper is a text model and never sees a job's pictures, so an edit's instruction (`imageEdit`) goes as typed
(`needs_vision`) unless the profile lists the task in `text_only_tasks`: the tasks it rewrites from the words alone.
Fibo 2.0's profile lists `imageEdit`, and puts the request in the imperative form the model was trained on.

The helper takes the prompt as a text input and `profile`, `task`, `mode` (`auto` or `always`), `target_size`,
`temperature` and `timeout_s` as params, with the run's `seed`. It answers with values: `prompt`, `outcome`,
`attempts`, and when they apply `failure`, `suggested_size` and `canvas`.

### 4.5 settings[]

Operator settings, rendered as forms in Gaea's console (G-17) and sent in `configure`. They replace environment
variables. Each has a `key`, `title`, `schema` (a MES parameter property with a `default`) and `apply`: `live`,
`reload_models` (unload and prepare the affected models) or `restart_worker`.

### 4.6 storage

`schema_version` and the ordered `migrations` ids of the plugin's store.

### 4.7 Rules beyond the schema

`tools/validate.py` checks these too:

- model ids and lane ids are unique, each model has exactly one default lane, and a lane that resolves a quant is
  named after it;
- every lane was resolved under the manifest's `engine.contract`;
- every offer names a model and lanes that exist, sits in its own profile, appears once per operation and model, and
  has at least one lane whose `resolved.capabilities` backs the operation;
- `adapters_meta` describes only adapters the offer lists, every adapter it lists has a `source`, and an offer that
  lists adapters declares `adapter_support` whose `kinds` and `formats` cover them and whose `max_count` is at least 1;
- declared params cover their `required` list;
- helpers name existing models; settings keys are unique and every default is valid;
- a plugin offers something or helps with something.

### 4.8 Adapters the operator registers

An adapter is weights on a base model, not a plugin, so it carries no code and no signature. Besides the adapters a
plugin ships, the operator adds a LoRA to a server by its Hugging Face repo URL for one of the server's models. Gaea
pins the repo's revision, takes the file's `sha256` and size from the hub, reads the licence from the model card, and
keeps the registration in gaea.sqlite. It offers the adapter on that model's offers whose `adapter_support` takes its
format, and sends its `kind`, `format` and `source` with each `run` that names it, exactly as for a shipped adapter.
An adapter whose licence is unknown, research-only or gated is opt-in. The worker fetches the file into the models
root and checks its `sha256`.

## 5. Escalation

When the host needs memory back, it climbs one rung at a time, moving on when a rung's wait runs out:

| Rung | Wait | Then |
|---|---|---|
| `unload` | 10 s for `unloaded` | `shutdown` |
| `shutdown` | 5 s for exit | SIGTERM |
| SIGTERM | 5 s for exit | SIGKILL |

A kill fails the running job and requeues it once. Client media is never lost: the client holds its inputs (ENG-10).
The spike measured SIGKILL returning 5.12 GB in 65 ms.

## 6. Versions

- **Additive changes** (a new optional field, a new message the other side may ignore, a new error code) keep
  protocol 1. Receivers ignore fields they don't know only where the schema allows it; the v1 schemas are closed, so
  a v1 host validating a newer worker's line sees the new field. Such changes therefore ship in the host first.
- **Anything else** is protocol 2. A host supports a range of protocols; the manifest's `protocol` and `min_gaea`
  decide whether Gaea offers a release at all.
- **The engine-owned objects** follow mlx-engine-swift's contract. `PackageManifest` is checked only at its top level
  and decoded with MLXToolKit; `ResolvedLane` is pinned field by field because the scheduler reads it.

## 7. Checking

```bash
python3 tools/validate.py
```

```bash
python3 tools/test_validator.py
```

```bash
python3 tools/make_examples.py
```

- **`validate.py`** checks every schema's references, the example manifests, and the transcripts in
  `examples/v1/gpp`. A transcript is the lines of a session, each prefixed `H ` or `W `, with a `# manifest:` header
  naming the manifest it runs against. Gaea ends each recorded session with `# exited: status N` or `# exited:
  signal N`, where the worker process ended. Requests still open when a worker exited without a shutdown are not
  errors, since the worker died and the host requeues its run (SRV-8), but no line may follow the exit. `--manifest <file>` checks one manifest (a plugin build runs it before
  signing); `--transcript <file>` checks one transcript.
- **`test_validator.py`** runs the negative cases: every fixture in `examples/v1/invalid` must fail with the error its
  `# expect:` line names, and each listed mutation of a valid manifest must be rejected.
- **Replays.** GaeaPluginKit's tests replay every transcript here: they send its `H` lines to the kit's worker
  (over a fake package) and compare each `W` line field by field, masking only `pid`, `seconds`, `date`, `kit` (the
  transcripts are kit-agnostic), the measured memory fields and computed output values. A comment `# stdin (not JSON): <text>` makes a replay send `<text>` as a
  raw line, so a transcript can show the answer to a line that isn't JSON.
- **`make_examples.py`** regenerates the example manifests (`models[]` from `tools/manifest-gen`, built on
  mlx-engine-swift) and refreshes the transcripts' manifest digests.

The JSON Schema core in `validate.py` is media-engine-spec's, unchanged, so Gaea and MES reject the same things. The
vendored MES schemas come from MESKit v0.5.0 (7f25bbb).
