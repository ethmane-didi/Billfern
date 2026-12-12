#!/usr/bin/env python3
"""Builds and checks the App Store version of Billfern.

Xcode's Product > Archive reuses whatever settings the last Flutter command
left in ios/Flutter/Generated.xcconfig, so an archive can silently ship
without Supabase or RevenueCat. This script always passes config/release.json
and then checks the archive it produced.

    tool/release/ios_release.py check       # validate config/release.json
    tool/release/ios_release.py build 3     # validate, archive build 3, verify
    tool/release/ios_release.py verify PATH.xcarchive

Values are never printed. Standard library only.
"""

import base64
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "config" / "release.json"
DEV_CONFIG = ROOT / "config" / "supabase.json"
ARCHIVE = ROOT / "build" / "ios" / "archive" / "Runner.xcarchive"
BUNDLE_ID = "com.billfern.app"

# What each setting must look like (the app ignores anything malformed).
REQUIRED = {
    "SUPABASE_URL": r"https://[a-z0-9.-]+/?",
    "SUPABASE_PUBLISHABLE_KEY": r"\S{20,}",
    "BILLFERN_BILLING": r"store",
    "REVENUECAT_APPLE_API_KEY": r"appl_[A-Za-z0-9_-]{5,}",
    "BILLFERN_ENFORCE_PRO": r"true|false",
    "BILLFERN_SUPPORT_EMAIL": r"[^@\s<>,;]+@[^@\s<>,;]+\.[^@\s<>,;]+",
    "BILLFERN_HELP_URL": r"https://\S+",
    "BILLFERN_PRIVACY_URL": r"https://\S+",
    "BILLFERN_TERMS_URL": r"https://\S+",
    "BILLFERN_APP_STORE_ID": r"[0-9]{5,15}",
}
OPTIONAL = {"_comment", "BILLFERN_EMAIL_CHANGE"}

# Settings whose value can be found in the compiled app.
EMBEDDED = [
    "SUPABASE_URL",
    "SUPABASE_PUBLISHABLE_KEY",
    "REVENUECAT_APPLE_API_KEY",
    "BILLFERN_SUPPORT_EMAIL",
    "BILLFERN_HELP_URL",
    "BILLFERN_PRIVACY_URL",
    "BILLFERN_TERMS_URL",
    "BILLFERN_APP_STORE_ID",
]


def is_secret(value):
    """Server-side keys that must never be compiled into the app."""
    if re.search(r"sb_secret_|\bsk_|PRIVATE KEY", value):
        return True
    parts = value.split(".")
    if len(parts) != 3:
        return False
    try:
        padded = parts[1] + "=" * (-len(parts[1]) % 4)
        claims = json.loads(base64.urlsafe_b64decode(padded))
    except ValueError:
        return False
    # Legacy Supabase keys are JWTs; only the anonymous role is public.
    return not isinstance(claims, dict) or claims.get("role") != "anon"


def problems_in(config):
    found = []
    for name, value in config.items():
        if name not in REQUIRED and name not in OPTIONAL:
            found.append(f"{name}: not a release setting")
        if name != "_comment" and is_secret(str(value)):
            found.append(f"{name}: contains a server secret")
    for name, pattern in REQUIRED.items():
        value = str(config.get(name, ""))
        if not value:
            found.append(f"{name}: missing")
        elif re.search(r"your[-_]", value, re.IGNORECASE):
            found.append(f"{name}: still the placeholder")
        elif not re.fullmatch(pattern, value):
            found.append(f"{name}: not valid for a release")
    return found


def load_config():
    if not CONFIG.exists():
        sys.exit("config/release.json is missing: copy config/release.example.json.")
    config = json.loads(CONFIG.read_text())
    found = problems_in(config)
    if found:
        sys.exit("config/release.json isn't ready:\n  " + "\n  ".join(found))
    print("Configuration is complete and has no server secrets.")
    if config["BILLFERN_ENFORCE_PRO"] == "false":
        print("Warning: Pro restrictions are off, so Pro buyers get nothing extra.")
    if DEV_CONFIG.exists():
        dev_url = json.loads(DEV_CONFIG.read_text()).get("SUPABASE_URL")
        if dev_url == config["SUPABASE_URL"]:
            print("Warning: this is the development Supabase project.")
    return config


def verify(archive, config, build_number=None):
    apps = list(Path(archive).glob("Products/Applications/*.app"))
    if len(apps) != 1:
        sys.exit(f"No app found in {archive}")
    info = plistlib.loads((apps[0] / "Info.plist").read_bytes())
    binary = (apps[0] / "Frameworks/App.framework/App").read_bytes()
    print(f"Archive: {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")

    found = []
    if info["CFBundleIdentifier"] != BUNDLE_ID:
        found.append("wrong bundle identifier")
    if build_number and info["CFBundleVersion"] != build_number:
        found.append(f"build number isn't {build_number}")
    for name in EMBEDDED:
        if str(config[name]).encode() not in binary:
            found.append(f"{name}: not in the compiled app")
    if re.search(rb"sb_secret_[A-Za-z0-9]|sk_[A-Za-z0-9]{16}", binary):
        found.append("a server secret is in the compiled app")
    if found:
        sys.exit("Do NOT upload this archive:\n  " + "\n  ".join(found))
    print("The archive contains every release setting.")


def build(config, build_number):
    subprocess.run(
        [
            "flutter", "build", "ipa", "--release",
            f"--build-number={build_number}",
            f"--dart-define-from-file={CONFIG}",
        ],
        cwd=ROOT,
        check=True,
    )
    verify(ARCHIVE, config, build_number)


def main(arguments):
    match arguments:
        case ["check"]:
            load_config()
        case ["build", number] if number.isdigit():
            build(load_config(), number)
        case ["verify", archive]:
            verify(archive, load_config())
        case _:
            sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
