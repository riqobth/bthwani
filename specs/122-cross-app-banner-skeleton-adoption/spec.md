# Cross-app adoption of Banner, SkeletonCard, and Badge primitives

## Scope
- Replace duplicate inline feedback surfaces and loading skeletons with the shared `@bthwani/ui-expo/components` primitives (`Banner`, `SkeletonCard`, `Badge`):
  - `packages/ui-expo/src/features/delivery-board/DeliveryBoard.tsx`: use `Banner` for status/warning feedback messages.
  - `apps/customer/src/features/orders/CustomerOrders.tsx`: use `SkeletonCard` for order list loading and `Banner` for unavailable read error with retry action.
  - `apps/merchant/src/features/orders/OrdersPanel.tsx`: use `SkeletonCard` for loading, `Banner` for read error, and compact `Badge` chips for handover method (`توصيل` / `استلام`) and after-delivery review reports (`بلاغ ما بعد التسليم`).
  - `apps/merchant/src/features/dashboard/MerchantOverview.tsx`: use `SkeletonCard` for loading and `Banner` for unavailable orders read.
  - `apps/captain/src/features/delivery/MissionHistory.tsx`: use `SkeletonCard` for loading and `Banner` for read error.

## Acceptance
- All existing accessible roles, labels, and text strings remain intact.
- `pnpm run check:fast` passes.
- Focused Playwright browser journeys pass against the running local `preview` environment (`BTHWANI_BROWSER_CHANNEL=chrome`).
