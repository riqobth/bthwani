# Plan

Apply the Merchant navigation finding to the Customer and Captain navigation owners. Keep native accessibility state and explicitly expose pressed state on Web. Verify real navigation at narrow and wide widths in Chrome.

Chrome verified destination state after navigation at 430 and 1200 pixels for both applications. Native screen-reader behavior remains unverified.

Use the existing Customer navigation owner. Adapt the two-row heading/actions and navigation separation observed in Shopify Dawn (local reference `ff017e5`, `assets/base.css` header grid), without importing its implementation. Retain Expo layouts, Arabic wordmark, semantic color and control tokens. Check reflow against [WCAG 1.4.10](https://www.w3.org/WAI/WCAG22/Understanding/reflow.html). The browser test checks control geometry, keyboard activation, and the delivery area route without changing product state.
