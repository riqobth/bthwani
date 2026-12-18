# Implementation Plan: Eligible Store ratings

## Summary

Record a score against the completed order under discovery ownership and expose an anonymous Store aggregate.

## Technical Context

PostgreSQL, Go, SQLC, OpenAPI, TypeScript and Expo.

## Constitution Check

No payment or order state changes. Public output contains aggregate values only.

## Project Structure

### Source Code (repository root)

Discovery migration and module, HTTP contract, API client, Store view and Customer receipt.

## Complexity Tracking

No new service or public review text is introduced.
