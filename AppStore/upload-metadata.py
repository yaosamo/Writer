#!/usr/bin/env python3
"""Uploads localized-metadata.json to App Store Connect, onto a version that can still be edited.

  upload-metadata.py <metadata.json> <app id> <version> <IOS|MAC_OS> [...] [--create] [--whats-new]

Name and subtitle go on the app info being edited, the rest on each platform's version. --create makes
the version (a draft, not submitted) when it doesn't exist. What's New is left out unless --whats-new.
Needs the asc.py client from ~/DiscDistance/AppStore/tools on sys.path.
"""
import json, os, sys
sys.path.insert(0, os.path.expanduser("~/DiscDistance/AppStore/tools"))
import asc

EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
args = [a for a in sys.argv[1:] if not a.startswith("--")]
path, app, version, platforms = args[0], args[1], args[2], args[3:]
data = json.load(open(path))


def ok(status, body, what):
    if status >= 300:
        sys.exit(f"{what}: {status} {json.dumps(body)[:800]}")
    return body


def upsert(kind, parent_rel, parent_id, existing, locale, attrs):
    current = existing.get(locale)
    if current:
        ok(*asc.call("PATCH", f"/v1/{kind}/{current}", {"data": {"type": kind, "id": current, "attributes": attrs}}),
           f"{kind} {locale}")
        return "updated"
    ok(*asc.call("POST", f"/v1/{kind}", {"data": {"type": kind, "attributes": {"locale": locale, **attrs},
               "relationships": {parent_rel: {"data": {"type": parent_rel + "s", "id": parent_id}}}}}),
       f"{kind} {locale}")
    return "added"


def localizations(path_):
    body = ok(*asc.call("GET", path_, query="limit=50"), path_)
    return {x["attributes"]["locale"]: x["id"] for x in body["data"]}


# App info: the one not yet live
infos = ok(*asc.call("GET", f"/v1/apps/{app}/appInfos"), "appInfos")["data"]
info = next((i for i in infos if i["attributes"]["appStoreState"] != "READY_FOR_SALE"), None)

for platform in platforms:
    versions = ok(*asc.call("GET", f"/v1/apps/{app}/appStoreVersions",
                            query=f"filter[platform]={platform}&filter[versionString]={version}"), "versions")["data"]
    if not versions:
        if "--create" not in sys.argv:
            sys.exit(f"{platform} {version} doesn't exist; pass --create")
        versions = [ok(*asc.call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
                    "attributes": {"platform": platform, "versionString": version},
                    "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}), "create version")["data"]]
        print(f"created {platform} {version} (draft)")
    v = versions[0]
    if v["attributes"]["appStoreState"] not in EDITABLE:
        sys.exit(f"{platform} {version} is {v['attributes']['appStoreState']}, can't edit")
    existing = localizations(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")
    en = ok(*asc.call("GET", f"/v1/appStoreVersionLocalizations/{existing['en-US']}"), "en-US")["data"]["attributes"]
    for locale, entry in data.items():
        attrs = {k: entry[k] for k in ("description", "keywords", "promotionalText") if entry.get(k)}
        if "--whats-new" in sys.argv and entry.get("whatsNew"):
            attrs["whatsNew"] = entry["whatsNew"]
        attrs["supportUrl"] = en.get("supportUrl")
        if en.get("marketingUrl"):
            attrs["marketingUrl"] = en["marketingUrl"]
        print(platform, locale, upsert("appStoreVersionLocalizations", "appStoreVersion", v["id"], existing, locale, attrs))

if not info:
    infos = ok(*asc.call("GET", f"/v1/apps/{app}/appInfos"), "appInfos")["data"]
    info = next((i for i in infos if i["attributes"]["appStoreState"] != "READY_FOR_SALE"), None)
if info:
    existing = localizations(f"/v1/appInfos/{info['id']}/appInfoLocalizations")
    en = ok(*asc.call("GET", f"/v1/appInfoLocalizations/{existing['en-US']}"), "en-US info")["data"]["attributes"]
    for locale, entry in data.items():
        attrs = {"name": entry["name"], "subtitle": entry["subtitle"]}
        if en.get("privacyPolicyUrl"):
            attrs["privacyPolicyUrl"] = en["privacyPolicyUrl"]
        print("info", locale, upsert("appInfoLocalizations", "appInfo", info["id"], existing, locale, attrs))
else:
    print("no editable app info: name and subtitle not uploaded")
