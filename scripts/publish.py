#!/usr/bin/env python3
"""Publish the passing main-branch build using the signing Mac's credentials."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

REPO = "TantaWowa/net-pref"
GH = os.getenv("GH_BIN", "gh")
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args):
    subprocess.run(args, check=True)


def require(ok, why):
    if not ok:
        raise SystemExit(why)


def api(path):
    return json.loads(output(GH, "api", f"repos/{REPO}/{path}"))


def download_ci(commit, directory):
    runs = api(f"actions/workflows/build.yml/runs?branch=main&head_sha={commit}&status=success&per_page=100")
    builds = [r for r in runs["workflow_runs"] if r["head_sha"] == commit and
              r["head_repository"]["full_name"] == REPO and r["event"] in ("push", "workflow_dispatch")]
    require(builds, "Wait for a successful Build Mac app run on this main commit.")
    artifacts = api(f"actions/runs/{builds[0]['id']}/artifacts")["artifacts"]
    matches = [a for a in artifacts if a["name"] == "netpref-macos" and not a["expired"]]
    require(len(matches) == 1, "Expected one unexpired netpref-macos build artifact.")
    asset = matches[0]
    data = subprocess.check_output([GH, "api", f"repos/{REPO}/actions/artifacts/{asset['id']}/zip"])
    require("sha256:" + hashlib.sha256(data).hexdigest() == asset["digest"], "CI artifact digest mismatch.")
    with zipfile.ZipFile(io.BytesIO(data)) as outer:
        require(outer.namelist() == ["NetPref-ci.zip"], "Unexpected files in the CI artifact.")
        inner = directory / "ci.zip"
        inner.write_bytes(outer.read("NetPref-ci.zip"))
    run("ditto", "-x", "-k", inner, directory)
    return builds[0]["html_url"]


def sign_app(app, identity):
    require(identity.startswith("Developer ID Application:"), "Choose a Developer ID Application identity.")
    fw = app / "Contents/Frameworks/Sparkle.framework"
    helpers = fw / "Versions/B"
    switch_helper = app / "Contents/MacOS/NetPrefSwitchHelper"
    require(set(output("lipo", "-archs", switch_helper).split()) == {"arm64", "x86_64"}, "Expected a universal switching helper.")
    run("codesign", "--force", "--sign", identity, "--timestamp", "--options", "runtime",
        "--identifier", "org.netpref.NetPref.SwitchHelper", switch_helper)
    for item in [helpers / "XPCServices/Installer.xpc", helpers / "XPCServices/Downloader.xpc",
                 helpers / "Autoupdate", helpers / "Updater.app", fw, app]:
        extra = ["--preserve-metadata=entitlements"] if item.name == "Downloader.xpc" else []
        run("codesign", "--force", "--sign", identity, "--timestamp", "--options", "runtime", *extra, item)
    run("codesign", "--verify", "--deep", "--strict", app)
    for item, identifier in [(app, "org.netpref.NetPref"), (switch_helper, "org.netpref.NetPref.SwitchHelper")]:
        requirement = (f'anchor apple generic and identifier "{identifier}" and certificate leaf[subject.OU] = "3638PPS227" '
                       'and certificate leaf[field.1.2.840.113635.100.6.1.13] exists '
                       'and !(entitlement["com.apple.security.get-task-allow"] exists)')
        run("codesign", "--verify", "-R=" + requirement, item)


def notarize(app, directory):
    archive = directory / "notarization.zip"
    run("ditto", "-c", "-k", "--keepParent", app, archive)
    if os.getenv("NOTARY_PROFILE"):
        auth = ["--keychain-profile", os.environ["NOTARY_PROFILE"]]
    else:
        auth = ["--key", os.environ["NOTARY_KEY_PATH"], "--key-id", os.environ["NOTARY_KEY_ID"],
                "--issuer", os.environ["NOTARY_ISSUER"]]
    receipt = json.loads(output("xcrun", "notarytool", "submit", archive, *auth, "--wait", "--output-format", "json"))
    require(receipt["status"] == "Accepted", f"Notarization returned {receipt['status']} for {receipt['id']}.")
    print("Apple accepted submission " + receipt["id"], flush=True)
    run("xcrun", "stapler", "staple", app)
    run("xcrun", "stapler", "validate", app)
    run("spctl", "--assess", "--type", "execute", "--verbose=2", app)


def publish(build_dir):
    require(not output("git", "status", "--porcelain"), "Commit local changes before publishing.")
    commit = output("git", "rev-parse", "HEAD")
    require(commit == api("commits/main")["sha"], "Check out the current public main commit.")
    info = plistlib.loads(Path("Packaging/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version), "Use a numeric release version.")
    tag = "v" + version
    build = int(info["CFBundleVersion"])
    releases = api("releases?per_page=100")
    require(not any(r["tag_name"] == tag and not r["draft"] for r in releases), "This version is already public.")
    stable = next((r for r in releases if not r["draft"] and not r["prerelease"]), None)
    if stable:
        feed = next(a for a in stable["assets"] if a["name"] == "appcast.xml")
        previous = subprocess.check_output([GH, "api", "-H", "Accept: application/octet-stream", feed["url"]])
        require(build > int(ET.fromstring(previous).findtext(".//item/" + SPARKLE + "version")),
                "Increment CFBundleVersion for the update feed.")
        require(tuple(map(int, version.split("."))) > tuple(map(int, stable["tag_name"][1:].split("."))),
                "Increment CFBundleShortVersionString for this release.")
    identity = os.environ["SIGN_IDENTITY"]
    keyfile = Path(os.environ["SPARKLE_KEY_FILE"]).expanduser().resolve(strict=True)
    run("xcrun", "swift", "package", "--scratch-path", build_dir, "resolve")
    tools = build_dir / "artifacts/sparkle/Sparkle/bin"
    with tempfile.TemporaryDirectory(prefix="publish-", dir=build_dir) as temp:
        directory = Path(temp)
        ci_url = download_ci(commit, directory)
        app = directory / "NetPref.app"
        require(plistlib.loads((app / "Contents/Info.plist").read_bytes()) == info, "Unexpected CI app metadata.")
        require(set(output("lipo", "-archs", app / "Contents/MacOS/NetPref").split()) == {"arm64", "x86_64"},
                "Expected a universal macOS executable.")
        sign_app(app, identity)
        notarize(app, directory)
        assets = directory / "assets"
        assets.mkdir()
        archive = assets / f"NetPref-{version}-macOS.zip"
        run("ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app, archive)
        base = f"https://github.com/{REPO}/releases/download/{tag}/"
        run(tools / "generate_appcast", "--ed-key-file", keyfile, "--maximum-deltas", "0",
            "--download-url-prefix", base, assets)
        feed = assets / "appcast.xml"
        item = ET.parse(feed).find("./channel/item")
        require(item is not None and item.findtext(SPARKLE + "version") == str(build), "Incorrect appcast build.")
        enclosure = item.find("enclosure")
        require(enclosure.get("url") == base + archive.name, "Incorrect appcast download URL.")
        run(tools / "sign_update", "--ed-key-file", keyfile, "--verify", feed)
        run(tools / "sign_update", "--ed-key-file", keyfile, "--verify", archive, enclosure.attrib[SPARKLE + "edSignature"])
        checksum = assets / (archive.name + ".sha256")
        checksum.write_text(f"{hashlib.sha256(archive.read_bytes()).hexdigest()}  {archive.name}\n")
        files = [archive, feed, checksum]
        notes = directory / "notes.md"
        notes.write_text("Download the ZIP, move NetPref to Applications, and open it. Requires macOS 13 or later on Apple silicon or Intel. Future versions appear under **Check for Updates** in the NetPref menu.\n\n"
                         f"Signed with Developer ID and notarized by Apple. [Build and tests]({ci_url}).\n")
        release = [GH, "release"]
        repo = ["--repo", REPO]
        draft = next((r for r in releases if r["tag_name"] == tag and r["draft"]), None)
        if draft:
            require(draft["target_commitish"] == commit, "The existing draft belongs to another commit.")
        else:
            run(*release, "create", tag, *repo, "--draft", "--target", commit, "--title", "NetPref " + version,
                "--notes-file", notes)
        run(*release, "upload", tag, *repo, "--clobber", *files)
        uploaded = json.loads(output(*release, "view", tag, *repo, "--json", "assets,isDraft"))
        digests = {a["name"]: a["digest"] for a in uploaded["assets"]}
        require(uploaded["isDraft"] and digests == {f.name: "sha256:" + hashlib.sha256(f.read_bytes()).hexdigest()
                for f in files}, "Uploaded assets did not match the signed files.")
        require(api("commits/main")["sha"] == commit, "Main changed. The release is still a draft.")
        run(*release, "edit", tag, *repo, "--draft=false", "--latest")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-dir", type=Path, default=Path(".build"))
    publish(parser.parse_args().build_dir.resolve())
