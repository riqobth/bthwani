# Plan

The supplied reference shows a contextual Store header, rating and fulfillment
rows, category navigation, compact product cards and a persistent invoice.
The earlier Web preview showed a global navigation bar, separate back and refresh
actions, a tall Store overview and tall product cards. The Store screen now uses
the existing Customer routes, public Store data and cart commands.

Fleetbase Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
provides a header action composition in `addon/components/storefront/page-header.hbs`.
Keep BTHWANI identity, tokens, assets and authorization. The screenshot's price
matching and preparation time have no verified Store contract, so they cannot
be displayed as facts. Preserve published cover images and existing disclosures.

The shared UI owns the header, overview, fulfillment and category navigation.
Customer owns live search, favorites, rating and cart commands. Merchant previews
use the published Store snapshot and the draft appearance, with local interactions.
The Operator's embedded Customer preview uses synthetic data and the same shared
components. The Captain preview remains a separate task experience.

The design retains BTHWANI's green and ochre palette, published media, Arabic
typography and accessible control labels. The category chips filter the list.
The reference's stacked sections and exact colors are not reproduced. Product
imagery depends on published media, and missing images have a fallback.

Web builds for Customer, Merchant, Captain and Operator passed. Focused Web
journeys passed for public catalogue, shared catalogue, Store appearance,
favorites, delivery sources and the four isolated embedded previews. The
measured-quantity journey also exercises the shared product card and passed 55
checks after its fixture was updated to create categorized Stores and products
through the current owners. The five preceding focused journeys passed 101
cumulative checks and the embedded-preview journey passed 6 checks.

`pnpm run check:live` and `pnpm run check:fast` passed. The Web screenshots were
inspected at a narrow viewport. Android, iOS, and manual screen-reader testing
remain unverified. No real competitor orders were placed.

## Image-led refinement

Reuse the shared OfferCard and StoreOverview, and measure the Store content
pane for responsive columns. Adapt the image-led composition from
bthwani-suite-next at 416336db7f42c7131e214bfe72d7e3eaf6353869
(services/dsh/frontend/app-client/store/StoreHero.tsx and StoreCardPremium.tsx)
and bthwani-suite at 0f4a0fc
(dsh/frontend/app-client/parts/store/StoreMenuItemCard.tsx).
These historical sources provide design ideas only. Keep BTHWANI tokens,
published media and the existing cart and authorization contracts. The
existing Fleetbase header comparison remains applicable. Do not import
historical code or assets. Verify narrow and wide Web, keyboard actions and
the Merchant preview alongside Customer behavior.
