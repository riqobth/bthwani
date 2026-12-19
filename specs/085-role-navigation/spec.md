# Customer and Captain navigation accessibility

Expose the current destination to assistive technology on Web and native navigation. Preserve existing routes, labels and responsive layouts.

## Customer navigation reflow (#29)

At 850 CSS pixels, the wide Customer header previously placed the delivery-area button 38 pixels outside the viewport. All six destinations and delivery areas must remain visible and operable at compact, breakpoint and desktop widths, including light and dark themes. Keyboard activation must preserve the selected destination and the delivery-area route. Preserve the compact footer, Arabic labels, and Store/cart ownership.

On the compact Captain screen, the explicit return-to-mission action uses the canonical actionable control, is at least 44 CSS pixels high on Web, and activates the same mission tab by keyboard. No task or location state is changed.

Captain compact navigation keeps mission, rides and parcels visible. The
remaining destinations open through More, which indicates when a secondary
destination is selected. Selecting a destination closes More. The wide
sidebar retains direct access to all destinations and existing URLs.
