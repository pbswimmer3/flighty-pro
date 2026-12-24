#!/usr/bin/env python3
"""Puts the live data server's address into the app, and what goes with it.

    python3 scripts/switch_live_on.py https://flightdash-live.example.workers.dev

Changes three files: the address and the background mode for alerts, which lets
one bring widgets and the Live Activity along (Config/FlightDeck-Info.plist),
the push capability (the entitlements file the Xcode project signs with), and what the
app says it sends (FlightDeck/PrivacyInfo.xcprivacy). Run again, it only changes
the address. To undo it, take the three files back from git.

The App ID needs the Push Notifications capability first, or signing fails.
See docs/overhaul/live/GO_LIVE.md.
"""
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
INFO = ROOT / "Config/FlightDeck-Info.plist"
PROJECT = ROOT / "FlightDeck.xcodeproj/project.pbxproj"
PRIVACY = ROOT / "FlightDeck/PrivacyInfo.xcprivacy"
COLLECTED = ["DeviceID", "PurchaseHistory", "OtherDataTypes"]


def entry(kind):
    return f"""		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataType{kind}</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
"""


def replaced(text, old, new, times, where):
    if text.count(old) != times:
        sys.exit(f"{where} isn't as expected ({text.count(old)} of {times} places). Nothing was changed.")
    return text.replace(old, new)


def with_address(text, address):
    line = f"\t<key>FDLiveServiceURL</key>\n\t<string>{address}</string>\n"
    if "FDLiveServiceURL" in text:
        return re.sub(r"\t<key>FDLiveServiceURL</key>\n\t<string>[^<]*</string>\n", lambda _: line, text)
    return replaced(text, "<dict>\n\t<!-- Only the keys", f"<dict>\n{line}\t<!-- Only the keys", 1, INFO.name)


def with_push_mode(text):
    if "<string>remote-notification</string>" in text:
        return text
    fetch = "\t\t<string>fetch</string>\n"
    return replaced(text, fetch, fetch + "\t\t<string>remote-notification</string>\n", 1, INFO.name)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    url = urlparse(sys.argv[1].rstrip("/"))
    if url.scheme != "https" or not url.hostname or "." not in url.hostname or url.path or url.query or re.search(r"[<>&\s]", url.netloc):
        sys.exit("That isn't an address like https://flightdash-live.example.workers.dev")

    info = with_push_mode(with_address(INFO.read_text(encoding="utf-8"), url.geturl()))
    project = PROJECT.read_text(encoding="utf-8")
    if "Config/FlightDeck-Live.entitlements" not in project:
        project = replaced(project, "CODE_SIGN_ENTITLEMENTS = Config/FlightDeck.entitlements;",
                           'CODE_SIGN_ENTITLEMENTS = "Config/FlightDeck-Live.entitlements";', 2, PROJECT.name)
    privacy = PRIVACY.read_text(encoding="utf-8")
    if "NSPrivacyCollectedDataTypeDeviceID" not in privacy:
        privacy = replaced(privacy, "\t<key>NSPrivacyCollectedDataTypes</key>\n\t<array/>\n",
                           "\t<key>NSPrivacyCollectedDataTypes</key>\n\t<array>\n" + "".join(map(entry, COLLECTED)) + "\t</array>\n", 1, PRIVACY.name)
        privacy = replaced(privacy, "FlightDeck collects no data and does no tracking.",
                           "Only live updates send anything: see docs/privacy-policy.md. No tracking.", 1, PRIVACY.name)
    # All three are known to fit before the first is written.
    for path, text in ((INFO, info), (PROJECT, project), (PRIVACY, privacy)):
        path.write_text(text, encoding="utf-8")
    print(f"The app now uses {url.geturl()}, may receive push alerts, and says what it sends.")


if __name__ == "__main__":
    main()
