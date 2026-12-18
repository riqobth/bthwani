# Implementation Plan: Moderated Store reviews

## Summary

Extend discovery with optional written reviews tied to existing eligible ratings and an Operator moderation queue.

## Technical Context

PostgreSQL, SQLC, Go, OpenAPI, TypeScript, Expo and Ant Design.

## Constitution Check

Keep text private before explicit publication. The review does not change orders, payments or ratings.

## Project Structure

### Source Code (repository root)

Discovery migration and handlers, API client, Customer receipt and Store view, Operator moderation panel.

## Complexity Tracking

One immutable submission and one attributed moderation decision per rated order.
