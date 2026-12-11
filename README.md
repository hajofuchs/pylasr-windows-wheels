# pylasr wheels for QGIS on Windows

Prebuilt Windows wheels of **pylasr**, the Python bindings of [lasR](https://github.com/r-lidar/lasR)
(fast airborne LiDAR processing), compiled with MSVC for use inside **QGIS**. A QGIS plugin can
download them at installation time via [`manifest.json`](#using-the-wheels-from-a-qgis-plugin).

The wheels contain only `pylasr.pyd` (about 1 MB). GDAL, PROJ and Python come from QGIS itself, so
pylasr and QGIS use the same GDAL in the same process.

## Requirements

- QGIS for Windows (64-bit) whose **Python minor version** and **GDAL minor version** match a wheel
  below. The QGIS version itself does not matter.
- The Microsoft Visual C++ runtime 2015-2022 (x64): `msvcp140.dll`, `vcruntime140*.dll`, and
  `vcomp140.dll` for OpenMP. QGIS installers from OSGeo4W already ship these DLLs (package
  `msvcrt2019`). Otherwise install the
  [Visual C++ Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

## Available wheels

<!-- wheels:start -->
Release `lasR-0.22.0-2`: lasR 0.22.0 ([`333b014`](https://github.com/r-lidar/lasR/commit/333b014a83121a3500053153e14cf249aaac43bd))

| Wheel | Python | GDAL (DLL) | Tested with QGIS | Built with | SHA256 |
|---|---|---|---|---|---|
| [`pylasr-0.22.0+gdal311.2-cp312-cp312-win_amd64.whl`](https://github.com/hajofuchs/pylasr-windows-wheels/releases/download/lasR-0.22.0-2/pylasr-0.22.0%2Bgdal311.2-cp312-cp312-win_amd64.whl) | 3.12 | 3.11 (`gdal311.dll`) | 3.40.8 | Python 3.12.16, GDAL 3.11.0, MSVC 14.44.35207 | `3bd18f95cd9d71cc…` |
| [`pylasr-0.22.0+gdal313.2-cp312-cp312-win_amd64.whl`](https://github.com/hajofuchs/pylasr-windows-wheels/releases/download/lasR-0.22.0-2/pylasr-0.22.0%2Bgdal313.2-cp312-cp312-win_amd64.whl) | 3.12 | 3.13 (`gdal313.dll`) | 3.44.16 | Python 3.12.16, GDAL 3.13.3, MSVC 14.44.35207 | `99bd4ec30b57424c…` |
<!-- wheels:end -->

Wheel names follow `pylasr-<lasR version>+gdal<MAJOR><MINOR>[.<build>]-cp<PY>-cp<PY>-win_amd64.whl`. For
example, `+gdal313` means the wheel needs `gdal313.dll` (GDAL 3.13.x). A build number (`+gdal313.2`)
marks a rebuild of the same lasR version with changed patches; its release is tagged
`lasR-<version>-<build>`.

| QGIS release tested | Python | GDAL | PROJ |
|---|---|---|---|
| 3.44.16 LTR (OSGeo4W) | 3.12.16 | 3.13.3 | 9.8.1 |
| 3.40.8 LTR (standalone installer `QGIS-OSGeo4W-3.40.8-1.msi`) | 3.12.11 | 3.11.0 | 9.6.2 |

## Reference versions of the current build

| Component | Version |
|---|---|
| lasR | 0.22.0, commit [`333b014`](https://github.com/r-lidar/lasR/commit/333b014a83121a3500053153e14cf249aaac43bd) on `main` (submodule `lasR/`) |
| Compiler | MSVC 14.44 (Visual Studio 2022 Build Tools) |
| OpenMP runtime | `vcomp140.dll` (MSVC, OpenMP 2.0, redistributable) |
| Build tools | see [`build/build-constraints.txt`](build/build-constraints.txt) (setuptools, cmake, pybind11) |
| Build environment | QGIS 3.44.16 LTR / OSGeo4W: Python 3.12.16, GDAL 3.13.3, PROJ 9.8.1 |

Each wheel has a `<wheel>.json` file next to it with the exact build information: lasR commit,
patch checksums, versions, DLL dependencies and tested QGIS versions.

Earlier builds remain available in their releases, e.g.
[`lasR-0.22.0`](https://github.com/hajofuchs/pylasr-windows-wheels/releases/tag/lasR-0.22.0) (first 0.22.0
build, without the tree ID fix below) and
[`lasR-0.21.4`](https://github.com/hajofuchs/pylasr-windows-wheels/releases/tag/lasR-0.21.4).

## Changes made to lasR

Upstream lasR builds pylasr only with GCC/Clang. The patches in [`patches/`](patches/) make it
build with MSVC and work inside QGIS. `build_wheel.ps1` applies them to the pinned submodule.
Apart from the tree ID fix in `localmaximum.cpp`, the patches only touch build and portability
details.

**[`0001-msvc-portability-fixes-in-lasR-core.patch`](patches/0001-msvc-portability-fixes-in-lasR-core.patch)**

| File(s) | Change | Reason |
|---|---|---|
| `LASRcore/openmp.h`, `LASRapi/api.h` | Fallbacks for `omp_get_thread_limit()` / `omp_set_max_active_levels()` with OpenMP 2.x | MSVC's redistributable OpenMP runtime (`vcomp140`) implements OpenMP 2.0 only. The LLVM runtime (`/openmp:llvm`, `libomp140`) is not redistributable. |
| `ipf`, `sor`, `svd`, `localmaximum`, `nnmetrics`, `rasterize`, `writelax`, `triangulate` | Signed `int64_t` loop counters in `#pragma omp parallel for` | OpenMP 2.0 requires signed loop variables |
| `LASRstages/localmaximum.cpp` | Tree-top ID key from coordinates rounded to 1 mm instead of the integer X/Y (since build 2) | A CHM converted to points gets an integer origin per chunk, so `local_maximum_raster` gave the same tree top different IDs in neighbouring chunks/tiles. `region_growing` then split border-crossing crowns into pieces, most of them with an ID without tree top. |
| `LASRstages/localmaximum.cpp` | Tree IDs start at 1 instead of 0 (since build 2) | `region_growing` writes the ID into the crowns raster, so the crown of tree 0 could not be told apart from "no tree" (0) |
| `LASRcore/Grid.cpp` | Guard against division by zero in the overflow check | `rasterize()` with a negative resolution crashed the process on Windows |
| `vendor/ptd/PTD.cpp`, `vendor/geophoton/chm_prep.cpp` | Missing `<string>` / `<limits>` includes | Not included transitively by MSVC's standard library |

lasR 0.22.0 itself fixed two problems that needed patches for 0.21.4: `firstprivate` on class
members in `nnmetrics.cpp`/`rasterize.cpp`, and `<windows.h>` in LASzip's `mydefs.hpp`.

**[`0002-python-bindings-msvc-build-and-versioning.patch`](patches/0002-python-bindings-msvc-build-and-versioning.patch)**

| File(s) | Change |
|---|---|
| `python/CMakeLists.txt` | MSVC flags (`/bigobj /utf-8`, `NOMINMAX`, `_USE_MATH_DEFINES`); GDAL is required; no hard-coded include paths; module output path without the `Release\` subfolder; link-time optimisation off for MSVC; `PYLASR_VERSION` define |
| `python/msvc_basetsd_guard.h` (new) | Force-included where `Python.h` and lasR headers meet: `pyconfig.h` includes `basetsd.h`, whose `INT8`...`UINT64` collide with `AttributeType` |
| `python/setup.py`, `pyproject.toml`, `bindings.cpp` | One version source: lasR's `DESCRIPTION` (upstream hard-codes 0.21.0 / 0.17.4), plus an optional local label (`PYLASR_LOCAL_VERSION`). `pylasr.__version__` matches the wheel. ASCII-only build output. |
| `python/win_data_paths.cpp` (new), `setup.py` | Optional bundling of PROJ/GDAL data for standalone wheels (`PYLASR_BUNDLE_RUNTIME_DATA`). Disabled for the QGIS wheels, which use QGIS's data. |
| `python/tests/test_stage_results.py` | Platform-independent assertion of a GDAL error message; accepts LASlib's new header error message (lasR 0.22 LASlib update), which upstream's test still expects in the old form |

## Building with MSVC

### Prerequisites

- [Visual Studio 2022 Build Tools](https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022)
  with the workload "Desktop development with C++"
- Git for Windows
- The target QGIS installed via the [OSGeo4W network installer](https://qgis.org/download/) with
  the packages `qgis-ltr` (or `qgis`), `gdal-devel` (GDAL headers and import library) and
  `python3-pip`

### Build

```bat
git clone --recurse-submodules https://github.com/hajofuchs/pylasr-windows-wheels.git
cd pylasr-windows-wheels
build\build_wheel.bat -OSGeo4WRoot C:\OSGeo4W -BuildNumber 2
```

`-BuildNumber` is only needed for a rebuild of an already released lasR version (current: 2).

The script:

1. Applies the patches to `lasR/`.
2. Builds the wheel with QGIS's Python against QGIS's GDAL.
3. Fails if `pylasr.pyd` would need a DLL that neither QGIS nor the VC++ runtime provides.
4. Writes `dist\<wheel>` and `dist\<wheel>.json`.

The compiler log is in `work\build.log`. The `.bat` wrapper only bypasses the PowerShell execution
policy for this call. `build\build_wheel.ps1` takes the same parameters (`Get-Help .\build\build_wheel.ps1`).

### Test

```bat
build\test_in_qgis.bat -OSGeo4WRoot C:\OSGeo4W -Gui
```

This runs [`scripts/smoke_test.py`](scripts/smoke_test.py) twice:

- In QGIS's Python environment: six pipelines (LAS I/O, multithreaded rasterize, CSF, DTM,
  CHM + pit fill, EPSG CRS) and lasR's Python unit tests.
- With `-Gui`, inside the QGIS application itself, where GDAL is already loaded as in a real
  plugin. A QGIS window opens and closes automatically.

Successful runs add the QGIS version to `qgis_tested` in `<wheel>.json`.

## Building for other Python and QGIS versions

A wheel depends only on the **Python minor version** and the **GDAL minor version**. To support
another QGIS release:

- **Locally (recommended):** install that QGIS with OSGeo4W, plus `gdal-devel`, in its own folder,
  then run `build\build_wheel.bat -OSGeo4WRoot <that folder>`. Python, GDAL and the QGIS version are
  detected automatically, and the wheel gets the right tags. Test it with `build\test_in_qgis.bat`.
- **Older QGIS release or standalone installer (`.msi`):** OSGeo4W's `osgeo4w-setup.exe` only
  installs the *current* package versions, but the server keeps every old package. Install the
  QGIS release with its standalone installer (e.g. `QGIS-OSGeo4W-3.40.8-1.msi` from
  <https://download.qgis.org/downloads/>), then let `get_gdal_sdk.bat` download the `gdal-devel`
  package of exactly the GDAL that QGIS ships (read from its `etc\setup\installed.db`) into `sdk\`.
  The installer omits Python's headers, so build with any CPython of the same minor version:
  ```bat
  build\get_gdal_sdk.bat -QgisRoot "C:\Program Files\QGIS 3.40.8"
  build\build_wheel.bat -OSGeo4WRoot "C:\Program Files\QGIS 3.40.8" -GdalRoot sdk\gdal-devel-3.11.0-1 ^
      -PythonExe C:\OSGeo4W\apps\Python312\python.exe -BuildNumber 2
  build\test_in_qgis.bat -OSGeo4WRoot "C:\Program Files\QGIS 3.40.8" -Gui
  ```
  The QGIS installation is not modified.
- **Different Python, same GDAL:** pass any CPython of the target minor version, e.g.
  `build\build_wheel.bat -OSGeo4WRoot C:\OSGeo4W -PythonExe C:\Python313\python.exe`. Only the
  GDAL headers and import library are taken from OSGeo4W.
- **GitHub Actions:** [`.github/workflows/build-wheels.yml`](.github/workflows/build-wheels.yml)
  builds and tests wheels for a list of Python versions ("Run workflow", input e.g. `3.12,3.13`).
  OSGeo4W is a rolling repository, so CI always builds against the *current* OSGeo4W GDAL.
  Wheels for QGIS releases with an older GDAL must be built locally against that installation.

## Publishing a release

Each lasR version gets one release, tagged `lasR-<version>`, containing every wheel, its
`.whl.json` and a `manifest.json`.

- **Manual (wheels built and tested locally):**
  ```bat
  python scripts\make_manifest.py --tag lasR-0.22.0-2 --update-readme
  ```
  Commit the updated README. Then create the release `lasR-0.22.0-2` on GitHub and upload
  `dist\*.whl`, `dist\*.whl.json` and `dist\manifest.json` through the web page, which keeps the
  `+` in the file names. Afterwards check that one wheel URL from `manifest.json` downloads.
- **CI:** push a tag `lasR-<version>`. The workflow builds the versions in `DEFAULT_PYTHON_VERSIONS`,
  tests them and publishes the release with the manifest.

To collect wheels of several Python/GDAL combinations in one release, put all their `.whl` and
`.whl.json` files in `dist\` before running `make_manifest.py`.

## Using the wheels from a QGIS plugin

The plugin lives in its own repository. The interface between the two is `manifest.json`:

```
https://github.com/hajofuchs/pylasr-windows-wheels/releases/download/lasR-0.22.0-2/manifest.json   (pinned)
https://github.com/hajofuchs/pylasr-windows-wheels/releases/latest/download/manifest.json        (newest)
```

```json
{
  "schema": 1,
  "lasr_version": "0.22.0",
  "lasr_commit": "333b014a83121a3500053153e14cf249aaac43bd",
  "wheels": [
    {
      "file": "pylasr-0.22.0+gdal313.2-cp312-cp312-win_amd64.whl",
      "url": "https://github.com/.../pylasr-0.22.0+gdal313.2-cp312-cp312-win_amd64.whl",
      "sha256": "...", "python": "3.12", "gdal": "3.13", "gdal_dll": "gdal313.dll",
      "pylasr_version": "0.22.0+gdal313.2", "qgis_tested": ["3.44.16"]
    }
  ]
}
```

[`examples/install_pylasr.py`](examples/install_pylasr.py) is a tested reference implementation
to copy into the plugin. It:

1. Selects the wheel by `sys.version_info` and `osgeo.gdal.__version__`.
2. Downloads it with `QgsBlockingNetworkRequest`, so QGIS proxy settings apply, and follows
   GitHub's redirect.
3. Verifies the SHA256.
4. Extracts it to `<profile>/python/dependencies/pylasr-<version>` and adds that folder to
   `sys.path`.

Notes for the plugin:

- **No pip.** Inside QGIS, `sys.executable` is the QGIS application, not `python.exe`. A wheel
  containing a single module only needs to be unzipped.
- **Ask the user before downloading** binaries, and show the source URL.
- **Updates go into a new folder.** A loaded `.pyd` cannot be replaced while QGIS runs, so each
  version gets its own folder. Older folders can be deleted at the next start.
- **No matching wheel:** show the user's Python/GDAL version and a link to this repository.

## Updating to a new lasR version

```bat
cd lasR
git checkout -- . & git fetch & git checkout <new commit>
cd ..
build\build_wheel.bat -OSGeo4WRoot C:\OSGeo4W
```

If a patch no longer applies, rebase it:

1. Apply it with `git apply --3way` inside `lasR/` and resolve the conflicts.
2. Regenerate the patch with `git diff`.
3. Update the tables above.
4. Commit the new submodule commit together with the patches.

## Repository layout

```
lasR/                       upstream lasR (git submodule, pinned commit)
patches/                    MSVC/QGIS changes applied to lasR at build time
build/build_wheel.ps1|.bat  build script
build/get_gdal_sdk.ps1|.bat GDAL headers/import library matching a QGIS installation (-> sdk/)
build/test_in_qgis.bat      test in QGIS (wrapper for scripts/test_in_qgis.ps1)
build/build-constraints.txt pinned build dependencies
scripts/smoke_test.py       wheel test (QGIS, QGIS Python or plain Python)
scripts/qgis_gui_test.py    runs the smoke test inside the QGIS application
scripts/make_manifest.py    manifest.json + wheel table in this README
examples/install_pylasr.py  reference installer for QGIS plugins
.github/workflows/          CI build and release
```

## License

GPL-3.0, like lasR (see [LICENSE](LICENSE)). The wheels contain lasR and its vendored libraries
(LASlib/LASzip, Eigen, nanoflann, delaunator, CSF, …); their licences are listed in
[`lasR/inst/COPYRIGHTS`](https://github.com/r-lidar/lasR/blob/main/inst/COPYRIGHTS). GDAL, PROJ,
Python and the MSVC runtime are not included; they are provided by QGIS.

This is an unofficial build. Report problems with the lasR algorithms upstream at
[r-lidar/lasR](https://github.com/r-lidar/lasR/issues) and problems with these wheels in this
repository.
© HAWK Forest Monitoring Lab (Hans Fuchs)
