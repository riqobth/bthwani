# Import barcode matching

Reviewing a Store import can match valid barcode rows concurrently with at
most four authorized catalogue reads. Only exact matches can be selected.
A failed lookup leaves that row available for retry and preserves successful
matches. Leaving the Store stops scheduling further requests. No offers or
stock are written during matching.
