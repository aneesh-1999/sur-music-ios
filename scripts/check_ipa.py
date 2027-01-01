#!/usr/bin/env python3
"""Validates a Sur Music iOS IPA for SideStore / AltStore / Sideloadly / TrollStore compatibility."""
import pathlib
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
GROUPS_KEY = "com.apple.security.application-groups"
BUNDLES = {
    "Payload/SurMusicIOS.app": "com.aneesh.SurMusic",
    "Payload/SurMusicIOS.app/PlugIns/SurMusicWidget.appex": "com.aneesh.SurMusic.Widget",
}


def main(ipa_path: str) -> int:
    problems = []

    def expect(what, got, wanted):
        print(f"  {what}: {got}")
        if got != wanted:
            problems.append(f"{what} is {got!r}, expected {wanted!r}")

    version = re.search(r'MARKETING_VERSION:\s*"(.+?)"', (ROOT / "project.yml").read_text())[1]
    with tempfile.TemporaryDirectory() as tmp:
        folder = pathlib.Path(tmp)
        subprocess.run(["unzip", "-q", ipa_path, "-d", folder], check=True)

        # Ensure no stale personal provisioning profiles remain inside the IPA
        profiles = list(folder.rglob("embedded.mobileprovision"))
        expect("embedded.mobileprovision count", len(profiles), 0)

        for rel_path, expected_id in BUNDLES.items():
            bundle = folder / rel_path
            if not bundle.exists():
                problems.append(f"Missing bundle: {rel_path}")
                continue

            info = plistlib.loads((bundle / "Info.plist").read_bytes())
            expect(f"{bundle.name} bundle ID", info.get("CFBundleIdentifier"), expected_id)
            expect(f"{bundle.name} version", info.get("CFBundleShortVersionString"), version)
            expect(f"{bundle.name} platform", info.get("CFBundleSupportedPlatforms"), ["iPhoneOS"])

            binary = bundle / info["CFBundleExecutable"]
            archs = subprocess.check_output(["lipo", "-archs", str(binary)], text=True).split()
            expect(f"{bundle.name} archs", archs, ["arm64"])

            # Verify ad-hoc signature is intact (required by SideStore / AltStore)
            verify = subprocess.run(["codesign", "--verify", "--strict", "--verbose=2", str(bundle)], capture_output=True, text=True)
            if verify.returncode != 0:
                problems.append(f"codesign --verify failed for {bundle.name}: {verify.stderr.strip()}")
            else:
                print(f"  {bundle.name} codesign verify: OK")

            ent_raw = subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", str(bundle)], stderr=subprocess.DEVNULL)
            ent = plistlib.loads(ent_raw) if ent_raw.strip() else {}
            expect(f"{bundle.name} App Groups", ent.get(GROUPS_KEY), ["group.com.aneesh.SurMusic"])
            if "keychain-access-groups" in ent:
                problems.append(f"{bundle.name} should not contain hardcoded keychain-access-groups: {ent['keychain-access-groups']}")

    if problems:
        print("\nIPA VALIDATION FAILED:")
        for p in problems:
            print(f"  - {p}")
        return 1

    print("\nIPA VALIDATION PASSED (SideStore / AltStore / Sideloadly / TrollStore ready)")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <path-to-ipa>")
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
