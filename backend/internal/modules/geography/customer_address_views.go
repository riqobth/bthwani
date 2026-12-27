package geography

import (
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	geographyqueries "github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func customerAddress(v geographyqueries.GetCustomerAddressRow) httpapi.CustomerAddress {
	return httpapi.CustomerAddress{
		Id:                v.ID,
		Label:             v.Label,
		ServiceAreaId:     v.ServiceAreaID,
		CityId:            v.CityID,
		CountryCode:       v.CountryCode,
		CityName:          v.CityName,
		ServiceAreaName:   v.ServiceAreaName,
		ServiceAreaActive: v.ServiceAreaActive.Valid && v.ServiceAreaActive.Bool,
		Address:           v.Address,
		RecipientName:     v.RecipientName,
		IsDefault:         v.IsDefault,
		Revision:          strconv.FormatInt(v.Revision, 10),
		Latitude:          addressCoordinate(v.Latitude),
		Longitude:         addressCoordinate(v.Longitude),
	}
}

func addressCoordinate(v pgtype.Float8) *float64 {
	if !v.Valid {
		return nil
	}
	return &v.Float64
}
