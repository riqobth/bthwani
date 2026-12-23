# Remember catalogue column mappings

Remember the last approved column mapping for the same account, Store and
service environment on the current device. Restore it only when the exact
header sequence matches. Keep row contents and import commands out of the
preference. A storage failure must leave manual mapping and import usable.
Migrate a matching previous tab preference when available. Allow the Merchant
to restore automatic mapping and clear the saved preference.

The inspected Fleetbase Pallet heading-row importer at
4b2cb8c38454ea156955d5088e1aa4f93500e744
(server/src/Imports/ProductsImport.php) does not provide this preference
lifecycle. Extend the existing BTHWANI mapping owner without importing code.
