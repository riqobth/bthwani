# Implementation Plan: Internal support escalation

## Summary

Keep an immutable escalation record under support ownership and expose it through the existing Operator application.

## Technical Context

PostgreSQL case locking, Go, SQLC, OpenAPI, TypeScript and Ant Design.

## Constitution Check

Escalation grants no new role and triggers no financial or custody action.

## Project Structure

### Source Code (repository root)

Support migration, module, contract, API client and Operator panel.

## Complexity Tracking

The existing support journal and queue remain authoritative.
