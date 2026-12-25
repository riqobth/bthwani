package httpapi

import (
	"math/big"
	"strconv"
)

// A measured request is expressed in integer base units. The order line is one
// priced lot; its physical demand is always taken from this reviewed snapshot.
func measuredUnit(kind string) string {
	switch kind {
	case "mass":
		return "غ"
	case "volume":
		return "مل"
	case "length":
		return "مم"
	default:
		return ""
	}
}

func measuredAmount(rate int64, base int32) (int64, bool) {
	if rate < 0 || rate > 9007199254740991 || base < 1 {
		return 0, false
	}
	n := new(big.Int).Mul(big.NewInt(rate), big.NewInt(int64(base)))
	quotient, remainder := new(big.Int), new(big.Int)
	quotient.QuoRem(n, big.NewInt(1000), remainder)
	if remainder.Sign() != 0 || !quotient.IsInt64() || quotient.Int64() > 9007199254740991 {
		return 0, false
	}
	return quotient.Int64(), true
}

func ParseMeasuredQuantity(value any) (MeasuredQuantity, bool) {
	var result MeasuredQuantity
	fields, ok := value.(map[string]any)
	if !ok || len(fields) != 8 {
		return result, false
	}
	kind, kindOK := fields["kind"].(string)
	unit, unitOK := fields["baseUnit"].(string)
	base, baseOK := ParseStrictInt32(fields["requestedBase"], 1, 2147483647)
	basis, basisOK := ParseStrictInt32(fields["basisBase"], 1000, 1000)
	rate, rateOK := ParseStrictInt64(fields["rateMinor"], 0, 9007199254740991)
	currency, currencyOK := fields["currency"].(string)
	revision, revisionOK := fields["offerRevision"].(string)
	rev, err := strconv.ParseInt(revision, 10, 64)
	amount, amountOK := ParseStrictInt64(fields["amountMinor"], 0, 9007199254740991)
	expected, exact := measuredAmount(rate, base)
	if !kindOK || !unitOK || measuredUnit(kind) == "" || unit != measuredUnit(kind) ||
		!baseOK || !basisOK || basis != 1000 || !rateOK || !currencyOK || !ValidCurrencyCodeSyntax(currency) ||
		!revisionOK || err != nil || rev < 1 || strconv.FormatInt(rev, 10) != revision ||
		!amountOK || !exact || expected != amount {
		return result, false
	}
	return MeasuredQuantity{
		Kind: MeasurementKind(kind), BaseUnit: unit, RequestedBase: base, BasisBase: basis,
		RateMinor: rate, Currency: currency, OfferRevision: revision, AmountMinor: amount,
	}, true
}
