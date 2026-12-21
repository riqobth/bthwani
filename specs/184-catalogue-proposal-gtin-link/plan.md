# Implementation Plan: Catalogue proposal barcode links

## Summary

Extend the existing catalogue decision transaction with a GTIN comparison under its existing variant lock. Retain the current scope check and retry behavior.

## Dependencies and consistency

The proposal and candidate already expose normalized GTINs. The Operator disables incompatible candidates. The database independently rechecks the current variant at decision time. Existing approved decisions and offers remain unchanged.

## Verification

Exercise conflicting, missing and matching GTINs in PostgreSQL. Check the Operator's disabled candidate in the isolated catalogue browser journey. Run migration upgrade and affected source checks.
