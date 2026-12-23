package catalog

import (
	"archive/zip"
	"bytes"
	"encoding/base64"
	"encoding/xml"
	"io"
	"net/http"
	"path"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"github.com/xuri/excelize/v2"
)

const workbookBytes = 1 << 20
const workbookExpanded = 8 << 20

var workbookSlots = make(chan struct{}, 4)
var workbookSheetPath = regexp.MustCompile(`^xl/worksheets/sheet[1-9][0-9]{0,2}\.xml$`)
var workbookSheetTarget = regexp.MustCompile(`^(worksheets/sheet[1-9][0-9]{0,2}\.xml|/xl/worksheets/sheet[1-9][0-9]{0,2}\.xml)$`)
var workbookCell = regexp.MustCompile(`^([A-Z]{1,2})([1-9][0-9]{0,2})$`)

type workbookPreview struct {
	Sheets []string   `json:"sheets"`
	Sheet  string     `json:"sheet"`
	Rows   [][]string `json:"rows"`
}

func workbookCoordinates(s string) (int, int, bool) {
	m := workbookCell.FindStringSubmatch(s)
	if m == nil {
		return 0, 0, false
	}
	col := 0
	for _, c := range m[1] {
		col = col*26 + int(c-'A'+1)
	}
	row, err := strconv.Atoi(m[2])
	return col, row, err == nil && col <= 32 && row <= 101
}

// Inspect every archive member before handing it to the workbook reader.
// The actual decompressed length is checked as well as the ZIP metadata.
func inspectWorkbook(data []byte) bool {
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil || len(z.File) > 256 {
		return false
	}
	seen := map[string]bool{}
	total := int64(0)
	sharedCount, maxSharedIndex := 0, -1
	for _, f := range z.File {
		name := f.Name
		lower := strings.ToLower(name)
		if name == "" || path.Clean(name) != strings.TrimSuffix(name, "/") || strings.HasPrefix(name, "/") ||
			strings.Contains(name, "\\") || seen[lower] || f.Flags&1 != 0 || strings.Contains(lower, "vbaproject") ||
			strings.Contains(lower, "externallinks/") || strings.Contains(lower, "activex/") ||
			f.UncompressedSize64 > workbookExpanded {
			return false
		}
		seen[lower] = true
		if !strings.HasSuffix(name, "/") && !strings.HasSuffix(lower, ".xml") && !strings.HasSuffix(lower, ".rels") {
			return false
		}
		r, e := f.Open()
		if e != nil {
			return false
		}
		b, e := io.ReadAll(io.LimitReader(r, int64(workbookExpanded)-total+1))
		r.Close()
		total += int64(len(b))
		if e != nil || total > workbookExpanded {
			return false
		}
		if !strings.HasSuffix(lower, ".xml") && !strings.HasSuffix(lower, ".rels") {
			continue
		}
		if bytes.Contains(bytes.ToLower(b), []byte("<!doctype")) || bytes.Contains(bytes.ToLower(b), []byte("macroenabled")) {
			return false
		}
		dec := xml.NewDecoder(bytes.NewReader(b))
		worksheet := false
		root := false
		currentRow, lastRow, lastCol := 0, 0, 0
		cellOpen, sharedCell, inSharedValue, sharedValueSeen := false, false, false, false
		sharedValue := ""
		for {
			token, e := dec.Token()
			if e == io.EOF {
				break
			}
			if e != nil {
				return false
			}
			switch t := token.(type) {
			case xml.CharData:
				if inSharedValue {
					if len(sharedValue)+len(t) > 10 {
						return false
					}
					sharedValue += string(t)
				}
			case xml.EndElement:
				if worksheet && t.Name.Local == "v" && inSharedValue {
					n, e := strconv.Atoi(sharedValue)
					if e != nil || n < 0 || n > 100000 || strings.Trim(sharedValue, "0123456789") != "" {
						return false
					}
					if n > maxSharedIndex {
						maxSharedIndex = n
					}
					inSharedValue = false
					sharedValueSeen = true
				}
				if worksheet && t.Name.Local == "c" {
					if !cellOpen || sharedCell && !sharedValueSeen {
						return false
					}
					cellOpen, sharedCell, sharedValueSeen = false, false, false
				}
			}
			start, ok := token.(xml.StartElement)
			if !ok {
				continue
			}
			if inSharedValue {
				return false
			}
			if !root {
				worksheet = start.Name.Local == "worksheet"
				root = true
				if worksheet != workbookSheetPath.MatchString(name) {
					return false
				}
				if worksheet && start.Name.Space != "http://schemas.openxmlformats.org/spreadsheetml/2006/main" {
					return false
				}
			}
			if name == "xl/sharedStrings.xml" && start.Name.Local == "si" {
				sharedCount++
				if sharedCount > 100000 {
					return false
				}
			}
			if worksheet && start.Name.Local == "v" && sharedCell {
				if !cellOpen || sharedValueSeen {
					return false
				}
				inSharedValue = true
				sharedValue = ""
			}
			if !worksheet && start.Name.Local == "sheetData" {
				return false
			}
			if start.Name.Local == "Relationship" {
				var typ, target string
				for _, a := range start.Attr {
					switch a.Name.Local {
					case "Type":
						typ = a.Value
					case "Target":
						target = a.Value
					}
				}
				if strings.HasSuffix(typ, "/worksheet") && !workbookSheetTarget.MatchString(target) {
					return false
				}
			}
			if worksheet && start.Name.Local == "f" {
				return false
			}
			var ref string
			hasRef := false
			for _, a := range start.Attr {
				if strings.EqualFold(a.Name.Local, "TargetMode") && strings.EqualFold(a.Value, "External") {
					return false
				}
				if worksheet && (start.Name.Local == "row" || start.Name.Local == "c") && a.Name.Local == "r" {
					if hasRef || a.Name.Space != "" {
						return false
					}
					hasRef = true
					ref = a.Value
				}
			}
			if worksheet && start.Name.Local == "row" {
				n, e := strconv.Atoi(ref)
				if e != nil || n <= lastRow || n > 101 {
					return false
				}
				currentRow, lastRow, lastCol = n, n, 0
			}
			if worksheet && start.Name.Local == "c" {
				if cellOpen {
					return false
				}
				cellOpen = true
				hasType := false
				for _, a := range start.Attr {
					if a.Name.Local == "t" {
						if hasType || a.Name.Space != "" {
							return false
						}
						hasType = true
						sharedCell = a.Value == "s"
					}
				}
				col, row, valid := workbookCoordinates(ref)
				if !valid || row != currentRow || col <= lastCol {
					return false
				}
				lastCol = col
			}
		}
	}
	return maxSharedIndex < sharedCount && seen["[content_types].xml"] && seen["xl/workbook.xml"]
}

