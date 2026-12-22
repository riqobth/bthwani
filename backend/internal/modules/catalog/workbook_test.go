package catalog

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/xuri/excelize/v2"
)

func workbookFixture(t *testing.T, formula bool) []byte {
	t.Helper()
	f := excelize.NewFile()
	defer f.Close()
	for cell, value := range map[string]string{"A1": "title", "B1": "gtin", "A2": "Bread", "B2": "00000000000017"} {
		if err := f.SetCellStr("Sheet1", cell, value); err != nil {
			t.Fatal(err)
		}
	}
	if formula {
		if err := f.SetCellFormula("Sheet1", "A3", "1+1"); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := f.NewSheet("Second"); err != nil {
		t.Fatal(err)
	}
	b, err := f.WriteToBuffer()
	if err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func changeWorkbookMember(t *testing.T, data []byte, name string, change func(string) string) []byte {
	t.Helper()
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	w := zip.NewWriter(&out)
	for _, f := range z.File {
		r, err := f.Open()
		if err != nil {
			t.Fatal(err)
		}
		b, err := io.ReadAll(r)
		r.Close()
		if err != nil {
			t.Fatal(err)
		}
		if f.Name == name {
			b = []byte(change(string(b)))
		}
		entry, err := w.Create(f.Name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = entry.Write(b); err != nil {
			t.Fatal(err)
		}
	}
	if err = w.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

func TestWorkbookPreview(t *testing.T) {
	data := workbookFixture(t, false)
	p, ok := readWorkbook(data, "")
	if !ok || len(p.Sheets) != 2 || p.Sheet != "" || len(p.Rows) != 0 {
		t.Fatalf("sheet selection: %+v %v", p, ok)
	}
	p, ok = readWorkbook(data, "Sheet1")
	if !ok || len(p.Rows) != 2 || p.Rows[1][1] != "00000000000017" {
		t.Fatalf("preview: %+v %v", p, ok)
	}
	if _, ok = readWorkbook(data, "unknown"); ok {
		t.Fatal("unknown sheet accepted")
	}
	if _, ok = readWorkbook(workbookFixture(t, true), "Sheet1"); ok {
		t.Fatal("formula accepted")
	}
	for _, change := range []func(string) string{
		func(s string) string { return strings.Replace(s, `r="A2"`, `r="A999999"`, 1) },
		func(s string) string { return strings.Replace(s, `r="A2"`, `r="XFD2"`, 1) },
		func(s string) string { return strings.Replace(s, `r="A2"`, `r="A1"`, 1) },
		func(s string) string { return strings.Replace(s, `<worksheet`, `<!DOCTYPE worksheet><worksheet`, 1) },
	} {
		bad := changeWorkbookMember(t, data, "xl/worksheets/sheet1.xml", change)
		if _, ok = readWorkbook(bad, "Sheet1"); ok {
			t.Fatal("invalid worksheet accepted")
		}
	}
	bad := changeWorkbookMember(t, data, "xl/_rels/workbook.xml.rels", func(s string) string {
		return strings.Replace(s, "<Relationship ", "<Relationship TargetMode=\"External\" ", 1)
	})
	if _, ok = readWorkbook(bad, "Sheet1"); ok {
		t.Fatal("external relationship accepted")
	}
	for _, change := range []func(string) string{
		func(s string) string { return strings.ReplaceAll(s, "worksheet", "foo") },
		func(s string) string { return strings.Replace(s, `r="2"`, `r="2" xmlns:x="urn:x" x:r="1048576"`, 1) },
	} {
		bad := changeWorkbookMember(t, data, "xl/worksheets/sheet1.xml", change)
		if _, ok = readWorkbook(bad, "Sheet1"); ok {
			t.Fatal("ambiguous worksheet accepted")
		}
	}
	bad = changeWorkbookMember(t, data, "xl/worksheets/sheet1.xml", func(s string) string {
		return strings.Replace(s, `<v>0</v>`, `<v>99999</v>`, 1)
	})
	if _, ok = readWorkbook(bad, "Sheet1"); ok {
		t.Fatal("invalid shared string index accepted")
	}
	bad = changeWorkbookMember(t, data, "xl/_rels/workbook.xml.rels", func(s string) string {
		return strings.Replace(s, "worksheets/sheet1.xml", "../other.xml", 1)
	})
	if _, ok = readWorkbook(bad, "Sheet1"); ok {
		t.Fatal("nonstandard worksheet target accepted")
	}
	hidden := excelize.NewFile()
	if _, err := hidden.NewSheet("Hidden"); err != nil {
		t.Fatal(err)
	}
	if err := hidden.SetSheetVisible("Hidden", false); err != nil {
		t.Fatal(err)
	}
	if err := hidden.SetCellStr("Sheet1", "A1", "title"); err != nil {
		t.Fatal(err)
	}
	if err := hidden.SetCellStr("Sheet1", "A2", "Bread"); err != nil {
		t.Fatal(err)
	}
	hb, err := hidden.WriteToBuffer()
	hidden.Close()
	if err != nil {
		t.Fatal(err)
	}
	if _, ok = readWorkbook(hb.Bytes(), "Hidden"); ok {
		t.Fatal("hidden sheet accepted")
	}
	if _, ok = readWorkbook(bytes.Repeat([]byte{0}, workbookBytes+1), ""); ok {
		t.Fatal("oversize accepted")
	}
	formatted := excelize.NewFile()
	if err := formatted.SetCellStr("Sheet1", "A1", "priceMinor"); err != nil {
		t.Fatal(err)
	}
	if err := formatted.SetCellFloat("Sheet1", "A2", 12.4, -1, 64); err != nil {
		t.Fatal(err)
	}
	style, err := formatted.NewStyle(&excelize.Style{NumFmt: 1})
	if err != nil {
		t.Fatal(err)
	}
	if err = formatted.SetCellStyle("Sheet1", "A2", "A2", style); err != nil {
		t.Fatal(err)
	}
	fb, err := formatted.WriteToBuffer()
	formatted.Close()
	if err != nil {
		t.Fatal(err)
	}
	p, ok = readWorkbook(fb.Bytes(), "Sheet1")
	if !ok || p.Rows[1][0] != "12.4" {
		t.Fatalf("numeric value rounded: %+v", p)
	}

}

type unreadWorkbookBody struct{ t *testing.T }

func (r unreadWorkbookBody) Read([]byte) (int, error) {
	r.t.Fatal("unauthorized body read")
	return 0, io.EOF
}
func (r unreadWorkbookBody) Close() error { return nil }
func TestWorkbookAuthorizationBeforeRead(t *testing.T) {
	subject := uuid.New()
	a := Catalog{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true },
		ownsStore: func(_ context.Context, id uuid.UUID, store int64) (bool, error) {
			if id != subject || store != 7 {
				t.Fatal("wrong authority")
			}
			return false, nil
		}}
	r := httptest.NewRequest("POST", "/", nil)
	r.Body = unreadWorkbookBody{t}
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	a.PreviewStoreCatalogueWorkbook(w, r, 7)
	if w.Code != 404 {
		t.Fatalf("status %d", w.Code)
	}
}
func TestWorkbookMalformedRequest(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true },
		ownsStore: func(context.Context, uuid.UUID, int64) (bool, error) { return true, nil }}
	for _, body := range []string{`{"data":"!","sheet":""}`, `{"data":"","sheet":"","extra":1}`, `{"data":"YQ==","sheet":""}`} {
		r := httptest.NewRequest("POST", "/", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.PreviewStoreCatalogueWorkbook(w, r, 1)
		if w.Code != 400 {
			t.Fatalf("%s: %d", body, w.Code)
		}
	}
	data := workbookFixture(t, false)
	body, _ := json.Marshal(map[string]string{"data": base64.StdEncoding.EncodeToString(data), "sheet": "Sheet1"})
	r := httptest.NewRequest("POST", "/", bytes.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	a.PreviewStoreCatalogueWorkbook(w, r, 1)
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("preview: %d", w.Code)
	}
	var preview workbookPreview
	if err := json.Unmarshal(w.Body.Bytes(), &preview); err != nil || preview.Sheet != "Sheet1" {
		t.Fatal("invalid response")
	}
}
