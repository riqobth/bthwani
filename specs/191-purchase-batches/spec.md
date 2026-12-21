# Multi-line purchase batches
A Merchant selects an active Store supplier and several distinct offers, reviews quantities, and creates one purchase batch. Every line remains an individually receivable purchase order. Creation succeeds atomically or creates no orders. Replays retain the original result and reject changed intent. History shows current received quantities.
