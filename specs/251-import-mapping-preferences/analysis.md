# Verification

The last reviewed mapping is stored per account and Store on the current
device. Browser preferences use local storage and native preferences use the
existing secure storage. Only headings and column positions are retained.
Exact header matching prevents applying a mapping to a different layout.
The previous tab preference is migrated after a successful write.

Unit checks cover scope isolation, reset, failed storage and migration.
The Chrome journey mapped a custom heading, opened a new tab in the same
browser profile, restored the mapping and reset it. Focused HTTP and browser
qualification, Merchant Web build, and live and fast checks passed.

The first two browser attempts exposed test setup issues with Playwright
context ownership and shared login state. The corrected test passed.
Native secure storage interaction remains unverified on the locked device.
