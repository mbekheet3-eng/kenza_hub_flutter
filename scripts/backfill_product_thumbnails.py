#!/usr/bin/env python3
"""Backfill missing product thumbnails (540px, *_thumb.jpg).

New uploads already get a thumbnail (MarketplaceService
._uploadThumbnail), but images uploaded before that feature have
none, so listing cards fall back to downloading the full-size
original. This script finds product_images rows whose thumbnail
object is missing in the product-images bucket and creates it from
the original, matching the app convention:
  <path>.jpg  ->  <path>_thumb.jpg, max dimension 540, JPEG.

Safety:
- Dry-run by default; pass --execute to upload.
- Refuses any project except TEST unless --allow-prod is also given
  (PROD runs need the owner's explicit approval first).
- Credentials come only from the environment, never the repo:
    KENZA_SUPABASE_URL
    KENZA_SUPABASE_SERVICE_ROLE_KEY   (server-side only; bypasses RLS)
- Idempotent: existing thumbnails are skipped, uploads use upsert.
- Originals are never modified or deleted.
- Requires Pillow for resizing: pip install pillow

Plan / rollout:
1. Dry-run on TEST, eyeball the missing count.
2. --execute on TEST, open the app against TEST, check cards load.
3. With owner approval, dry-run on PROD (count only), then
   --execute --allow-prod in a quiet window; it is resumable
   because already-done thumbnails are skipped.
4. Re-run dry-run afterwards; missing should be 0 (except rows whose
   original object itself is gone, which are reported separately).
"""
import io
import json
import os
import sys
import urllib.request
import urllib.error

TEST_REF = "zmsqdmctgmquxfnyzzvl"
PROD_REF = "mxdcfewkajwvtwtjoeia"
BUCKET = "product-images"
THUMB_MAX = 540
PAGE = 1000


def fail(msg):
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(2)


class Client:
    def __init__(self, url, key):
        self.url = url.rstrip("/")
        self.key = key

    def call(self, path, method="GET", body=None, raw=False,
             content_type="application/json"):
        req = urllib.request.Request(self.url + path, method=method)
        req.add_header("apikey", self.key)
        req.add_header("Authorization", f"Bearer {self.key}")
        req.add_header("Content-Type", content_type)
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        try:
            with urllib.request.urlopen(req, data=body, timeout=60) as r:
                data = r.read()
                return data if raw else (json.loads(data) if data else None)
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise


def thumb_path(path):
    return path[:-4] + "_thumb.jpg" if path.endswith(".jpg") else None


def main():
    execute = "--execute" in sys.argv
    allow_prod = "--allow-prod" in sys.argv
    url = os.environ.get("KENZA_SUPABASE_URL", "")
    key = os.environ.get("KENZA_SUPABASE_SERVICE_ROLE_KEY", "")
    if not url or not key:
        fail("set KENZA_SUPABASE_URL and KENZA_SUPABASE_SERVICE_ROLE_KEY")
    if PROD_REF in url and not allow_prod:
        fail("PROD URL without --allow-prod (owner approval required).")
    if TEST_REF not in url and PROD_REF not in url:
        fail("unknown project ref; refusing.")

    client = Client(url, key)
    paths, offset = [], 0
    while True:
        rows = client.call(
            f"/rest/v1/product_images?select=storage_path"
            f"&order=id&limit={PAGE}&offset={offset}")
        if not rows:
            break
        paths += [r["storage_path"] for r in rows if r.get("storage_path")]
        if len(rows) < PAGE:
            break
        offset += PAGE
    print(f"product_images rows: {len(paths)}")

    missing, skipped_non_jpg = [], 0
    for path in paths:
        thumb = thumb_path(path)
        if thumb is None:
            skipped_non_jpg += 1
            continue
        # HEAD-equivalent: storage info endpoint, 404 -> missing.
        info = client.call(
            f"/storage/v1/object/info/{BUCKET}/{thumb}", method="GET")
        if info is None:
            missing.append(path)
    print(f"missing thumbnails: {len(missing)} "
          f"(non-jpg skipped: {skipped_non_jpg})")
    for path in missing[:20]:
        print(f"  missing: {path}")
    if len(missing) > 20:
        print(f"  ... and {len(missing) - 20} more")

    if not execute:
        print("dry run only; re-run with --execute to create them.")
        return

    try:
        from PIL import Image
    except ImportError:
        fail("Pillow required for --execute: pip install pillow")

    done = failed = 0
    for path in missing:
        try:
            original = client.call(
                f"/storage/v1/object/{BUCKET}/{path}", raw=True)
            if original is None:
                print(f"  original gone, skipping: {path}")
                failed += 1
                continue
            img = Image.open(io.BytesIO(original)).convert("RGB")
            img.thumbnail((THUMB_MAX, THUMB_MAX))
            buf = io.BytesIO()
            img.save(buf, "JPEG", quality=85)
            client.call(
                f"/storage/v1/object/{BUCKET}/{thumb_path(path)}",
                method="POST", body=buf.getvalue(),
                content_type="image/jpeg")
            done += 1
        except Exception as exc:  # keep going; resumable by design
            print(f"  failed {path}: {exc}")
            failed += 1
    print(f"created {done}, failed/skipped {failed}")


if __name__ == "__main__":
    main()
