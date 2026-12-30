package bootstrap

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Gift Credits (Finance)
func (a api) IssueGiftCredit(w http.ResponseWriter, r *http.Request) {
	a.Finance.GiftCreditHandler().Issue(w, r)
}

func (a api) ReadGiftCredit(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Finance.GiftCreditHandler().Read(w, r)
}

func (a api) VerifyGiftCreditRecipient(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Finance.GiftCreditHandler().VerifyRecipient(w, r)
}

func (a api) RedeemGiftCredit(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Finance.GiftCreditHandler().Redeem(w, r)
}

func (a api) CancelGiftCredit(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Finance.GiftCreditHandler().Cancel(w, r)
}

// Loyalty Points & Campaign Budget (Promotions)
func (a api) ReadOperatorLoyaltyAccount(w http.ResponseWriter, r *http.Request, _ httpapi.ReadOperatorLoyaltyAccountParams) {
	a.Promotions.LoyaltyHandler().GetOperatorLoyaltyAccount(w, r)
}

func (a api) ReadLoyaltyAccount(w http.ResponseWriter, r *http.Request, _ httpapi.ReadLoyaltyAccountParams) {
	a.Promotions.LoyaltyHandler().GetLoyaltyAccount(w, r)
}

func (a api) EarnLoyaltyPoints(w http.ResponseWriter, r *http.Request) {
	a.Promotions.LoyaltyHandler().EarnLoyaltyPoints(w, r)
}

func (a api) RedeemLoyaltyPoints(w http.ResponseWriter, r *http.Request) {
	a.Promotions.LoyaltyHandler().RedeemLoyaltyPoints(w, r)
}

func (a api) ReverseLoyaltyPoints(w http.ResponseWriter, r *http.Request) {
	a.Promotions.LoyaltyHandler().ReverseLoyaltyPoints(w, r)
}

func (a api) ReserveCampaignBudget(w http.ResponseWriter, r *http.Request) {
	a.Promotions.LoyaltyHandler().ReserveCampaignBudget(w, r)
}

func (a api) ReleaseCampaignBudget(w http.ResponseWriter, r *http.Request) {
	a.Promotions.LoyaltyHandler().ReleaseCampaignBudget(w, r)
}

// External Delivery (Fulfillment)
func (a api) QuoteExternalDelivery(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Fulfillment.ExternalDeliveryHandler().Quote(w, r)
}

func (a api) ReadExternalDelivery(w http.ResponseWriter, r *http.Request, _ int64, _ int64) {
	a.Fulfillment.ExternalDeliveryHandler().Read(w, r)
}

func (a api) ConfirmExternalDelivery(w http.ResponseWriter, r *http.Request, _ int64, _ int64) {
	a.Fulfillment.ExternalDeliveryHandler().Confirm(w, r)
}

func (a api) CancelExternalDelivery(w http.ResponseWriter, r *http.Request, _ int64, _ int64) {
	a.Fulfillment.ExternalDeliveryHandler().Cancel(w, r)
}

// Temporary Read-Only Support Access (Identity)
func (a api) ListSupportTempAccess(w http.ResponseWriter, r *http.Request) {
	a.Identity.SupportTempAccessHandler().HandleList(w, r)
}

func (a api) GrantSupportTempAccess(w http.ResponseWriter, r *http.Request) {
	a.Identity.SupportTempAccessHandler().HandleGrant(w, r)
}

func (a api) VerifySupportTempAccess(w http.ResponseWriter, r *http.Request, _ httpapi.VerifySupportTempAccessParams) {
	a.Identity.SupportTempAccessHandler().HandleVerify(w, r)
}

func (a api) RevokeSupportTempAccess(w http.ResponseWriter, r *http.Request, _ int64) {
	a.Identity.SupportTempAccessHandler().HandleRevoke(w, r)
}

func (a api) ReadPlatformLoyaltyProgram(w http.ResponseWriter, r *http.Request) {
	a.Promotions.ReadPlatformLoyaltyProgram(w, r)
}
func (a api) WritePlatformLoyaltyProgram(w http.ResponseWriter, r *http.Request) {
	a.Promotions.WritePlatformLoyaltyProgram(w, r)
}
func (a api) ReadStoreLoyaltyProgram(w http.ResponseWriter, r *http.Request, id int64) {
	a.Promotions.ReadStoreLoyaltyProgram(w, r, id)
}
func (a api) WriteStoreLoyaltyProgram(w http.ResponseWriter, r *http.Request, id int64) {
	a.Promotions.WriteStoreLoyaltyProgram(w, r, id)
}
