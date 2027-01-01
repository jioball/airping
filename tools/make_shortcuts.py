#!/usr/bin/env python3
"""Build and sign AirPing iOS shortcuts via the RoutineHub HubSign service.

Generates two shortcuts:
  - "I lost my phone"  -> LiveContainer "Launch App" intent with airping://lost
  - "I found my phone" -> LiveContainer "Launch App" intent with airping://found
The App Intent is hosted in LiveContainer's LaunchAppExtension; the action
identifier follows the host app bundle id + intent id convention.
"""
import json
import plistlib
import sys
import urllib.request
import uuid
from pathlib import Path

HUBSIGN_URL = "https://hubsign.routinehub.services/sign"
HEADERS = {
    "Content-Type": "application/json",
    "User-Agent": "cherri/1.0",
    "Origin": "https://routinehub.co",
    "Referer": "https://routinehub.co/",
}

LC_BUNDLE = "com.kdt.livecontainer.R3QC59XRPY"
LC_APEX_BUNDLE = LC_BUNDLE  # App Intents action id uses the host bundle id
LC_INTENT_ID = "LaunchAppExtension"

LC_BASE = "livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app"


def b64url(command: str) -> str:
    import base64
    raw = base64.b64encode(command.encode()).decode()
    return raw.replace("+", "%2B").replace("/", "%2F").replace("=", "%3D")


def launch_url(command: str) -> str:
    return f"{LC_BASE}&open-url={b64url(command)}"


def token_string(text: str) -> dict:
    return {
        "Value": {"string": text, "attachmentsByRange": {}},
        "WFSerializationType": "WFTextTokenString",
    }


def launch_app_action(url: str) -> dict:
    return {
        "WFWorkflowActionIdentifier": f"{LC_BUNDLE}.{LC_INTENT_ID}",
        "WFWorkflowActionParameters": {
            "UUID": str(uuid.uuid4()).upper(),
            "AppIntentDescriptor": {
                "TeamIdentifier": "0000000000",
                "BundleIdentifier": LC_BUNDLE,
                "Name": "LiveContainer",
                "AppIntentIdentifier": LC_INTENT_ID,
            },
            # Swift @Parameter name from LaunchAppIntent.swift
            "launchURL": token_string(url),
        },
    }


def workflow(actions) -> dict:
    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "5037.0.17",
        "WFWorkflowClientRelease": "27.0",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowIcon": {
            "WFWorkflowIconStartColor": 946986751,  # dark blue
            "WFWorkflowIconGlyphNumber": 61440,
        },
        "WFWorkflowTypes": [],
        "WFQuickActionSurfaces": [],
        "WFWorkflowImportQuestions": [],
        "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowHasShortcutInputVariables": False,
        "WFWorkflowHasOutputFallback": False,
    }


def sign(shortcut: dict, name: str) -> bytes:
    xml = plistlib.dumps(shortcut, fmt=plistlib.FMT_XML).decode()
    payload = json.dumps({"shortcutName": name, "shortcut": xml}).encode()
    req = urllib.request.Request(HUBSIGN_URL, data=payload, headers=HEADERS, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = resp.read()
    except Exception as exc:  # surface HTTP error body if any
        body = getattr(exc, "read", lambda: b"")()
        raise SystemExit(f"HubSign request failed: {exc}\n{body[:500]!r}")
    if data[:4] != b"AEA1":
        raise SystemExit(f"HubSign returned unexpected magic: {data[:8]!r}")
    return data


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("shortcuts")
    out.mkdir(parents=True, exist_ok=True)
    specs = [
        ("I lost my phone", "airping://lost", "airping-lost.shortcut"),
        ("I found my phone", "airping://found", "airping-found.shortcut"),
    ]
    for name, command, filename in specs:
        url = launch_url(command)
        sc = workflow([launch_app_action(url)])
        (out / (filename + ".raw.plist")).write_bytes(plistlib.dumps(sc, fmt=plistlib.FMT_BINARY))
        signed = sign(sc, name)
        (out / filename).write_bytes(signed)
        print(f"{filename}: {len(signed)} bytes (AEA1) -> {name} | {url}")


if __name__ == "__main__":
    main()
