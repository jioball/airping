#!/usr/bin/env python3
"""Build and sign AirPing iOS shortcuts via the RoutineHub HubSign service.

Shortcuts:
  - "I lost my phone": raises Alarms & Timers volume, starts a 2 s timer (the
    locked-safe alarm), turns the flashlight on, then asks LiveContainer's
    "Launch App" App Intent to arm AirPing sonar (works when unlocked).
  - "I found my phone": turns the flashlight off, then sends airping://found
    through the Launch App intent.

The App Intent is hosted in LiveContainer's LaunchAppExtension; the action
identifier follows the host app bundle id + intent id convention.
"""
import base64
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
LC_INTENT_ID = "LaunchAppExtension"
LC_BASE = "livecontainer://livecontainer-launch?bundle-name=com.samuel.airping.app"


def b64url(command: str) -> str:
    raw = base64.b64encode(command.encode()).decode()
    return raw.replace("+", "%2B").replace("/", "%2F").replace("=", "%3D")


def launch_url(command: str) -> str:
    return f"{LC_BASE}&open-url={b64url(command)}"


def token_string(text: str) -> dict:
    return {
        "Value": {"string": text, "attachmentsByRange": {}},
        "WFSerializationType": "WFTextTokenString",
    }


def action(identifier: str, params: dict) -> dict:
    return {
        "WFWorkflowActionIdentifier": identifier,
        "WFWorkflowActionParameters": {"UUID": str(uuid.uuid4()).upper(), **params},
    }


def launch_app_action(url: str) -> dict:
    return action(f"{LC_BUNDLE}.{LC_INTENT_ID}", {
        "AppIntentDescriptor": {
            "TeamIdentifier": "0000000000",
            "BundleIdentifier": LC_BUNDLE,
            "Name": "LiveContainer",
            "AppIntentIdentifier": LC_INTENT_ID,
        },
        "launchURL": token_string(url),
    })


def set_timer_volume_action(level: float = 1.0) -> dict:
    return action("is.workflow.actions.setvolume", {
        "WFVolumeSetting": "Alarms & Timers",
        "WFVolume": level,
    })


def start_timer_action(seconds: int = 2) -> dict:
    return action("is.workflow.actions.timer.start", {
        "IntentAppDefinition": {"BundleIdentifier": "com.apple.mobiletimer-framework.MobileTimerIntents"},
        "WFDuration": {
            "Value": {"Magnitude": str(seconds), "Unit": "sec"},
            "WFSerializationType": "WFQuantityFieldValue",
        },
    })


def flashlight_action(on: bool, level: float = 1.0) -> dict:
    return action("is.workflow.actions.flashlight", {
        "operation": "set",
        "state": on,
        "WFFlashlightLevel": level,
        "ShowWhenRun": False,
    })


def cancel_timer_action() -> dict:
    return action("com.apple.clock.CancelTimerIntent", {
        "AppIntentDescriptor": {
            "TeamIdentifier": "0000000000",
            "BundleIdentifier": "com.apple.clock",
            "Name": "Clock",
            "AppIntentIdentifier": "CancelTimerIntent",
        },
    })


def workflow(actions) -> dict:
    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "5037.0.17",
        "WFWorkflowClientRelease": "27.0",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowIcon": {
            "WFWorkflowIconStartColor": 946986751,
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
    except Exception as exc:
        body = getattr(exc, "read", lambda: b"")()
        raise SystemExit(f"HubSign request failed: {exc}\n{body[:500]!r}")
    if data[:4] != b"AEA1":
        raise SystemExit(f"HubSign returned unexpected magic: {data[:8]!r}")
    return data


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("shortcuts")
    out.mkdir(parents=True, exist_ok=True)
    specs = [
        ("I lost my phone", "airping-lost.shortcut", [
            # Start Timer is first on purpose: Siri can start a timer while the
            # phone is locked. If a later action (Launch App) is refused by the
            # lock screen, the alarm is already running.
            start_timer_action(2),
            set_timer_volume_action(1.0),
            flashlight_action(True, 1.0),
            launch_app_action(launch_url("airping://lost")),
        ]),
        ("I found my phone", "airping-found.shortcut", [
            flashlight_action(False, 0.5),
            cancel_timer_action(),
            launch_app_action(launch_url("airping://found")),
        ]),
    ]
    for name, filename, actions in specs:
        sc = workflow(actions)
        (out / (filename + ".raw.plist")).write_bytes(plistlib.dumps(sc, fmt=plistlib.FMT_BINARY))
        signed = sign(sc, name)
        (out / filename).write_bytes(signed)
        print(f"{filename}: {len(signed)} bytes (AEA1) -> {name} | {len(actions)} actions")


if __name__ == "__main__":
    main()