func readWorkbook(data []byte, sheet string) (workbookPreview, bool) {
	empty := workbookPreview{}
	if len(data) == 0 || len(data) > workbookBytes || !inspectWorkbook(data) {
		return empty, false
	}
	f, err := excelize.OpenReader(bytes.NewReader(data), excelize.Options{UnzipSizeLimit: workbookExpanded, UnzipXMLSizeLimit: workbookExpanded, RawCellValue: true})
	if err != nil {
		return empty, false
	}
	defer f.Close()
	names := f.GetSheetList()
	if len(names) == 0 || len(names) > 20 {
		return empty, false
	}
	out := workbookPreview{Sheets: []string{}, Rows: [][]string{}}
	for _, name := range names {
		visible, e := f.GetSheetVisible(name)
		if e != nil || !utf8.ValidString(name) || len([]rune(name)) > 31 {
			return empty, false
		}
		if visible {
			out.Sheets = append(out.Sheets, name)
		}
	}
	if len(out.Sheets) == 0 {
		return empty, false
	}
	if sheet == "" && len(out.Sheets) == 1 {
		sheet = out.Sheets[0]
	}
	if sheet == "" {
		return out, true
	}
	found := false
	for _, name := range out.Sheets {
		if name == sheet {
			found = true
		}
	}
	if !found {
		return empty, false
	}
	out.Sheet = sheet
	rows, err := f.GetRows(sheet, excelize.Options{RawCellValue: true})
	if err != nil || len(rows) > 101 {
		return empty, false
	}
	for _, row := range rows {
		if len(row) > 32 {
			return empty, false
		}
		for _, cell := range row {
			if !utf8.ValidString(cell) || len([]rune(cell)) > 512 {
				return empty, false
			}
		}
		out.Rows = append(out.Rows, row)
	}
	if len(out.Rows) < 2 {
		return empty, false
	}
	return out, true
}

func (a Catalog) PreviewStoreCatalogueWorkbook(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	owned, err := a.ownsStore(r.Context(), subject, id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	select {
	case workbookSlots <- struct{}{}:
		defer func() { <-workbookSlots }()
	default:
		httpapi.WriteError(w, 503)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1400000, "data", "sheet")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	encoded, ok := fields["data"].(string)
	if !ok || len(encoded) > base64.StdEncoding.EncodedLen(workbookBytes) {
		httpapi.WriteError(w, 400)
		return
	}
	sheet, ok := fields["sheet"].(string)
	if !ok || len([]rune(sheet)) > 31 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	preview, ok := readWorkbook(data, sheet)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, preview)
}
