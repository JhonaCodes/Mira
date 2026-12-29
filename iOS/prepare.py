"""Prepare a private, locally signed UI test runner. No profile uploads."""
import datetime
import hashlib
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

def command(*args):
    return subprocess.check_output(args, text=True)

def matching_profile(udid):
    identities = command("security","find-identity","-v","-p","codesigning")
    root = Path.home()/"Library"
    choices = []
    for folder in ("Developer/Xcode/UserData/Provisioning Profiles","MobileDevice/Provisioning Profiles"):
        for path in (root/folder).glob("*.mobileprovision"):
            raw = path.read_bytes()
            try:
                info = plistlib.loads(raw[raw.index(b"<?xml"):raw.index(b"</plist>")+8])
                if udid not in info.get("ProvisionedDevices",[]) or "iOS" not in info["Platform"]:
                    continue
                ent = info["Entitlements"]
                if not ent.get("get-task-allow") or not ent["application-identifier"].endswith(".*"):
                    continue
                if not "local.mira.bridge.MiraTouch.xctrunner".startswith(ent["application-identifier"].split(".",1)[1][:-1]):
                    continue
                if info["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
                    continue
                for cert in info["DeveloperCertificates"]:
                    fingerprint = hashlib.sha1(cert).hexdigest().upper()
                    if fingerprint in identities:
                        choices.append((info["ExpirationDate"],info["TeamIdentifier"][0],info["UUID"],fingerprint))
            except (KeyError,ValueError):
                continue
    if not choices:
        sys.exit("Se requiere un perfil de desarrollo iOS compatible y un certificado local.")
    return max(choices)[1:]

def main():
    if len(sys.argv) != 2:
        sys.exit("Uso: python3 prepare.py UDID")
    udid = sys.argv[1]
    team,profile,certificate = matching_profile(udid)
    src = Path(__file__).resolve().parent
    folder = Path.home()/"Library/Application Support/Mira/Touch"/hashlib.sha256(udid.encode()).hexdigest()
    folder.mkdir(parents=True,exist_ok=True,mode=0o700)
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        build = Path(tmp)/"Derived"
        subprocess.run(["xcodebuild","build-for-testing","-project",str(src/"MiraTouch.xcodeproj"),
            "-scheme","MiraTouch","-destination","generic/platform=iOS","-derivedDataPath",str(build),
            "COMPILER_INDEX_STORE_ENABLE=NO","CODE_SIGN_STYLE=Automatic",
            "DEVELOPMENT_TEAM="+team,
            "CODE_SIGN_IDENTITY=Apple Development"],check=True)
        products = build/"Build/Products"
        artifact = products/"Debug-iphoneos/MiraTouch-Runner.app"
        subprocess.run(["codesign","--verify","--deep",str(artifact)],check=True)
        dest = folder/"Debug-iphoneos"
        dest.mkdir(exist_ok=True)
        if (dest/artifact.name).exists():
            (dest/artifact.name).rename(Path(tmp)/"old.app")
        artifact.rename(dest/artifact.name)
        next(products.glob("*.xctestrun")).replace(folder/"MiraTouch.xctestrun")
    print("Preparado para Mira.")

if __name__ == "__main__":
    main()
