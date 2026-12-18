# Plan
Use the existing Customer route and order history component with an orders query parameter. Keep the cart draft book at the Customer owner. Hide discovery and address editing while viewing orders. Reuse the existing navigation and product primitives.

## Analysis
The marketplace can contain many Stores and the order history currently follows discovery. A direct shortcut reduces scrolling while retaining the existing home journey and its state. No API or data changes are required.
