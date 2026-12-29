package catalog

import (
	"bytes"
	"testing"

	"github.com/xuri/excelize/v2"
)

func TestWorkbookPreviewLimitsAndFormulaRejection(t *testing.T) {
	file := excelize.NewFile()
	defer file.Close()
	for cell, value := range map[string]string{"A1": "title", "B1": "unit", "A2": "Coffee", "B2": "unit"} {
		if err := file.SetCellStr("Sheet1", cell, value); err != nil {
			t.Fatal(err)
		}
	}
	read := func() []byte {
		buffer, err := file.WriteToBuffer()
		if err != nil {
			t.Fatal(err)
		}
		return bytes.Clone(buffer.Bytes())
	}
	data := read()
	preview, ok := readWorkbook(data, "")
	if !ok || preview.Sheet != "Sheet1" || len(preview.Rows) != 2 || preview.Rows[1][0] != "Coffee" {
		t.Fatalf("preview: %+v %v", preview, ok)
	}
	if _, ok = readWorkbook(data, "missing"); ok {
		t.Fatal("unknown sheet accepted")
	}
	if _, ok = readWorkbook(make([]byte, workbookBytes+1), ""); ok {
		t.Fatal("oversized workbook accepted")
	}
	if err := file.SetCellFormula("Sheet1", "A2", "1+1"); err != nil {
		t.Fatal(err)
	}
	if _, ok = readWorkbook(read(), ""); ok {
		t.Fatal("formula accepted")
	}
}
