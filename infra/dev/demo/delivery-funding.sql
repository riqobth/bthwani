-- Local synthetic scope only. No funding is available in an unseeded environment.
WITH b AS (
 INSERT INTO finance.synthetic_delivery_budgets(scope,currency)
 VALUES('local-delivery-subscription-v1','YER') ON CONFLICT DO NOTHING RETURNING scope
)
INSERT INTO finance.synthetic_delivery_budget_revisions(scope,revision,cap_minor)
 SELECT scope,1,1000000 FROM b;
