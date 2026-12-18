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
