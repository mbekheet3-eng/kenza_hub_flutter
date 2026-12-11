#!/usr/bin/env python3
"""Exercise the checkout order flow against Supabase TEST only.

Why a script and not a repo test: a live order needs a real buyer
account, which means credentials. Those must never be committed, so
this reads everything from the environment and refuses to run
against anything but the TEST project.

Required env:
  KENZA_TEST_SUPABASE_URL          https://<test-ref>.supabase.co
  KENZA_TEST_SUPABASE_PUBLISHABLE_KEY
  KENZA_TEST_BUYER_EMAIL / KENZA_TEST_BUYER_PASSWORD
  KENZA_TEST_PRODUCT_ID            a published TEST product NOT owned
                                   by the buyer
Optional:
  KENZA_TEST_QUANTITY              default 1

Default is a dry run (sign in + verify the product is published and
not the buyer's own). Pass --execute to actually create a
personal-pickup order on TEST via the same RPC the app uses
(create_personal_pickup_product_order), then read the order back and
print its id/status. Clean the order up afterwards in the TEST
dashboard; this script never deletes anything.
"""
import json
import os
import sys
import urllib.request

TEST_REF = "zmsqdmctgmquxfnyzzvl"  # kenza-hub-test; PROD is refused.
PROD_REF = "mxdcfewkajwvtwtjoeia"


def fail(msg):
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(2)


def call(url, key, path, method="GET", body=None, token=None):
    req = urllib.request.Request(url + path, method=method)
    req.add_header("apikey", key)
    req.add_header("Authorization", f"Bearer {token or key}")
    req.add_header("Content-Type", "application/json")
    data = json.dumps(body).encode() if body is not None else None
    with urllib.request.urlopen(req, data=data, timeout=30) as resp:
        raw = resp.read().decode()
        return json.loads(raw) if raw else None


def main():
    execute = "--execute" in sys.argv
    url = os.environ.get("KENZA_TEST_SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("KENZA_TEST_SUPABASE_PUBLISHABLE_KEY", "")
    email = os.environ.get("KENZA_TEST_BUYER_EMAIL", "")
    password = os.environ.get("KENZA_TEST_BUYER_PASSWORD", "")
    product_id = os.environ.get("KENZA_TEST_PRODUCT_ID", "")
    quantity = int(os.environ.get("KENZA_TEST_QUANTITY", "1"))

    if PROD_REF in url:
        fail("PROD project ref in URL; this script is TEST-only.")
    if TEST_REF not in url:
        fail(f"URL must be the TEST project ({TEST_REF}).")
    for name, value in [
        ("KENZA_TEST_SUPABASE_PUBLISHABLE_KEY", key),
        ("KENZA_TEST_BUYER_EMAIL", email),
        ("KENZA_TEST_BUYER_PASSWORD", password),
        ("KENZA_TEST_PRODUCT_ID", product_id),
    ]:
        if not value:
            fail(f"missing env {name}")

    auth = call(url, key, "/auth/v1/token?grant_type=password", "POST",
                {"email": email, "password": password})
    token = auth["access_token"]
    buyer_id = auth["user"]["id"]
    print(f"signed in as TEST buyer {buyer_id}")

    rows = call(url, key,
                f"/rest/v1/products?id=eq.{product_id}"
                "&select=id,owner_id,status,price", token=token)
    if not rows:
        fail("product not visible to buyer (missing/unpublished/audience).")
    product = rows[0]
    if product["status"] != "published":
        fail(f"product status is {product['status']}, not published.")
    if product["owner_id"] == buyer_id:
        fail("product belongs to the buyer; pick another seller's product.")
    print(f"product ok: price={product['price']} quantity={quantity}")

    if not execute:
        print("dry run only; re-run with --execute to create the order.")
        return

    order_id = call(url, key,
                    "/rest/v1/rpc/create_personal_pickup_product_order",
                    "POST",
                    {"p_product_id": product_id, "p_variant_id": None,
                     "p_quantity": quantity},
                    token=token)
    print(f"created TEST pickup order {order_id}")
    rows = call(url, key,
                f"/rest/v1/product_orders?id=eq.{order_id}"
                "&select=id,status,fulfillment_type,total_amount",
                token=token)
    print(f"order read back: {rows}")
    print("remember to clean this order up on TEST afterwards.")


if __name__ == "__main__":
    main()
