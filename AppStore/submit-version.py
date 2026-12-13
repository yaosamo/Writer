#!/usr/bin/env python3
"""Attaches the newest processed build to an App Store version and submits it for review.

  submit-version.py <app id> <version> <build marketing version> <IOS|MAC_OS> [...]

Waits for Apple to finish processing each build. Needs the asc.py client from
~/DiscDistance/AppStore/tools on sys.path.
"""
import os, sys, time
sys.path.insert(0, os.path.expanduser("~/DiscDistance/AppStore/tools"))
import asc

app, version, build_version, platforms = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]


def ok(status, body, what):
    if status >= 300:
        sys.exit(f"{what}: {status} {str(body)[:800]}")
    print(what)
    return body


def processed_build(platform):
    for _ in range(80):
        s, j = asc.call("GET", "/v1/builds", query=f"filter[app]={app}&filter[preReleaseVersion.version]={build_version}"
                        f"&filter[preReleaseVersion.platform]={platform}&sort=-uploadedDate&limit=1")
        b = (j.get("data") or [None])[0]
        state = b["attributes"]["processingState"] if b else "not uploaded yet"
        if state == "VALID":
            return b
        if state in ("FAILED", "INVALID"):
            sys.exit(f"{platform} build {state}")
        print(f"{platform} build: {state}", flush=True)
        time.sleep(30)
    sys.exit(f"{platform} build still processing")


for platform in platforms:
    v = ok(*asc.call("GET", f"/v1/apps/{app}/appStoreVersions",
                     query=f"filter[platform]={platform}&filter[versionString]={version}"), f"{platform} {version}")["data"][0]
    b = processed_build(platform)
    if b["attributes"].get("usesNonExemptEncryption") is None:
        ok(*asc.call("PATCH", f"/v1/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"],
           "attributes": {"usesNonExemptEncryption": False}}}), f"{platform} build: no non-exempt encryption")
    ok(*asc.call("PATCH", f"/v1/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": b["id"]}}),
       f"{platform} {version}: attached build {b['attributes']['version']}")
    sub = ok(*asc.call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": platform},
             "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}), f"{platform}: review submission")["data"]["id"]
    ok(*asc.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}}), f"{platform}: version added")
    ok(*asc.call("PATCH", f"/v1/reviewSubmissions/{sub}", {"data": {"type": "reviewSubmissions", "id": sub,
       "attributes": {"submitted": True}}}), f"{platform} {version}: SUBMITTED for review")
