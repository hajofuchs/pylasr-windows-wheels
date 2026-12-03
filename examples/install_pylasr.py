"""Reference implementation: install pylasr into QGIS from this repository's releases.

Copy this file into the QGIS plugin and call ensure_pylasr() before using pylasr. It
  * checks whether pylasr is already importable,
  * picks the wheel matching QGIS's Python and GDAL version from manifest.json,
  * downloads it through QGIS's network manager (proxy settings apply) and verifies SHA256,
  * extracts it into <QGIS profile>/python/dependencies/pylasr-<version> and adds that to sys.path.

pip is not used: inside QGIS, sys.executable is the QGIS application, not python.exe.
Ask the user for consent before calling ensure_pylasr(download=True).
"""

import hashlib
import io
import json
import os
import shutil
import sys
import zipfile

from osgeo import gdal
from qgis.core import QgsApplication, QgsBlockingNetworkRequest
from qgis.PyQt.QtCore import QUrl
from qgis.PyQt.QtNetwork import QNetworkRequest

# Pin a release tag for reproducible plugin versions; ".../releases/latest/download/manifest.json"
# always points to the newest release.
MANIFEST_URL = "https://github.com/hajofuchs/pylasr-windows-wheels/releases/download/lasR-0.22.0-2/manifest.json"


class PylasrInstallError(RuntimeError):
    pass


def _download(url):
    request = QNetworkRequest(QUrl(url))
    # GitHub release assets redirect to another host
    request.setAttribute(QNetworkRequest.RedirectPolicyAttribute, QNetworkRequest.NoLessSafeRedirectPolicy)
    blocking = QgsBlockingNetworkRequest()
    if blocking.get(request, forceRefresh=True) != QgsBlockingNetworkRequest.NoError:
        raise PylasrInstallError(f"Download failed: {url}\n{blocking.errorMessage()}")
    return bytes(blocking.reply().content())


def dependencies_dir():
    return os.path.join(QgsApplication.qgisSettingsDirPath(), "python", "dependencies")


def select_wheel(manifest):
    python = "%d.%d" % sys.version_info[:2]
    gdal_version = ".".join(gdal.__version__.split(".")[:2])
    for wheel in manifest["wheels"]:
        if wheel["python"] == python and wheel["gdal"] == gdal_version:
            return wheel
    available = ", ".join(f"Python {w['python']}/GDAL {w['gdal']}" for w in manifest["wheels"])
    raise PylasrInstallError(
        f"No pylasr wheel for Python {python} and GDAL {gdal_version} (this QGIS). Available: {available}")


def _activate(target):
    if target not in sys.path:
        sys.path.insert(0, target)
    try:
        import pylasr
    except ImportError as e:
        raise PylasrInstallError(
            f"pylasr could not be loaded ({e}). Install the Microsoft Visual C++ Redistributable "
            "2015-2022 (x64): https://aka.ms/vs/17/release/vc_redist.x64.exe") from e
    return pylasr


def ensure_pylasr(download=True, manifest_url=MANIFEST_URL):
    """Returns the pylasr module, installing it first if necessary."""
    try:
        import pylasr
        return pylasr
    except ImportError:
        pass

    if sys.platform != "win32":
        raise PylasrInstallError("These pylasr wheels are for QGIS on Windows only.")

    deps = dependencies_dir()
    installed = sorted(d for d in os.listdir(deps) if d.startswith("pylasr-")) if os.path.isdir(deps) else []
    if not download:
        if not installed:
            raise PylasrInstallError("pylasr is not installed.")
        return _activate(os.path.join(deps, installed[-1]))

    wheel = select_wheel(json.loads(_download(manifest_url)))
    target = os.path.join(deps, "pylasr-" + wheel["pylasr_version"])
    if not os.path.isdir(target):
        data = _download(wheel["url"])
        if hashlib.sha256(data).hexdigest() != wheel["sha256"]:
            raise PylasrInstallError(f"Checksum mismatch for {wheel['file']}")
        partial = target + ".partial"
        shutil.rmtree(partial, ignore_errors=True)
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            z.extractall(partial)
        os.replace(partial, target)
    return _activate(target)
