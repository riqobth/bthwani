# Store next opening

A Customer browsing a published Store outside its saved weekly hours can see
the next known opening in Aden time. Manual pauses have no known reopening
time. Empty schedules have no next opening. Exceptional closures override
weekly hours, including overnight periods. Browsing and checkout rules remain
unchanged. The detail response supplies the next opening when known.

The Store schedule authority owns the calculation. The Customer displays the
provided instant in Asia/Aden. Recheck at checkout as usual. Fleetbase Storefront
revision 6d9ab8f91d26e007c7773f99b560737dd6a476f3 was previously compared for
Store discovery under #54. Reuse BTHWANI's existing schedule enforcement and
avoid importing reference code or inventing operating hours.
