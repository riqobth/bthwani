-- +goose Up
CREATE TABLE promotions.campaigns (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    coupon_id bigint NOT NULL,
    title text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    platform_opt_in boolean DEFAULT false NOT NULL,
    featured boolean DEFAULT false NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT campaigns_check CHECK ((ends_at > starts_at)),
    CONSTRAINT campaigns_check1 CHECK (((NOT featured) OR platform_opt_in)),
    CONSTRAINT campaigns_revision_check CHECK ((revision >= 1)),
    CONSTRAINT campaigns_title_check CHECK (((title = btrim(title)) AND ((char_length(title) >= 1) AND (char_length(title) <= 80)) AND (title !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE promotions.coupons (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    code text NOT NULL,
    title text NOT NULL,
    discount_type text NOT NULL,
    discount_value bigint NOT NULL,
    currency text,
    min_subtotal_minor bigint DEFAULT 0 NOT NULL,
    max_redemptions integer,
    redeemed_count integer DEFAULT 0 NOT NULL,
    funding_source text DEFAULT 'merchant'::text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    starts_at timestamp with time zone,
    expires_at timestamp with time zone,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT coupons_check CHECK (((redeemed_count >= 0) AND ((max_redemptions IS NULL) OR (redeemed_count <= max_redemptions)))),
    CONSTRAINT coupons_check1 CHECK ((((discount_type = 'fixed_minor'::text) AND (currency IS NOT NULL)) OR ((discount_type = 'percent_bps'::text) AND (currency IS NULL) AND (discount_value <= 10000)))),
    CONSTRAINT coupons_check2 CHECK (((starts_at IS NULL) OR (expires_at IS NULL) OR (expires_at > starts_at))),
    CONSTRAINT coupons_code_check CHECK (((code = upper(btrim(code))) AND ((char_length(code) >= 3) AND (char_length(code) <= 32)) AND (code ~ '^[A-Z0-9_-]+$'::text))),
    CONSTRAINT coupons_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT coupons_discount_type_check CHECK ((discount_type = ANY (ARRAY['fixed_minor'::text, 'percent_bps'::text]))),
    CONSTRAINT coupons_discount_value_check CHECK ((discount_value > 0)),
    CONSTRAINT coupons_funding_source_check CHECK ((funding_source = 'merchant'::text)),
    CONSTRAINT coupons_max_redemptions_check CHECK (((max_redemptions IS NULL) OR (max_redemptions > 0))),
    CONSTRAINT coupons_min_subtotal_minor_check CHECK ((min_subtotal_minor >= 0)),
    CONSTRAINT coupons_revision_check CHECK ((revision >= 1)),
    CONSTRAINT coupons_title_check CHECK (((title = btrim(title)) AND ((char_length(title) >= 1) AND (char_length(title) <= 80)) AND (title !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE promotions.order_redemptions (
    order_id bigint NOT NULL,
    coupon_id bigint NOT NULL,
    store_id bigint NOT NULL,
    code text NOT NULL,
    title text NOT NULL,
    funding_source text DEFAULT 'merchant'::text NOT NULL,
    discount_type text NOT NULL,
    discount_value bigint NOT NULL,
    currency text NOT NULL,
    subtotal_minor bigint NOT NULL,
    discount_minor bigint NOT NULL,
    final_total_minor bigint NOT NULL,
    redeemed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    released_at timestamp with time zone,
    CONSTRAINT order_redemptions_check CHECK (((discount_minor >= 0) AND (discount_minor <= subtotal_minor))),
    CONSTRAINT order_redemptions_check1 CHECK ((final_total_minor = (subtotal_minor - discount_minor))),
    CONSTRAINT order_redemptions_code_check CHECK (((code = upper(btrim(code))) AND ((char_length(code) >= 3) AND (char_length(code) <= 32)))),
    CONSTRAINT order_redemptions_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT order_redemptions_discount_type_check CHECK ((discount_type = ANY (ARRAY['fixed_minor'::text, 'percent_bps'::text]))),
    CONSTRAINT order_redemptions_discount_value_check CHECK ((discount_value > 0)),
    CONSTRAINT order_redemptions_funding_source_check CHECK ((funding_source = 'merchant'::text)),
    CONSTRAINT order_redemptions_subtotal_minor_check CHECK ((subtotal_minor >= 0)),
    CONSTRAINT order_redemptions_title_check CHECK (((title = btrim(title)) AND ((char_length(title) >= 1) AND (char_length(title) <= 80))))
);

ALTER TABLE promotions.campaigns ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME promotions.campaigns_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE promotions.coupons ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME promotions.coupons_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
