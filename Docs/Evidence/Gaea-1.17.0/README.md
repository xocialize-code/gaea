# Gaea 1.17.0: the camera a mesh was read through (AB-A-0396), with gaea-plugin-trellis2 0.4.0

vrmx-studio asked on 2026-12-08 to project a picture back onto the mesh TRELLIS.2 made from it (AB-A-0394). That needs
the camera through which the model read the picture. mlx-apps added it to MES as RFC 0015 (media-engine-spec
0.20.0): `supports.camera` on a generate offer, and `effective.camera` `{fov_x_deg, to_mesh, crop}`, where `to_mesh` is
camera-to-world in the returned file's frame (row-major, glTF convention, rigid) and the crop is in pixels of the
upright input. mlx-3d made Pixal3D report its crop (mlx-trellis2-swift 0.19.0, AB-A-0395).

- **Gaea 1.17.0** composes its own placement into the worker's camera (`GaeaEngine.placedCamera`, MESCore's
  `MeshCamera.placed`: position s·c + t, rotation kept). A worker reports the camera in the GLB it wrote, so its copy
  under `x-gaea.worker` is the unplaced one. It drops a camera from an offer without `supports.camera`, and fails the
  job if the camera isn't rigid. Every `mesh.generate` result now carries `x-gaea.placement` `{scale, offset}`. A
  turned JPEG or PNG reaches a `mesh.generate` worker upright, as `generate_part`'s already did.
- **gaea-plugin-trellis2 0.4.0** (needs Gaea 1.17.0) states `supports.camera` on `pixal3d-1024` and `-1536` and
  reports the camera on every Pixal3D job (`CameraReport`): the field of view and pose from the package's response, and
  the crop from the GLB's `asset.extras.trellis2.pixal3d_crop`. A picture the package stretched because the matte found
  nothing reports no camera and warns `camera_unavailable`.

## Results

