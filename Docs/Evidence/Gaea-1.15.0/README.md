# Gaea 1.15.0: the operator's browser origins

Answers AB-A-0384 (vrmx-studio's web hair editor calling Gaea from a page), with media-engine-spec 0.18.0 answering
AB-A-0385 (CORS for allowlisted origins, RFC 0013). Runs on 2026-12-05 on an M5 Max (Mac17,14, 128 GB, macOS 27.3).

| Run | Build | Result | Evidence |
|---|---|---|---|
| Unit tests (`GAEA_TEST_SKIP_TRAP=1 swift test`) | this checkout | 145 passed in 26 suites | |
| [tools/acceptance-origins.sh](../../../tools/acceptance-origins.sh) | the signed Release build | **24 passed, 0 failed** | [local/acceptance-origins.log](local/acceptance-origins.log), [local/preflight.txt](local/preflight.txt) |
| MES conformance 0.18.0 with the demo from GitHub and `--origin http://127.0.0.1:5185` | the same | **60 passed, 0 failed, 63 skipped**; Base, Image, Audio and Mesh 0.1 conform; BASE-007 (the allowlisted origin) passes | [local/conformance/report.md](local/conformance/report.md) |
| A real browser (the app's built-in Chromium pane) | the same | a page on `http://127.0.0.1:5199`, allowed with `--allow-origin`, read `GET /operations` (200, `MES-Request-Id` exposed) and a preflighted `POST /jobs` with a JSON body, whose 404 `unknown_operation` it could read | below |

## What each part was checked by

- **The list** (`AllowedOrigins`, `mes.allowed_origins` in gaea.sqlite). `AllowedOriginsTests`: origins kept as a
  browser sends them (scheme and host lower-cased, a default port dropped, IPv6 bracketed); `null`, `*`, wildcards,
  paths, queries, fragments, user info and schemes other than http and https refused; empty by default; one change at a
  time; a host serving the stored list and its launch's own, and a change applied at once.
- **Applied live.** `GaeaHost.changeOrigins` writes the list and calls media-engine-spec 0.18.0's
  `MESEngineServer.setAllowedOrigins`, so `gaea origins add` and Settings take effect on the next request. The
  acceptance's section 4 shows an origin refused, added and answered, then removed and refused, with no restart.
- **The CLI, the flag and Settings.** `gaea origins [add | remove <origin>]` (sections 4 and 5); `--allow-origin` kept
  for one launch only (section 5) and `--allow-origin null` stopping the launch with exit 2. Settings' General tab was
  rendered with two origins (`--snapshot` now includes it); its Add and Remove buttons call `changeOrigins` and weren't
  clicked.
- **The browser.** A static page served by `python3 -m http.server 5199` in the built-in browser pane, against a
  scratch Gaea started with `--allow-origin http://127.0.0.1:5199`. Port 5185 wasn't used because the hair editor
  itself was serving there.

## Not checked

- **An `image.edit` from the hair editor itself.** That is vrmx-studio's step, once they build against this release.
- **https://vrmxstudio.com calling 127.0.0.1.** The preflight's `Access-Control-Allow-Private-Network: true` is in
  the acceptance, but no public https page was run against Gaea. Safari's handling of an https page calling
  `http://127.0.0.1` wasn't tried.
- **Paired mode.** The acceptance runs in open mode; media-engine-spec's own tests cover a preflight needing no token
  in paired mode.
