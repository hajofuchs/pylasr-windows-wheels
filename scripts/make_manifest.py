"""Create manifest.json for a GitHub release and update the wheel table in README.md.

Reads the <wheel>.json build-info files written by build\\build_wheel.ps1:

  python scripts/make_manifest.py --dist dist --tag lasR-0.22.0 --update-readme

The manifest is the contract with the QGIS plugin: the plugin downloads
https://github.com/<repo>/releases/latest/download/manifest.json (or a specific tag), picks the
entry matching its Python and GDAL version, downloads "url" and checks "sha256".
"""

import argparse
import datetime
import glob
import json
import os
import re
import sys
import urllib.parse

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_REPO = "hajofuchs/pylasr-windows-wheels"
SCHEMA_VERSION = 1
README_START = "<!-- wheels:start -->"
README_END = "<!-- wheels:end -->"
REQUIREMENTS = "QGIS (Windows, 64-bit) with matching Python and GDAL; Microsoft Visual C++ Redistributable 2015-2022 (x64)"


def load_wheels(dist):
    wheels = []
    for info_file in sorted(glob.glob(os.path.join(dist, "*.whl.json"))):
        with open(info_file, encoding="utf-8") as f:
            info = json.load(f)
        if not os.path.isfile(os.path.join(dist, info["file"])):
            raise SystemExit(f"{info_file}: wheel {info['file']} not found")
        wheels.append(info)
    if not wheels:
        raise SystemExit(f"No *.whl.json build-info files in {dist}")
    versions = {w["lasr_version"] for w in wheels}
    if len(versions) != 1:
        raise SystemExit(f"Wheels of several lasR versions in {dist}: {sorted(versions)}")
    return wheels


def make_manifest(wheels, repo, tag):
    base = f"https://github.com/{repo}/releases/download/{tag}/"
    entries = []
    for w in sorted(wheels, key=lambda w: (w["python"], w["gdal"])):
        entries.append({
            "file": w["file"],
            "url": base + urllib.parse.quote(w["file"]),
            "sha256": w["sha256"],
            "size": w["size"],
            "pylasr_version": w["pylasr_version"],
            "python": w["python"],
            "gdal": w["gdal"],
            "gdal_dll": w["gdal_dll"],
            "qgis_tested": w.get("qgis_tested") or [],
            "lasr_commit": w["lasr_commit"],
            "build": {k: w.get(k) for k in ("python_build", "gdal_build", "proj_build", "build_env_qgis",
                                            "msvc", "openmp_runtime", "build_date")},
            "dependencies": w["dependencies"],
        })
    first = wheels[0]
    return {
        "schema": SCHEMA_VERSION,
        "repository": f"https://github.com/{repo}",
        "release_tag": tag,
        "generated": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "lasr_version": first["lasr_version"],
        "lasr_commit": first["lasr_commit"],
        "lasr_repository": first["lasr_repository"],
        "patches": first["patches"],
        "requirements": REQUIREMENTS,
        "wheels": entries,
    }


def readme_table(manifest):
    rows = [
        f"Release `{manifest['release_tag']}`: lasR {manifest['lasr_version']} "
        f"([`{manifest['lasr_commit'][:7]}`]({manifest['lasr_repository']}/commit/{manifest['lasr_commit']}))",
        "",
        "| Wheel | Python | GDAL (DLL) | Tested with QGIS | Built with | SHA256 |",
        "|---|---|---|---|---|---|",
    ]
    for w in manifest["wheels"]:
        tested = ", ".join(w["qgis_tested"]) or "not yet tested"
        built = f"Python {w['build']['python_build']}, GDAL {w['build']['gdal_build']}, MSVC {w['build']['msvc']}"
        rows.append(f"| [`{w['file']}`]({w['url']}) | {w['python']} | {w['gdal']} (`{w['gdal_dll']}`) "
                    f"| {tested} | {built} | `{w['sha256'][:16]}…` |")
    return "\n".join(rows)


def update_readme(path, table):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    pattern = re.compile(re.escape(README_START) + ".*?" + re.escape(README_END), re.S)
    if not pattern.search(text):
        raise SystemExit(f"{path}: markers {README_START} / {README_END} not found")
    text = pattern.sub(lambda _: f"{README_START}\n{table}\n{README_END}", text)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dist", default=os.path.join(REPO_ROOT, "dist"))
    parser.add_argument("--repo", default=DEFAULT_REPO, help="GitHub owner/name")
    parser.add_argument("--tag", help="release tag (default: lasR-<lasR version>)")
    parser.add_argument("--update-readme", action="store_true", help="rewrite the wheel table in README.md")
    args = parser.parse_args(argv)

    wheels = load_wheels(args.dist)
    tag = args.tag or f"lasR-{wheels[0]['lasr_version']}"
    manifest = make_manifest(wheels, args.repo, tag)
    out = os.path.join(args.dist, "manifest.json")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(f"Wrote {out} ({len(manifest['wheels'])} wheel(s), tag {tag})")
    if args.update_readme:
        update_readme(os.path.join(REPO_ROOT, "README.md"), readme_table(manifest))
        print("Updated README.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
