"""Smoke test for a pylasr wheel.

Installs the wheel the way a QGIS plugin does (unzip + sys.path, no pip), imports it and runs
real pipelines on the lasR example data. Works with any Python whose version matches the wheel:

  * QGIS Python environment:  python-qgis-ltr.bat scripts\\smoke_test.py dist\\pylasr-...whl --record
  * plain Python (CI):         python scripts\\smoke_test.py dist\\pylasr-...whl --dll-dir C:\\OSGeo4W\\bin

--record adds the QGIS version (if qgis.core is importable) to "qgis_tested" in <wheel>.json.
--suite additionally runs lasR's Python unit tests against the extracted wheel.
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile
import zipfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LASR = os.path.join(REPO, "lasR")
EXTDATA = os.path.join(LASR, "inst", "extdata")


def install(wheel, target):
    with zipfile.ZipFile(wheel) as z:
        z.extractall(target)
    sys.path.insert(0, target)


def wheel_version(wheel):
    return os.path.basename(wheel).split("-")[1]


def check(name, ok, detail=""):
    print(f"[{'PASS' if ok else 'FAIL'}] {name}{': ' + detail if detail else ''}", flush=True)
    if not ok:
        raise SystemExit(1)


def run_pipelines(pylasr, out):
    example = os.path.join(EXTDATA, "Example.las")
    forest = os.path.join(EXTDATA, "MixedConifer.las")

    def execute(name, pipeline, files, ncores, outputs):
        if ncores > 1:
            pipeline.set_concurrent_points_strategy(ncores)
        else:
            pipeline.set_sequential_strategy()
        pipeline.set_verbose(False)
        pipeline.set_progress(False)
        result = pipeline.execute(files)
        missing = [o for o in outputs if not os.path.isfile(o)]
        check(name, result["success"] and not missing, f"missing {missing}" if missing else "")

    p = lambda f: os.path.join(out, f)  # noqa: E731
    execute("read + write LAS", pylasr.info() + pylasr.write_las(p("copy.las")), [example], 1, [p("copy.las")])
    execute("rasterize metrics (4 threads)",
            pylasr.rasterize(2.0, 2.0, ["z_mean", "z_p95", "count"], ofile=p("metrics.tif")),
            [forest], 4, [p("metrics.tif")])
    execute("CSF ground classification (4 threads)",
            pylasr.classify_with_csf() + pylasr.write_las(p("csf.las")), [forest], 4, [p("csf.las")])
    tri = pylasr.triangulate(filter=["Classification == 2"])
    execute("DTM from triangulation", tri + pylasr.rasterize_triangulation(tri, 1.0, p("dtm.tif")),
            [forest], 1, [p("dtm.tif")])
    chm = pylasr.rasterize(0.5, 0.5, ["max"], ofile=p("chm.tif"))
    execute("CHM + pit fill (4 threads)", chm + pylasr.pit_fill(chm, ofile=p("chm_filled.tif")),
            [forest], 4, [p("chm.tif"), p("chm_filled.tif")])
    execute("set_crs EPSG (needs PROJ data)", pylasr.set_crs(2949) + pylasr.write_las(p("crs.las")),
            [example], 1, [p("crs.las")])


def run_suite(target):
    env = dict(os.environ, PYTHONPATH=os.pathsep.join([target, os.environ.get("PYTHONPATH", "")]))
    cwd = os.path.join(LASR, "python")
    for args in (["tests/run_tests.py"], ["-m", "unittest", "tests.test_stage_results"]):
        code = subprocess.call([sys.executable] + args, cwd=cwd, env=env)
        check("lasR test suite: " + " ".join(args), code == 0, f"exit code {code}")


def qgis_version():
    try:
        from qgis.core import Qgis
        return Qgis.QGIS_VERSION.split("-")[0]
    except Exception:
        return None


def record(wheel, version):
    info_file = wheel + ".json"
    with open(info_file, encoding="utf-8") as f:
        info = json.load(f)
    tested = set(info.get("qgis_tested") or [])
    tested.add(version)
    info["qgis_tested"] = sorted(tested, key=lambda v: [int(x) for x in v.split(".")])
    with open(info_file, "w", encoding="utf-8") as f:
        json.dump(info, f, indent=2)
    print(f"Recorded QGIS {version} in {info_file}")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("wheel")
    parser.add_argument("--dll-dir", action="append", default=[], help="extra DLL directory (e.g. OSGeo4W\\bin)")
    parser.add_argument("--suite", action="store_true", help="also run lasR's Python unit tests")
    parser.add_argument("--record", action="store_true", help="record the QGIS version in <wheel>.json")
    args = parser.parse_args(argv)

    wheel = os.path.abspath(args.wheel)
    for d in args.dll_dir:
        os.add_dll_directory(os.path.abspath(d))

    target = tempfile.mkdtemp(prefix="pylasr-smoke-")
    out = tempfile.mkdtemp(prefix="pylasr-out-")
    install(wheel, target)

    import pylasr
    qgis = qgis_version()
    print(f"Python {sys.version.split()[0]}, QGIS {qgis or '-'}, PROJ_DATA={os.environ.get('PROJ_DATA') or '-'}")
    check("import from extracted wheel", os.path.dirname(os.path.abspath(pylasr.__file__)) == target, pylasr.__file__)
    check("__version__", pylasr.__version__ == wheel_version(wheel), pylasr.__version__)
    check("OpenMP", pylasr.has_omp_support() and pylasr.available_threads() > 1,
          f"{pylasr.available_threads()} threads")

    run_pipelines(pylasr, out)
    if args.suite:
        run_suite(target)

    print("ALL CHECKS PASSED")
    if args.record:
        if qgis:
            record(wheel, qgis)
        else:
            print("--record ignored: qgis.core not importable in this Python")
    return 0


if __name__ == "__main__":
    sys.exit(main())
