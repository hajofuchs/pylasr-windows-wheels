"""Runs scripts/smoke_test.py inside the QGIS desktop application.

Started by scripts/test_in_qgis.ps1 -Gui via "qgis-ltr.bat --nologo --noplugins --code <this file>".
This is the situation of a real plugin: QGIS has already loaded its GDAL/PROJ DLLs before pylasr.
Paths are passed in environment variables because QGIS executes this file without arguments.
"""

import contextlib
import io
import os
import sys
import traceback

from qgis.core import QgsApplication
from qgis.PyQt.QtCore import QTimer


def run():
    log = io.StringIO()
    code = 1
    try:
        sys.path.insert(0, os.path.join(os.environ["PYLASR_REPO"], "scripts"))
        import smoke_test
        with contextlib.redirect_stdout(log):
            code = smoke_test.main([os.environ["PYLASR_TEST_WHEEL"], "--record"])
    except SystemExit as e:
        code = e.code
    except Exception:
        log.write(traceback.format_exc())
    with open(os.environ["PYLASR_TEST_LOG"], "w", encoding="utf-8") as f:
        f.write(log.getvalue())
        f.write(f"\nEXIT {code}\n")
    QgsApplication.exit(0)


QTimer.singleShot(0, run)