| Check | Build | Result | Record |
|---|---|---|---|
| Unit tests (`MeshTests.theCameraFollowsThePlacement`, `aTurnedPictureIsSentUpright`; plugin's `pixal3dReportsItsCameraAndStockDoesNot`, `theCameraComesFromTheResponseAndTheCropFromTheGLB`) | local 1.17.0 | Gaea: 150 tests in 27 suites passed (`GAEA_TEST_SKIP_TRAP=1 swift test`); trellis2 0.4.0: 10 tests passed (`swift test`) | — |
| Plugin golden (`scripts/golden.sh`): every case over GPP against `trellis2-inproc` | trellis2 0.4.0 dist | **50 passed, 0 failed**. Stock TRELLIS.2 GLBs are byte for byte 0.3.0's; Pixal3D's BIN chunks are 0.3.0's (the JSON adds the crop); each camera is in-process's | `/Volumes/DEV_VOL1/Evidence/trellis2-camera/golden/` |
| MES conformance 0.20.0 with the demo 0.6.1 from GitHub and trellis2 0.4.0 from a stand-in, `--job-timeout 1800` | local 1.17.0 | **64 passed, 0 failed, 61 skipped**: Base, Image, Audio and Mesh 0.1 conform; no crash rows. MESH-019 passes on Pixal3D itself for the first time (it had passed only on the mock): `pixal3d-1024` and `-1536` report 20° over the ball's crop `[31, 31, 194, 194]`, composed with the placement; `trellis2-512` reports none, as its offer states | [local/conformance/report.md](local/conformance/report.md) |
| [tools/acceptance-trellis2.sh](../../../tools/acceptance-trellis2.sh) `ONLY=camera` (sections 1 and 10), trellis2 0.4.0 from a stand-in | local 1.17.0 | **14 passed, 1 failed**, then 15 of 15 with the remove check rewritten (below) | [local/acceptance.log](local/acceptance.log) |
| The same, `REPO_FROM=github`: Gaea 1.17.0 from GitHub (the published zip: digest checked, notarized and stapled) and trellis2 0.4.0 from GitHub | 1.17.0 from GitHub | **15 passed, 0 failed**, the new remove check included; every number the same as the local run's (the same GLBs) | [released/acceptance.log](released/acceptance.log) |

What section 10 showed, on `fox-cutout.png` ×3 pasted at (140, 300) on a 1600×1100 transparent canvas (an off-centre,
non-square picture), `pixal3d-1024`, grounded, `size_m` 2:
- `effective.camera` is 20°, rigid, and its crop `[189.06, 387.5, 671.875, 671.875]` is a square in the canvas's
  pixels. `x-gaea.placement` is `{scale 2.2508, offset [-0.0008, 1.0078, -0.1937]}`, and the camera is the worker's
  with that composed in ([local/job-camera.json](local/job-camera.json)).
- Gaea's GLB projected through `effective.camera` puts every vertex on the pixel where in-process's GLB through
  in-process's camera puts it: at most 2.27e-13 px over 35,347 vertices ([local/camera-compare.txt](local/camera-compare.txt)).
- The silhouette through the camera against the canvas's alpha: IoU 0.986, every face in front
  ([local/camera-iou.txt](local/camera-iou.txt)).
- The same canvas made opaque (flattened on grey) and cut out by BiRefNet (`background: remove`): the crop is a square
  in the received picture's pixels, not the 1024-px matte's, and every vertex lands on in-process's pixel (1.61e-13 px).

**The fixture's edge matters.** Pixal3D fills out to any alpha above zero. On the first run the canvas kept the
cut-out's feathered edge (295,995 pixels above 0, 266,826 above 127), the mesh covered the feather, and the IoU was
0.908 (`/Volumes/DEV_VOL1/Evidence/trellis2-camera/local-soft-edge/`). With a hard edge it is 0.986. A client comparing a silhouette should threshold
the alpha it sent the way the model reads it.

**The remove check was rewritten after the run.** It asked for IoU ≥ 0.9 against the canvas's alpha and got 0.531:
BiRefNet cuts out the fox, not the photo's oval behind it, so the silhouette is smaller than the alpha. The check now
asks that ≥ 98 % of the silhouette lie inside the canvas's alpha and cover ≥ 40 % of it. A crop left in the 1024-px
frame would be 1.56 times off and fail it; a sideways error of a few tens of pixels would not. The same files score
100 % inside, covering 53 % ([local/camera-remove-iou.txt](local/camera-remove-iou.txt)). The from-GitHub run of the
released builds ran the new check and passed.

## The conformance run that crashed

Conformance 0.20.0 with trellis2 0.4.0 alone ended 16 passed, 24 failed, all one cascade. With no other plugin, the
suite's first Base job (BASE-020) went to `mesh.generate` with its 64×48 opaque gradient. BiRefNet kept nothing,
the structure came out empty, and mlx-trellis2-swift's mesh bake trapped (`precondition(faceCount >= 1)`,
`BVHTree.swift:125`, from `MeshBake.swift:71`). Gaea requeued the job once, failed it, crashed a third time on the
next, and quarantined the plugin, as it should (G-26). Every later mesh test got 404 `unknown_operation`.

The trap reproduces in-process (`trellis2-inproc`, exit 133) and with the published 0.3.0 through
`gaea-plugin-check`, so it predates 0.4.0. With `background: keep` the same picture makes a mesh. Asked of mlx-3d
as AB-A-0397: throw a typed error when the structure is empty. The rows, log and sessions are on
`/Volumes/DEV_VOL1/Evidence/trellis2-camera/conformance-trellis2-only/`; the repro on `…/empty/`.

Earlier releases ran conformance with the demo beside the model plugins, so the Base tests ran on the demo's image
operations. The rerun did the same (the row above).

Pictures, GLBs and previews stay on `/Volumes/DEV_VOL1/Evidence/trellis2-camera/` and out of git.
