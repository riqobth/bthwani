# Implementation Plan: Customer support notifications

## Summary

Record notifications from public support events in the same database transaction and expose scoped read operations to the Customer case panel.

## Technical Context

Go, PostgreSQL, SQLC, OpenAPI, TypeScript and Expo. The private support journal owns notification state.

## Constitution Check

Preserve the approved architecture and identity boundary. No external delivery or private data export.

## Project Structure

### Documentation (this feature)

Spec Kit specification, plan and acceptance tasks.

### Source Code (repository root)

Support migration and module, HTTP contract, API client and Customer support panel. Migration and authenticated journey tests verify the affected consumers.

## Complexity Tracking

No additional service is required.
