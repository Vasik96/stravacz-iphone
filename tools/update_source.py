"""Adds a version to apps.json, the SideStore source."""
import datetime, json, pathlib, sys

version, size, notes = sys.argv[1], int(sys.argv[2]), sys.argv[3]
REPO = "Vasik96/stravacz-iphone"
RAW = f"https://raw.githubusercontent.com/{REPO}/main"
path = pathlib.Path("apps.json")
old = json.loads(path.read_text())["apps"][0]["versions"] if path.exists() else []
entry = {
    "version": version,
    "buildVersion": "1",
    "date": datetime.date.today().isoformat(),
    "localizedDescription": notes,
    "downloadURL": f"https://github.com/{REPO}/releases/download/v{version}/Stravacz.ipa",
    "size": size,
    "minOSVersion": "26.0",
}
source = {
    "name": "Strava.cz (Vasik96)",
    "identifier": "com.vasik96.nonweb.stravacz.source",
    "apps": [{
        "name": "Strava",
        "bundleIdentifier": "com.vasik96.nonweb.stravacz",
        "developerName": "Vasik96",
        "subtitle": "Jídelníček a obědy ze Strava.cz",
        "localizedDescription": "Neoficiální klient Strava.cz: jídelníček, objednávání a odhlašování obědů, vydané obědy a účet.",
        "iconURL": f"{RAW}/App/Resources/Assets.xcassets/AppIcon.appiconset/icon.png",
        "tintColor": "6750A4",
        "category": "lifestyle",
        "versions": [entry] + [v for v in old if v["version"] != version],
        "appPermissions": {"entitlements": [], "privacy": {}},
    }],
    "news": [],
}
path.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n")
