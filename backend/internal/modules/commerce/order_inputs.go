package commerce

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCatalogIdentityVersion(version string) bool {
	if len(version) != 64 {
		return false
	}
	for _, c := range version {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	return true
}

func validCouponCodeSyntax(code string) bool {
	if len(code) < 3 || len(code) > 32 {
		return false
	}
	for i := 0; i < len(code); i++ {
		c := code[i]
		if !((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-') {
			return false
		}
	}
	return true
}

func decodeCreateOrder(body io.Reader) (httpapi.CreateOrderInput, []int64, []int32, bool) {
	var out httpapi.CreateOrderInput
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(body, 65536,
		[]string{"requestId", "storeId", "items", "expectedTotalMinor"},
		[]string{"onTheWayRequest", "handoverMethod", "deliveryDestination", "deliverySource", "pickupSelection", "centralPickup", "couponCode", "paymentMode", "walletMinor", "riskConfirmed", "savedAddressId", "campaignId", "storePolicyRevisions", "draftToken", "deliveryThresholdReview", "gift", "automaticDiscountReview", "quantityDiscountFingerprint"})
	if !ok {
		return out, nil, nil, false
	}
	reqStr, okR := fields["requestId"].(string)
	reqID, validRequest := httpapi.ParseNonNilUUID(reqStr)
	storeID, okS := httpapi.ParseStrictInt64(fields["storeId"], 1, 9007199254740991)
	rawItems, okI := fields["items"].([]any)
	if !okR || !validRequest || !okS || !okI || len(rawItems) < 1 || len(rawItems) > 50 {
		return out, nil, nil, false
	}
	if raw, found := fields["onTheWayRequest"]; found {
		request, valid := raw.(string)
		if !valid || request == "" || !httpapi.ValidTextField(request, 300) {
			return out, nil, nil, false
		}
		out.OnTheWayRequest = &request
	}
	if raw, found := fields["gift"]; found {
		gift, ok := raw.(map[string]any)
		if !ok || len(gift) > 1 {
			return out, nil, nil, false
		}
		parsed := httpapi.OrderGift{}
		if value, present := gift["message"]; present {
			message, valid := value.(string)
			if !valid || message == "" || !httpapi.ValidTextField(message, 300) {
				return out, nil, nil, false
			}
			parsed.Message = &message
		} else if len(gift) != 0 {
			return out, nil, nil, false
		}
		out.Gift = &parsed
	}
	if raw, found := fields["draftToken"]; found {
		token, valid := raw.(string)
		if !valid {
			return out, nil, nil, false
		}
		parsed, valid := httpapi.ParseNonNilUUID(token)
		if !valid {
			return out, nil, nil, false
		}
		out.DraftToken = &parsed
	}
	if raw, found := fields["storePolicyRevisions"]; found {
		values, ok := raw.(map[string]any)
		if !ok || len(values) != 4 {
			return out, nil, nil, false
		}
		revisions := httpapi.StorePolicyRevisions{}
		for name, dest := range map[string]*int64{"returns": &revisions.Returns, "warranty": &revisions.Warranty, "privacy": &revisions.Privacy, "terms": &revisions.Terms} {
			value, valid := httpapi.ParseStrictInt64(values[name], 0, 9007199254740991)
			if !valid {
				return out, nil, nil, false
			}
			*dest = value
		}
		out.StorePolicyRevisions = &revisions
	}
	if raw, found := fields["quantityDiscountFingerprint"]; found {
		value, valid := raw.(string)
		if !valid || len(value) != 64 {
			return out, nil, nil, false
		}
		for _, c := range value {
			if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
				return out, nil, nil, false
			}
		}
		out.QuantityDiscountFingerprint = &value
	}
	if raw, found := fields["automaticDiscountReview"]; found {
		values, ok := raw.(map[string]any)
		discount, valid := httpapi.ParseStrictInt64(values["discountMinor"], 0, 9007199254740991)
		if !ok || !valid {
			return out, nil, nil, false
		}
		review := httpapi.AutomaticDiscountReview{DiscountMinor: discount}
		if discount == 0 {
			if len(values) != 1 {
				return out, nil, nil, false
			}
		} else {
			id, idOK := httpapi.ParseStrictInt64(values["campaignId"], 1, 9007199254740991)
			code, codeOK := values["code"].(string)
			if len(values) != 3 || !idOK || !codeOK || !validCouponCodeSyntax(code) || strings.ToUpper(code) != code {
				return out, nil, nil, false
			}
			review.CampaignId, review.Code = &id, &code
		}
		out.AutomaticDiscountReview = &review
	}
	if raw, found := fields["campaignId"]; found {
		id, valid := httpapi.ParseStrictInt64(raw, 1, 9007199254740991)
		if !valid {
			return out, nil, nil, false
		}
		out.CampaignId = &id
	}
	total, valid := httpapi.ParseStrictInt64(fields["expectedTotalMinor"], 0, 9007199254740991)
	if !valid {
		return out, nil, nil, false
	}
	out.ExpectedTotalMinor = total

	if handoverRaw, hasHandover := fields["handoverMethod"]; hasHandover {
		methodStr, okM := handoverRaw.(string)
		method := httpapi.HandoverMethod(methodStr)
		if !okM || !method.Valid() {
			return out, nil, nil, false
		}
		out.HandoverMethod = &method
	}
	if raw, found := fields["deliveryThresholdReview"]; found {
		values, ok := raw.(map[string]any)
		if !ok || len(values) != 2 || out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery {
			return out, nil, nil, false
		}
		version, vOK := httpapi.ParseStrictInt64(values["version"], 1, 9007199254740991)
		platform, pOK := httpapi.ParseStrictInt64(values["platformVersion"], 1, 9007199254740991)
		if !vOK || !pOK {
			return out, nil, nil, false
		}
		out.DeliveryThresholdReview = &httpapi.DeliveryThresholdReview{Version: version, PlatformVersion: platform}
	}
	if destRaw, hasDest := fields["deliveryDestination"]; hasDest {
		if out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery {
			return out, nil, nil, false
		}
		destObj, okD := destRaw.(map[string]any)
		if !okD || (len(destObj) != 3 && len(destObj) != 5) {
			return out, nil, nil, false
		}
		areaID, okArea := httpapi.ParseStrictInt64(destObj["serviceAreaId"], 1, 9007199254740991)
		address, okAddr := destObj["address"].(string)
		recipient, okRec := destObj["recipientName"].(string)
		if !okArea || !okAddr || !okRec ||
			address == "" || !httpapi.ValidTextField(address, 240) ||
			recipient == "" || !httpapi.ValidTextField(recipient, 100) {
			return out, nil, nil, false
		}
		var lat, lon *float64
		if len(destObj) == 5 {
			latN, okLat := destObj["latitude"].(json.Number)
			lonN, okLon := destObj["longitude"].(json.Number)
			if !okLat || !okLon {
				return out, nil, nil, false
			}
			a, e1 := latN.Float64()
			b, e2 := lonN.Float64()
			if e1 != nil || e2 != nil || math.IsNaN(a) || math.IsNaN(b) || a < -90 || a > 90 || b < -180 || b > 180 {
				return out, nil, nil, false
			}
			lat, lon = &a, &b
		}
		out.DeliveryDestination = &httpapi.DeliveryDestinationInput{
			ServiceAreaId: areaID,
			Address:       address,
			RecipientName: recipient, Latitude: lat, Longitude: lon,
		}
	}
	if raw, found := fields["savedAddressId"]; found {
		id, valid := httpapi.ParseStrictInt64(raw, 1, 9007199254740991)
		if !valid || out.DeliveryDestination == nil {
			return out, nil, nil, false
		}
		out.SavedAddressId = &id
	}
	if sourceRaw, hasSource := fields["deliverySource"]; hasSource {
		sourceStr, ok := sourceRaw.(string)
		source := httpapi.DeliverySource(sourceStr)
		if !ok || !source.Valid() || out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery {
			return out, nil, nil, false
		}
		out.DeliverySource = &source
	}
	if out.HandoverMethod != nil && *out.HandoverMethod == httpapi.HandoverMethodDelivery && out.DeliveryDestination == nil {
		return out, nil, nil, false
	}
	if out.OnTheWayRequest != nil && (out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery ||
		out.DeliverySource == nil || *out.DeliverySource != httpapi.DeliverySourceBthwani) {
		return out, nil, nil, false
	}
	if raw, found := fields["riskConfirmed"]; found {
		confirmed, ok := raw.(bool)
		if !ok || (confirmed && fields["paymentMode"] != "cash" && fields["paymentMode"] != "mixed") {
			return out, nil, nil, false
		}
		out.RiskConfirmed = &confirmed
	}
	if raw, found := fields["paymentMode"]; found {
		value, ok := raw.(string)
		mode := httpapi.CreateOrderInputPaymentMode(value)
		pickupCash := (mode == httpapi.CreateOrderInputPaymentModeCash || mode == httpapi.CreateOrderInputPaymentModeMixed) &&
			out.HandoverMethod != nil && *out.HandoverMethod == httpapi.HandoverMethodPickup && out.DeliverySource == nil
		if !ok || !mode.Valid() || (!pickupCash && (mode == httpapi.CreateOrderInputPaymentModeCash || mode == httpapi.CreateOrderInputPaymentModeMixed) &&
			(out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery ||
				out.DeliverySource == nil || *out.DeliverySource != httpapi.DeliverySourceBthwani)) {
			return out, nil, nil, false
		}
		out.PaymentMode = &mode
	}

	if raw, found := fields["walletMinor"]; found {
		amount, valid := httpapi.ParseStrictInt64(raw, 1, 9007199254740991)
		if !valid || out.PaymentMode == nil || *out.PaymentMode != httpapi.CreateOrderInputPaymentModeMixed {
			return out, nil, nil, false
		}
		out.WalletMinor = &amount
	} else if out.PaymentMode != nil && *out.PaymentMode == httpapi.CreateOrderInputPaymentModeMixed {
		return out, nil, nil, false
	}

	if raw, found := fields["pickupSelection"]; found {
		choice, ok := raw.(map[string]any)
		if !ok || len(choice) != 2 || out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodPickup {
			return out, nil, nil, false
		}
		key, _ := choice["branchId"].(string)
		branch, validBranch := httpapi.ParseNonNilUUID(key)
		revision, _ := choice["revision"].(string)
		if _, valid := httpapi.ParseStrictInt64(json.Number(revision), 1, 9223372036854775807); !validBranch || !valid {
			return out, nil, nil, false
		}
		out.PickupSelection = &httpapi.PickupSelection{BranchId: branch, Revision: revision}
	}
	if raw, found := fields["centralPickup"]; found {
		central, valid := parseCentralPickup(raw)
		if !valid || out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodPickup || out.PickupSelection != nil {
			return out, nil, nil, false
		}
		out.CentralPickup = &central
	}

	if couponRaw, hasCoupon := fields["couponCode"]; hasCoupon {
		rawCode, okC := couponRaw.(string)
		norm := strings.ToUpper(strings.TrimSpace(rawCode))
		if !okC || !validCouponCodeSyntax(norm) || out.AutomaticDiscountReview != nil {
			return out, nil, nil, false
		}
		out.CouponCode = &norm
	}

	items := make([]httpapi.OrderItemInput, 0, len(rawItems))
	itemIDs := make([]int64, 0, len(rawItems))
	quantities := make([]int32, 0, len(rawItems))
	seen := make(map[int64]struct{}, len(rawItems))

	for _, entry := range rawItems {
		obj, ok := entry.(map[string]any)
		rawMeasurement, measured := obj["measuredQuantity"]
		fieldCount := 3
		if measured {
			fieldCount++
		}
		if _, present := obj["preparationNote"]; present {
			fieldCount++
		}
		if !ok || len(obj) != fieldCount {
			return out, nil, nil, false
		}
		e, ok := obj["expected"].(map[string]any)
		_, hasIdentity := e["catalogIdentityVersion"]
		if !ok || (len(e) != 4 && !(len(e) == 5 && hasIdentity)) {
			return out, nil, nil, false
		}
		title, _ := e["title"].(string)
		unit, _ := e["unit"].(string)
		currency, _ := e["currency"].(string)
		price, ok := httpapi.ParseStrictInt64(e["priceMinor"], 0, 9007199254740991)
		if !ok || !httpapi.ValidCurrencyCodeSyntax(currency) || title == "" || !httpapi.ValidTextField(title, 120) || unit == "" || !httpapi.ValidTextField(unit, 40) {
			return out, nil, nil, false
		}
		expected := httpapi.ExpectedOffer{Title: title, Unit: unit, Currency: currency, PriceMinor: price}
		if raw, present := e["catalogIdentityVersion"]; present {
			version, valid := raw.(string)
			if !valid || !validCatalogIdentityVersion(version) {
				return out, nil, nil, false
			}
			expected.CatalogIdentityVersion = &version
		}
		itemID, okID := httpapi.ParseStrictInt64(obj["itemId"], 1, 9007199254740991)
		qty, okQ := httpapi.ParseStrictInt32(obj["quantity"], 1, 10000)
		if !okID || !okQ {
			return out, nil, nil, false
		}
		var measurement *httpapi.MeasuredQuantity
		if measured {
			m, valid := httpapi.ParseMeasuredQuantity(rawMeasurement)
			if !valid || len(rawItems) != 1 || qty != 1 ||
				expected.Unit != fmt.Sprintf("%d %s", m.RequestedBase, m.BaseUnit) ||
				expected.PriceMinor != m.AmountMinor || expected.Currency != m.Currency {
				return out, nil, nil, false
			}
			measurement = &m
		}
		if _, dup := seen[itemID]; dup {
			return out, nil, nil, false
		}
		seen[itemID] = struct{}{}
		var preparation *httpapi.CheckoutPreparationNote
		if raw, present := obj["preparationNote"]; present {
			note, ok := raw.(map[string]any)
			if !ok || len(note) != 2 {
				return out, nil, nil, false
			}
			text, textOK := note["text"].(string)
			version, versionOK := note["identityVersion"].(string)
			if !textOK || text == "" || !httpapi.ValidTextField(text, 300) ||
				!versionOK || !httpapi.ValidProductReportVersion(version) {
				return out, nil, nil, false
			}
			preparation = &httpapi.CheckoutPreparationNote{Text: text, IdentityVersion: version}
		}
		items = append(items, httpapi.OrderItemInput{ItemId: itemID, Quantity: qty, Expected: expected, MeasuredQuantity: measurement, PreparationNote: preparation})
		itemIDs = append(itemIDs, itemID)
		quantities = append(quantities, qty)
	}

	if items[0].MeasuredQuantity != nil && (out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodPickup ||
		out.CouponCode != nil || out.DeliverySource != nil || out.DeliveryDestination != nil || out.SavedAddressId != nil ||
		out.RiskConfirmed != nil || out.PaymentMode != nil && *out.PaymentMode != httpapi.CreateOrderInputPaymentModeWallet ||
		(out.PickupSelection == nil) == (out.CentralPickup == nil)) {
		return out, nil, nil, false
	}
	if out.CentralPickup != nil && items[0].MeasuredQuantity == nil {
		return out, nil, nil, false
	}

	return httpapi.CreateOrderInput{
		AutomaticDiscountReview:     out.AutomaticDiscountReview,
		QuantityDiscountFingerprint: out.QuantityDiscountFingerprint,
		Gift:                        out.Gift,
		OnTheWayRequest:             out.OnTheWayRequest,
		DeliveryThresholdReview:     out.DeliveryThresholdReview,
		ExpectedTotalMinor:          out.ExpectedTotalMinor,
		StorePolicyRevisions:        out.StorePolicyRevisions,
		CampaignId:                  out.CampaignId,
		RequestId:                   reqID,
		DraftToken:                  out.DraftToken,
		SavedAddressId:              out.SavedAddressId,
		StoreId:                     storeID,
		Items:                       items,
		PaymentMode:                 out.PaymentMode,
		WalletMinor:                 out.WalletMinor,
		RiskConfirmed:               out.RiskConfirmed,
		HandoverMethod:              out.HandoverMethod,
		DeliverySource:              out.DeliverySource,
		DeliveryDestination:         out.DeliveryDestination,
		PickupSelection:             out.PickupSelection,
		CentralPickup:               out.CentralPickup,
		CouponCode:                  out.CouponCode,
	}, itemIDs, quantities, true
}

func parseCentralPickup(raw any) (httpapi.CentralPickup, bool) {
	fields, ok := raw.(map[string]any)
	if !ok || len(fields) != 3 {
		return httpapi.CentralPickup{}, false
	}
	name, n := fields["name"].(string)
	city, c := fields["city"].(string)
	address, a := fields["address"].(string)
	if !n || !c || !a || name == "" || city == "" || address == "" ||
		!httpapi.ValidTextField(name, 100) || !httpapi.ValidTextField(city, 80) || !httpapi.ValidTextField(address, 240) {
		return httpapi.CentralPickup{}, false
	}
	return httpapi.CentralPickup{Name: name, City: city, Address: address}, true
}

func decodeOrderCancel(body io.Reader) (int64, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, 4097))
	if err != nil || len(raw) > 4096 || !utf8.Valid(raw) {
		return 0, false
	}
	f, ok := httpapi.DecodeStringFields(bytes.NewReader(raw), 4096, "revision")
	if !ok {
		return 0, false
	}
	rev, err := strconv.ParseInt(f["revision"], 10, 64)
	if err != nil || rev < 1 || strconv.FormatInt(rev, 10) != f["revision"] {
		return 0, false
	}
	return rev, true
}

func decodeOrderTransition(body io.Reader) (httpapi.OrderTransitionInputAction, int64, bool) {
	return httpapi.DecodeRevisionAction[httpapi.OrderTransitionInputAction](body)
}
