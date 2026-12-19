# Merchant URL-synced navigation and catalog card UX

## Scope
- **Merchant URL-synced section state**: Derive `section` from Expo Router `useGlobalSearchParams` (`/?section=orders`, `/?section=catalog`, `/?section=store`, `/?section=finance`, `/?section=captains`, `/` for `overview`). Unknown values fall back safely to `overview`.
- **Reload preservation & store switching**: Pass `preserveSection = true` only during initial automatic store selection so reloading preserves the current section, while explicit store switches, `إدارة متاجري`, and logout reset to `overview`.
- **Feedback cards & quick submit**: Wrap `notice` in a `successSurface` card and `error` in a `warningSurface` card (`role="alert"`), and support `Enter` (`returnKeyType="done"`) on the new-store draft field.
- **Catalog card surface & sort indicator**: Upgrade `CatalogPanel` offer cards to `surface` with `radius="card"`, add compact semantic availability/low-stock badges while preserving the exact summary caption text, and show the active non-default sort label beside `ترتيب الكتالوج`.

## Acceptance
- Reloading Merchant Web on `/?section=catalog` keeps `الكتالوج والأسعار` visible and preserves `?section=catalog`.
- `pnpm run check:fast` and focused Merchant Playwright journeys (`merchant-activity`, `merchant-priority`) pass against the running local `preview` environment.
