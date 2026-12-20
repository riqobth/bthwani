# Implementation Plan: Catalogue promotion image review

## Summary

Extend the existing proposal read model with snapshot fingerprints. Reuse the authorized Operator image read endpoint and the existing publication transaction.

## Technical context and ownership

Catalogue owns snapshot persistence and publication checks. Migration 151 extends the read projection. OpenAPI and generated clients describe the new field. Operator Web loads images individually and compares fingerprints. The existing React and Ant Design review surface retains focus and navigation.

## Dependencies and consistency

The read projection and contract precede the consumer. Snapshot order follows variant IDs. Image changes after display remain subject to the publication transaction's final check. No new image storage, permissions or external services are introduced.

## Verification

Run the locked migration verifier, affected type and Go checks, Web builds and the isolated Merchant/Operator browser journey. The browser checks approval is disabled while the image is pending. SQL checks snapshot preservation and stale publication rejection.

## Scope limits

Native device acceptance and remote integration remain part of #24. The Operator review uses current images and cannot retrieve an older image after replacement.
