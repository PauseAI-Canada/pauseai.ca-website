#!/usr/bin/env python3
"""Publish current staging identity without claiming a rollback or owner window."""

import argparse
import hashlib
import json
from datetime import UTC, datetime
from pathlib import Path
from time import monotonic
from urllib.parse import urlparse
from urllib.request import urlopen


def receipt(metadata, health, version, release_id, source, run_id, archive_sha256):
    expected = f"pauseai-ca-{version}-{run_id}"
    if release_id != expected or any(
        health.get(key) != value
        for key, value in {
            "env": "staging",
            "status": "ok",
            "database": "ok",
            "version": version,
            "release_id": expected,
            "pipeline_id": str(run_id),
        }.items()
    ):
        raise ValueError("Current staging identity does not match this release")
    artifacts = [a for a in metadata["artifacts"] if a["name"] == "pauseai-ca-release"]
    if len(artifacts) != 1:
        raise ValueError("Expected one retained release artifact")
    artifact = artifacts[0]
    if (
        artifact.get("expired") is not False
        or not artifact.get("digest", "").startswith("sha256:")
        or artifact.get("workflow_run", {}).get("head_sha") != source
        or datetime.fromisoformat(artifact["expires_at"].replace("Z", "+00:00"))
        <= datetime.now(UTC)
    ):
        raise ValueError("Release artifact is expired or belongs to another source")
    return {
        "schema": "pauseai-staging-restoration-receipt/1",
        "verified_at": datetime.now(UTC).isoformat(),
        "environment": "staging",
        "version": version,
        "release_id": expected,
        "source": source,
        "pipeline_id": str(run_id),
        "artifact": {
            "id": artifact["id"],
            "zip_digest": artifact["digest"],
            "release_tar_sha256": archive_sha256,
            "expires_at": artifact["expires_at"],
        },
        "health": health,
        "preservation": {
            "fresh_database_schema_and_upload_baseline_required": True,
            "database_restore_verified": False,
            "exact_rollback_reapply_verified": False,
        },
        "owner_window": None,
        "mutation_authorized": False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--metadata", type=Path, required=True)
    parser.add_argument("--release-dir", type=Path, required=True)
    parser.add_argument("--source", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--health-url", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    url = urlparse(args.health_url)
    if url.scheme != "https" or url.username or url.password or url.query:
        parser.error("Use a public HTTPS health URL without credentials or query")
    started = monotonic()
    try:
        with urlopen(args.health_url, timeout=15) as response:
            health = json.load(response)
            status = response.status
    except Exception:
        print(json.dumps({"service": url.hostname, "operation": "staging-health",
                          "correlation": args.run_id, "outcome": "failed",
                          "elapsed_seconds": round(monotonic() - started, 3)}))
        raise SystemExit("Staging health could not be verified") from None
    print(json.dumps({"service": url.hostname, "operation": "staging-health",
                      "correlation": args.run_id, "outcome": status,
                      "elapsed_seconds": round(monotonic() - started, 3)}))
    with (args.release_dir / "release.tar.gz").open("rb") as archive:
        archive_sha256 = hashlib.file_digest(archive, "sha256").hexdigest()
    result = receipt(
        json.loads(args.metadata.read_text()), health,
        (args.release_dir / "VERSION").read_text().strip(),
        (args.release_dir / "RELEASE_ID").read_text().strip(),
        args.source, args.run_id, archive_sha256,
    )
    args.output.write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    main()
