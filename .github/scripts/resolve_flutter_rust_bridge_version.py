"""
Resolve the latest common stable flutter_rust_bridge version across registries.

Queries pub.dev and crates.io (for both ``flutter_rust_bridge`` and
``flutter_rust_bridge_codegen``), filters out retracted/yanked and pre-release
versions, and prints the highest shared ``major.minor.patch`` version.
"""

from __future__ import annotations

import json
import re
from typing import Any
import urllib.parse
import urllib.request

SEMVER_STABLE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
USER_AGENT = "pslab-app-ci (https://github.com/fossasia/pslab-app)"


def fetch_json(url: str) -> dict[str, Any]:
    """Fetch and parse a JSON payload from ``url``."""
    request = urllib.request.Request(
        url,
        headers={"User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read().decode("utf-8"))


def fetch_crate_versions(crate: str) -> set[str]:
    """Collect all non-yanked stable semver versions for ``crate`` on crates.io."""
    base_url = f"https://crates.io/api/v1/crates/{crate}/versions"
    url: str | None = f"{base_url}?per_page=100"
    versions: set[str] = set()
    seen_urls: set[str] = set()

    while url and url not in seen_urls:
        seen_urls.add(url)
        data = fetch_json(url)
        versions.update(
            version["num"]
            for version in data.get("versions", [])
            if not version.get("yanked", False)
            and SEMVER_STABLE.match(version["num"])
        )
        next_page = data.get("meta", {}).get("next_page")
        url = urllib.parse.urljoin(base_url, next_page) if next_page else None

    return versions


def resolve_latest_common_version() -> str:
    """Return the highest shared stable version across pub.dev and crates.io."""
    pub_data = fetch_json("https://pub.dev/api/packages/flutter_rust_bridge")
    pub_versions = {
        version["version"]
        for version in pub_data.get("versions", [])
        if not version.get("retracted", False)
        and SEMVER_STABLE.match(version["version"])
    }

    crate_versions = fetch_crate_versions("flutter_rust_bridge")
    codegen_versions = fetch_crate_versions("flutter_rust_bridge_codegen")

    common_versions = pub_versions & crate_versions & codegen_versions
    if not common_versions:
        raise SystemExit(
            "No common stable flutter_rust_bridge version found across "
            "pub.dev and crates.io"
        )

    return max(
        common_versions,
        key=lambda ver: tuple(int(part) for part in ver.split(".")),
    )


def main() -> None:
    print(resolve_latest_common_version())


if __name__ == "__main__":
    main()
