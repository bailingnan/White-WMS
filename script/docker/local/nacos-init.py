"""Seed only missing Data IDs in the local Nacos 3 instance."""

import argparse
import json
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import urlopen


def request(path, query=None, form=None):
    url = "http://nacos:8848/nacos/v3/" + path
    if query:
        url += "?" + urlencode(query)
    try:
        response = urlopen(url, data=urlencode(form).encode() if form else None, timeout=15)
    except HTTPError as error:
        # The first login on a fresh volume returns a plain-text 403, not JSON.
        if path == "auth/user/login" and error.code == 403:
            error.close()
            return {}
        # Missing configs are reported as HTTP 404 with business code 20004.
        if path != "admin/cs/config" or form or error.code != 404:
            raise SystemExit(f"Nacos {path} returned HTTP {error.code}") from None
        response = error
    with response:
        return json.load(response)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--overwrite", action="store_true", help="replace existing local configs")
    args = parser.parse_args()
    configs = sorted(p for p in Path("/config").iterdir() if p.suffix in {".yml", ".properties"})
    if not configs:
        raise SystemExit("Missing Nacos config files in /config")

    credentials = {"username": "nacos", "password": "nacos"}
    login = request("auth/user/login", form=credentials)
    if not login.get("accessToken"):
        # On a fresh Nacos 3 volume the admin password must be initialized once.
        request("auth/user/admin", form={"password": credentials["password"]})
        login = request("auth/user/login", form=credentials)
    if not login.get("accessToken"):
        raise SystemExit("Nacos login failed. Check the local dev admin password.")

    auth = {"accessToken": login["accessToken"]}
    for path in configs:
        key = {"namespaceId": "public", "groupName": "DEFAULT_GROUP", "dataId": path.name}
        existing = request("admin/cs/config", auth | key)
        if existing.get("code") == 0 and not args.overwrite:
            print("Kept", path.name)
            continue
        if existing.get("code") not in (0, 20004):
            raise SystemExit(f"Cannot query {path.name}: {existing.get('code')}")
        content = path.read_text(encoding="utf-8-sig")
        kind = "yaml" if path.suffix == ".yml" else "properties"
        result = request("admin/cs/config", auth, key | {"content": content, "type": kind})
        if result.get("code") != 0:
            raise SystemExit(f"Cannot publish {path.name}: {result.get('message')}")
        saved = request("admin/cs/config", auth | key)
        if saved.get("code") != 0 or saved["data"]["content"] != content:
            raise SystemExit(f"Read-back failed for {path.name}")
        print("Published", path.name)
    print(f"Ready: {len(configs)} configs in public / DEFAULT_GROUP")


if __name__ == "__main__":
    main()
