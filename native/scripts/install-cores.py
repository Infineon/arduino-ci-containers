"""Install the Arduino cores listed in a YAML file and record what was installed.

Usage: install-cores.py <cores.yml> <report-file>
"""
import json
import subprocess
import sys

import yaml


def run(*args):
    print("+", " ".join(args), flush=True)
    return subprocess.run(args, check=True, text=True)


def installed_cores():
    proc = subprocess.run(
        ["arduino-cli", "core", "list", "--format", "json"],
        check=True,
        capture_output=True,
        text=True,
    )
    data = json.loads(proc.stdout)
    platforms = data["platforms"] if isinstance(data, dict) else data
    return {p["id"]: p["installed_version"] for p in platforms}


def main(cores_file, report_file):
    with open(cores_file, encoding="utf-8") as f:
        cores = yaml.safe_load(f)["cores"]

    # Persist the index URLs so `core search/upgrade` keep working inside CI jobs.
    for url in dict.fromkeys(core["index_url"] for core in cores):
        run("arduino-cli", "config", "add", "board_manager.additional_urls", url)
    run("arduino-cli", "core", "update-index")

    for core in cores:
        version = core.get("version")
        run("arduino-cli", "core", "install", f"{core['id']}@{version}" if version else core["id"])

    installed = installed_cores()
    missing = [core["id"] for core in cores if core["id"] not in installed]
    if missing:
        sys.exit(f"Cores not installed: {', '.join(missing)}")

    with open(report_file, "w", encoding="utf-8") as f:
        for core_id, version in sorted(installed.items()):
            f.write(f"{core_id} {version}\n")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
