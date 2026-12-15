#!/usr/bin/env python3
"""Upload a signed Android App Bundle (.aab) to Google Play Internal Testing."""

import argparse
import os
import sys
import google_auth_httplib2
import httplib2
from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
from googleapiclient.http import MediaFileUpload

SCOPES = ["https://www.googleapis.com/auth/androidpublisher"]
DEFAULT_PACKAGE = "net.wedjaa.car_noise"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
APP_ROOT = os.path.dirname(SCRIPT_DIR)
DEFAULT_KEY = os.path.join(APP_ROOT, "android", "play-service-account.json")
DEFAULT_AAB = os.path.join(
    APP_ROOT, "build", "app", "outputs", "bundle", "release", "app-release.aab"
)


def main() -> int:
    parser = argparse.ArgumentParser(description="Upload AAB to Google Play track.")
    parser.add_argument("--package", default=DEFAULT_PACKAGE)
    parser.add_argument("--key", default=DEFAULT_KEY)
    parser.add_argument("--aab", default=DEFAULT_AAB)
    parser.add_argument("--track", default="internal")
    parser.add_argument("--status", default="completed", choices=["completed", "draft"])
    parser.add_argument("--notes", default="Internal test build")
    args = parser.parse_args()

    if not os.path.exists(args.key):
        print(f"ERROR: Service account JSON not found: {args.key}", file=sys.stderr)
        return 1
    if not os.path.exists(args.aab):
        print(f"ERROR: AAB not found: {args.aab}", file=sys.stderr)
        return 1

    creds = service_account.Credentials.from_service_account_file(
        args.key, scopes=SCOPES
    )
    raw_http = httplib2.Http(timeout=300)
    raw_http.redirect_codes = set(raw_http.redirect_codes) - {308}
    authed_http = google_auth_httplib2.AuthorizedHttp(creds, http=raw_http)
    service = build(
        "androidpublisher", "v3", http=authed_http, cache_discovery=False
    )

    print(f"Creating edit for {args.package}...", flush=True)
    edit = service.edits().insert(body={}, packageName=args.package).execute()
    edit_id = edit["id"]
    print(f"Edit ID: {edit_id}", flush=True)

    print(f"Uploading {args.aab}...", flush=True)
    media = MediaFileUpload(
        args.aab,
        mimetype="application/octet-stream",
        chunksize=5 * 1024 * 1024,
        resumable=True,
    )
    request = service.edits().bundles().upload(
        packageName=args.package, editId=edit_id, media_body=media
    )
    bundle = None
    while bundle is None:
        status, bundle = request.next_chunk(num_retries=3)
        if status:
            print(f"  Upload progress: {int(status.progress() * 100)}%", flush=True)
    version_code = bundle["versionCode"]
    print(f"Uploaded bundle versionCode={version_code}", flush=True)

    def update_and_commit(release_status: str) -> None:
        track_body = {
            "track": args.track,
            "releases": [
                {
                    "versionCodes": [str(version_code)],
                    "status": release_status,
                    "releaseNotes": [{"language": "en-US", "text": args.notes}],
                }
            ],
        }
        service.edits().tracks().update(
            packageName=args.package,
            editId=edit_id,
            track=args.track,
            body=track_body,
        ).execute()
        service.edits().commit(packageName=args.package, editId=edit_id).execute()

    try:
        update_and_commit(args.status)
        print(
            f"SUCCESS: Committed versionCode={version_code} to track='{args.track}' (status='{args.status}')."
        )
    except HttpError as e:
        err_text = e.content.decode("utf-8", errors="ignore") if e.content else str(e)
        if args.status == "completed" and "draft" in err_text.lower():
            print(
                "App is in draft state on Play Console; retrying with status='draft'..."
            )
            update_and_commit("draft")
            print(
                f"SUCCESS: Committed versionCode={version_code} to track='{args.track}' (status='draft')."
            )
        else:
            raise

    return 0


if __name__ == "__main__":
    sys.exit(main())
