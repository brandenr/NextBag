"""Choose an installed iOS 26+ simulator that can run the BrickRebuild scheme."""

import json
import re
import subprocess
import sys
from pathlib import Path


def select_simulator(destinations: str) -> str:
    candidates = []
    available = False
    for line in destinations.splitlines():
        heading = line.strip().lower()
        if heading.startswith(("available destinations for", "destinations compatible with")):
            available = True
        elif heading.startswith(("ineligible destinations for", "destinations incompatible with")):
            available = False

        if not available or "platform:iOS Simulator," not in line or "error:" in line:
            continue
        identifier = re.search(r"\bid:([0-9A-Fa-f-]{36})(?=,|\s*})", line)
        operating_system = re.search(r"\bOS:(\d+(?:\.\d+)*)(?=,)", line)
        name = re.search(r"\bname:(iPhone|iPad)[^}]*", line)
        if identifier is None or operating_system is None or name is None:
            continue
        version = tuple(int(part) for part in operating_system[1].split("."))
        if version[0] < 26:
            continue
        # Prefer an iPhone, then the newest installed runtime, then a stable UUID.
        candidates.append((name[1] == "iPhone", version, identifier[1]))

    if not candidates:
        raise ValueError("No available iPhone or iPad simulator with iOS 26+; see destinations.log.")
    return max(candidates)[2]


def select_simctl_simulator(payload: dict) -> str:
    candidates = []
    for runtime, devices in payload["devices"].items():
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+(?:-\d+)*)", runtime)
        if match is None:
            continue
        version = tuple(int(part) for part in match[1].split("-"))
        if version[0] < 26:
            continue
        for device in devices:
            device_type = device.get("deviceTypeIdentifier", "")
            family = re.fullmatch(r"com\.apple\.CoreSimulator\.SimDeviceType\.(iPhone|iPad)-.+", device_type)
            identifier = device.get("udid", "")
            if (device.get("isAvailable") is not True
                    or family is None
                    or re.fullmatch(r"[0-9A-Fa-f-]{36}", identifier) is None):
                continue
            candidates.append((family[1] == "iPhone", version, identifier))
    if not candidates:
        raise ValueError("No available iPhone or iPad simulator with iOS 26+ in simctl.")
    return max(candidates)[2]


def resolve_simulator(destinations: str) -> str:
    try:
        return select_simulator(destinations)
    except ValueError:
        # Scheme-compatible destinations remain authoritative when Xcode lists them.
        print("No concrete eligible destination from xcodebuild -showdestinations; "
              "checking xcrun simctl list devices available -j.", file=sys.stderr)
    try:
        result = subprocess.run(
            ["xcrun", "simctl", "list", "devices", "available", "-j"],
            check=True, capture_output=True, text=True, timeout=30,
        )
        return select_simctl_simulator(json.loads(result.stdout))
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        raise ValueError(
            "No available iPhone or iPad simulator with iOS 26+; checked "
            "xcodebuild -showdestinations (destinations.log) and "
            f"xcrun simctl list devices available -j. Fallback failed: {error}"
        ) from error


if __name__ == "__main__":
    try:
        print(resolve_simulator(Path(sys.argv[1]).read_text()))
    except ValueError as error:
        sys.exit(str(error))
