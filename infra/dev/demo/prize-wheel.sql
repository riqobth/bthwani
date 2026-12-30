-- Local synthetic campaign. Reapplying the seed preserves draws and capacity.
INSERT INTO promotions.synthetic_wheel_campaigns
 (key,budget_points,first_threshold,second_threshold,middle_points,maximum_points)
VALUES ('local-prize-wheel-v1',3000,7000,9500,100,300)
ON CONFLICT (key) DO NOTHING;
