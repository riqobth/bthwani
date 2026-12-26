# Visible catalogue images

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

The Customer Store requests image metadata only for the offers displayed on the current page. Preserve publication, availability and eligible pickup stock rules for both image metadata and image content.

## Acceptance

- Accept at most 24 distinct positive safe offer IDs in a scoped metadata request.
- Return only requested images belonging to eligible offers in the requested Store.
- Preserve the existing unscoped API for existing consumers and reject malformed input.
- Avoid constructing the full catalogue projection for individual image reads.

## Merchant image maintenance

An authorized Merchant can replace or remove images for private offers,
including legacy SKU identities and store-scoped catalogue variants. Shared
identities remain under Operator control. Require an explicit rights reference
and confirmation for uploads. Compare the previous digest, support replay of
the same result, and retain the actor and rights evidence. Public reads continue
to enforce publication and availability. Promotion review must detect image
changes after the reviewed snapshot.
