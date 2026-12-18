"""Apply installer-preview identity to generated Android files only.

This tool is invoked exclusively by the feature-branch CI job after preparar.py. It
never edits tracked production manifests and fails closed if generated shapes drift.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
GRADLE_KTS = ROOT / "android/app/build.gradle.kts"
GRADLE = ROOT / "android/app/build.gradle"


def replace_once(text, pattern, replacement, description):
    out, count = re.subn(pattern, replacement, text, count=1)
    if count != 1:
        raise SystemExit(f"preview isolation failed: {description}")
    return out


def main():
    manifest = MANIFEST.read_text(encoding="utf-8")
    if "xmlns:tools=" not in manifest:
        manifest = replace_once(
            manifest,
            r'(<manifest\s+xmlns:android="http://schemas\.android\.com/apk/res/android")',
            r'\1\n    xmlns:tools="http://schemas.android.com/tools"',
            "tools namespace",
        )
    manifest = replace_once(manifest, r'android:label="[^"]*"',
                            'android:label="Auré Installer Preview"', "app label")
    # The preview cannot request package installation or expose the OTA provider.
    manifest = re.sub(
        r'\s*<uses-permission\b[^>]*android:name="android\.permission\.(?:REQUEST_INSTALL_PACKAGES|INSTALL_PACKAGES)"[^>]*/>',
        '',
        manifest,
    )
    manifest = re.sub(r'\s*<provider\s+android:name="sk\.fourq\.otaupdate\.OtaUpdateFileProvider".*?</provider>', '', manifest, flags=re.S)
    manifest = re.sub(r'\s*<receiver android:name="sk\.fourq\.otaupdate\.InstallResultReceiver".*?</receiver>', '', manifest, flags=re.S)
    manifest = replace_once(
        manifest,
        r'android:usesCleartextTraffic="[^"]*"',
        'android:usesCleartextTraffic="false"',
        "cleartext policy",
    )
    # Dependencies may re-introduce OTA permissions during manifest merge. Explicit
    # removal rules make the final preview APK fail closed.
    removal_rules = (
        '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.INSTALL_PACKAGES" tools:node="remove" />\n'
    )
    manifest = replace_once(manifest, r'(<manifest[^>]*>\s*)', r'\1' + removal_rules, "permission removal rules")
    MANIFEST.write_text(manifest, encoding="utf-8")

    path = GRADLE_KTS if GRADLE_KTS.exists() else GRADLE
    gradle = path.read_text(encoding="utf-8")
    if path == GRADLE_KTS:
        gradle = replace_once(gradle, r'applicationId\s*=\s*"[^"]+"',
                              'applicationId = "com.haspeer.aure.installerpreview"', "applicationId")
    else:
        gradle = replace_once(gradle, r'applicationId\s+["\'][^"\']+["\']',
                              'applicationId "com.haspeer.aure.installerpreview"', "applicationId")
    path.write_text(gradle, encoding="utf-8")

    final_manifest = MANIFEST.read_text(encoding="utf-8")
    forbidden = ("OtaUpdateFileProvider",
                 "InstallResultReceiver")
    if "Auré Installer Preview" not in final_manifest or \
       any(value in final_manifest for value in forbidden) or \
       'android:usesCleartextTraffic="false"' not in final_manifest or \
       final_manifest.count('tools:node="remove"') < 2 or \
       "com.haspeer.aure.installerpreview" not in path.read_text(encoding="utf-8"):
        raise SystemExit("preview identity verification failed")
    print("preview identity isolated: com.haspeer.aure.installerpreview")

if __name__ == "__main__":
    main()
