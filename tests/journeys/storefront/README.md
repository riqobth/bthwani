# Local storefront preview

Start the synthetic profile with `./dev live up all --profile storefront-ui`.
Use its state directory from `./dev live status --profile storefront-ui`:

```sh
python3 -B tests/journeys/storefront/seed-preview.py --state /path/to/profile-storefront-ui
python3 -B tests/journeys/storefront/verify-preview.py --state /path/to/profile-storefront-ui --screenshots /tmp/storefront-shots
```

The seed uses local authenticated APIs, including merchant marketplace consent
and operator publication. The browser checks exercise Customer discovery,
responsive Store, product detail and cart, then Merchant image upload and public
readback. The Merchant check restores the original synthetic image using its
current digest. The fixture photos and logo are original AI generated demo art;
they do not represent real inventory or a merchant's rights to images.
