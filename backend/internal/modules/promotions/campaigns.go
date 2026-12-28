package promotions

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeMarketing[T any](w http.ResponseWriter, raw []byte, err error, status int) {
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023", "23514":
			httpapi.WriteError(w, 400)
		case "23505", "40001":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result T
	if json.Unmarshal(raw, &result) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, status, result)
}

func (a Promotions) ListStoreMarketingCampaigns(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreCampaigns(r.Context(), queries.StoreCampaignsParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id})
	writeMarketing[[]httpapi.StoreMarketingCampaign](w, raw, err, 200)
}

func (a Promotions) CreateStoreMarketingCampaign(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateMarketingCampaignInput
	if !httpapi.ValidSafeID(id) || !decodeBody(w, r, &body) {
		if !httpapi.ValidSafeID(id) {
			httpapi.WriteError(w, 400)
		}
		return
	}
	title := strings.TrimSpace(body.Title)
	if !httpapi.ValidSafeID(body.CouponId) || len([]rune(title)) < 1 || len([]rune(title)) > 80 ||
		body.StartsAt.IsZero() || !body.EndsAt.After(body.StartsAt) {
		httpapi.WriteError(w, 400)
		return
	}
	var budgetCap pgtype.Int8
	var budgetCurrency pgtype.Text
	if (body.BudgetCapMinor == nil) != (body.BudgetCurrency == nil) {
		httpapi.WriteError(w, 400)
		return
	}
	if body.BudgetCapMinor != nil && body.BudgetCurrency != nil {
		curr := strings.ToUpper(strings.TrimSpace(*body.BudgetCurrency))
		if !httpapi.ValidSafeID(*body.BudgetCapMinor) || len(curr) != 3 {
			httpapi.WriteError(w, 400)
			return
		}
		for _, ch := range curr {
			if ch < 'A' || ch > 'Z' {
				httpapi.WriteError(w, 400)
				return
			}
		}
		budgetCap = pgtype.Int8{Int64: *body.BudgetCapMinor, Valid: true}
		budgetCurrency = pgtype.Text{String: curr, Valid: true}
	}
	raw, err := a.queries.CreateCampaign(r.Context(), queries.CreateCampaignParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, CouponID: body.CouponId, Title: title,
		StartsAt: pgtype.Timestamptz{Time: body.StartsAt, Valid: true}, EndsAt: pgtype.Timestamptz{Time: body.EndsAt, Valid: true}, OptIn: body.PlatformOptIn,
		BudgetCapMinor: budgetCap, BudgetCurrency: budgetCurrency,
	})
	writeMarketing[httpapi.StoreMarketingCampaign](w, raw, err, 201)
}

func (a Promotions) SetStoreMarketingCampaignState(w http.ResponseWriter, r *http.Request, id, campaignId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(campaignId) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.SetMarketingCampaignStateInput
	if !decodeBody(w, r, &body) {
		return
	}
	if !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.UpdateStoreCampaign(r.Context(), queries.UpdateStoreCampaignParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, CampaignID: campaignId, Revision: body.Revision,
		Enabled: body.Enabled, OptIn: body.PlatformOptIn,
	})
	writeMarketing[httpapi.StoreMarketingCampaign](w, raw, err, 200)
}

func (a Promotions) ListOperatorMarketingCampaigns(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorCampaigns(r.Context())
	writeMarketing[[]httpapi.OperatorMarketingCampaign](w, raw, err, 200)
}

func (a Promotions) FeatureOperatorMarketingCampaign(w http.ResponseWriter, r *http.Request, campaignId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(campaignId) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.FeatureMarketingCampaignInput
	if !decodeBody(w, r, &body) {
		return
	}
	if !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.FeatureCampaign(r.Context(), queries.FeatureCampaignParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, CampaignID: campaignId, Revision: body.Revision, Featured: body.Featured,
	})
	writeMarketing[httpapi.StoreMarketingCampaign](w, raw, err, 200)
}

func (a Promotions) ListFeaturedMarketingCampaigns(w http.ResponseWriter, r *http.Request) {
	raw, err := a.queries.FeaturedCampaigns(r.Context())
	writeMarketing[[]httpapi.FeaturedMarketingCampaign](w, raw, err, 200)
}

func (a Promotions) GetStoreMarketingResults(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreMarketingResultsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || (params.Days != 7 && params.Days != 30) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreCampaignResults(r.Context(), queries.StoreCampaignResultsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, Days: int32(params.Days),
	})
	writeMarketing[httpapi.MarketingResults](w, raw, err, 200)
}

func (a Promotions) GetOperatorMarketingResults(w http.ResponseWriter, r *http.Request, params httpapi.GetOperatorMarketingResultsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if params.Days != 7 && params.Days != 30 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorCampaignResults(r.Context(), queries.OperatorCampaignResultsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Days: int32(params.Days),
	})
	writeMarketing[httpapi.MarketingResults](w, raw, err, 200)
}

func (a Promotions) ListPublicStoreMarketingCampaigns(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicStoreCampaigns(r.Context(), id)
	writeMarketing[[]httpapi.FeaturedMarketingCampaign](w, raw, err, 200)
}
