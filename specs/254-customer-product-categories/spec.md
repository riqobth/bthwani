# Browse products by managed category

Customers can browse eligible offers in a Store by the active product category
assigned to their shared catalogue product. Keep Store classification and
merchandising sections separate. Show only categories represented by currently
eligible offers in that Store. Unclassified offers remain available under All
products. Private products never inherit a global category.

The existing Store search accepts category names and aliases with Arabic
normalization alongside title, unit, item number and exact barcode. Search,
category selection and sorting work together. Loading and failed reads remain
visible and retryable. Preserve cart identities and existing pickup eligibility.
Retired categories disappear from public discovery while existing assignments
remain available to authorized management.

Use the existing public catalogue and Store browsing journey. Fleetbase
Storefront 6d9ab8f91d26e007c7773f99b560737dd6a476f3
`addon/components/storefront/product/category-sidebar.js` groups categories
for inventory management. BTHWANI uses its managed product identity and
eligible Store offers for Customer browsing. No reference code is imported.
