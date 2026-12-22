// Run from backend with go run ../tests/journeys/catalogue/fixtures/generate-workbook.go.
package main

import (
	"github.com/xuri/excelize/v2"
	"log"
	"os"
)

func main() {
	f := excelize.NewFile()
	defer f.Close()
	if err := f.SetSheetName("Sheet1", "Archive"); err != nil {
		log.Fatal(err)
	}
	if _, err := f.NewSheet("Offers"); err != nil {
		log.Fatal(err)
	}
	rows := [][]string{
		{"title", "unit", "priceMinor", "currency", "stockQty", "available", "gtin"},
		{"أرز", "كيس", "150", "YER", "6", "true", "00000000000031"},
		{"سكر", "كيس", "250", "YER", "5", "true", "00000000000048"},
	}
	for i, row := range rows {
		for j, v := range row {
			cell, err := excelize.CoordinatesToCellName(j+1, i+1)
			if err != nil {
				log.Fatal(err)
			}
			if err = f.SetCellStr("Offers", cell, v); err != nil {
				log.Fatal(err)
			}
		}
	}
	if err := f.SaveAs("../tests/journeys/catalogue/fixtures/offers.xlsx"); err != nil {
		log.Fatal(err)
	}
	if _, err := os.Stat("../tests/journeys/catalogue/fixtures/offers.xlsx"); err != nil {
		log.Fatal(err)
	}
}
