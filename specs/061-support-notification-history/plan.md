# Implementation Plan: Support notification history

## Summary

Extend the private support journal with a scoped history read operation and a Customer history view.

## Technical Context

Use PostgreSQL, SQLC, Go, OpenAPI, TypeScript and existing Expo components.

## Constitution Check

Retain the support journal as the sole owner of notification state. History reads have no side effects.

## Project Structure

### Documentation (this feature)

Specification, plan and acceptance tasks.

### Source Code (repository root)

Support migration and handler, HTTP contract, API client and Customer notification panel.

## Complexity Tracking

No new service or UI framework is needed.

Reuse the shared notification read lifecycle for scoped reauthorization,
foreground recovery and stale-response fencing. Bind notification opening to
the support navigation revision and the parent write state. Refresh the list
immediately on a denied case read.
An identity denial also locks the support view until the same account is
verified again. Keep missing resources and transient failures distinct.
