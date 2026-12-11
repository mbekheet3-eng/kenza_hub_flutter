# Asset weight + thumbnail backfill plan (2026-12-11 audit)

## Bundled assets: 111 files, 14.90 MB total
- `assets/images/` 11.13 MB (62 files) — almost all welcome collage:
  40 JPG (7.18 MB) + 20 PNG (3.28 MB), all 60 referenced by
  `welcome_screen.dart`. This is the APK-size problem.
- `assets/icons/` 2.88 MB (21 files), several 65–295 KB PNGs shown
  at small sizes.
- `assets/logos/` 0.68 MB, root `assets/` 0.22 MB.

17 files (1.97 MB) are not referenced by exact filename from
lib/test/pubspec, incl. old splash variants
(`kenza_splash_screen.png` 521 KB, `logos/kenza_splash_2.png`,
`logos/IMG-kenza_splash2.jpg`, `images/kenza_splash_2.jpg`),
`logos/kenza_icon_1024.png` (likely launcher-icon source — keep),
unused icons (`notifications.png`, `browse.png`, `1000206207/8/9`,
two `*-removebg-preview.png`) and root `settings/delete/edit.png`,
`IMG_20261121_141541.png`, `icons/miscellaneous.jpg`.
Do NOT delete on this evidence alone: splash/launcher assets can be
referenced from Android/iOS config, and the welcome collage is a
visual the owner approved. Deletion/recompression also needs a
binary-capable push (the UTF-8 push-files path cannot carry images).

Recommended, owner-approved pass:
1. Recompress welcome images to max ~800px JPEG/WebP q80
   (est. 10.46 MB -> ~2–3 MB) and visually compare before/after.
2. Resize category/nav icons to their display size (<=256px).
3. Delete the confirmed-unused splash/icon files above.
4. Keep `kenza_icon_1024.png` as the icon source of truth.

## Old product thumbnails
New uploads get a 540px `*_thumb.jpg`; older images may not, so
cards download full originals. `scripts/backfill_product_thumbnails.py`
finds and creates the missing ones: dry-run by default, TEST-only
unless `--allow-prod`, env-only service-role key, idempotent,
originals untouched. Rollout: dry-run TEST -> execute TEST ->
verify in app -> owner approval -> dry-run PROD (count) ->
execute PROD -> dry-run again expecting 0 missing.
