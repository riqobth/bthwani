# Ride service eligibility

Issue [#56](https://github.com/riqobth/bthwani/issues/56).

Captain ride offers hide requests whose pickup or drop-off service area or city is inactive, and Captain acceptance revalidates active service areas and cities before assigning a ride. Already-assigned rides remain visible and completable through `arrive`, `start`, and `complete` to preserve active custody.
