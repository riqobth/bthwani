# Implementation plan

## Summary

Keep ordering in the Merchant catalogue presentation owner. Use Arabic collation for names and offer IDs to break ties. Sort before filtering and paging.

## Technical context

The Expo application uses TypeScript and the existing product controls. The catalogue is already loaded under the authorized Store read. No storage or API changes are needed. Preserve the existing page size and editor lock.

## Ownership and safeguards

`catalog-list.ts` owns pure ordering. `CatalogPanel.tsx` owns selection and page state. Barcode navigation finds the offer in the same ordered list used for rendering. Existing stock and authorization checks remain in their owners.

## Verification

Client tests cover ordering, ties, source immutability and selection beyond a page boundary. Chrome exercises the rendered sequence, search and barcode navigation with intercepted synthetic responses. The stock request in that presentation test returns an unavailable response.

The connected Android device opened the ordering controls and selected name ordering. Its synthetic Store contained one offer, so multi-offer ordering on native remains unverified.
