package content

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strings"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	maxReelVideoBytes = 5 << 20
	maxReelBodyBytes  = 9_500_000
)

func validReelText(raw string, minLen, maxLen int) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	n := len([]rune(trimmed))
	if n < minLen || n > maxLen {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func validReelTargetType(v string) bool {
	return v == "store" || v == "product" || v == "offer"
}

func validReelStatus(v string) bool {
	switch v {
	case "draft", "pending_review", "published", "rejected", "taken_down":
		return true
	default:
		return false
	}
}

func validReelReviewAction(v string) bool {
	switch v {
	case "publish", "reject", "take_down", "update_placement":
		return true
	default:
		return false
	}
}

// mp4Boxes walks a bounded ISO BMFF box sequence. A malformed length rejects
// the whole sequence, including boxes whose declared size exceeds the input.
func mp4Boxes(data []byte, visit func(string, []byte)) bool {
	for len(data) > 0 {
		if len(data) < 8 {
			return false
		}
		size := uint64(binary.BigEndian.Uint32(data[:4]))
		header := uint64(8)
		if size == 1 {
			if len(data) < 16 {
				return false
			}
			size, header = binary.BigEndian.Uint64(data[8:16]), 16
		} else if size == 0 {
			size = uint64(len(data))
		}
		if size < header || size > uint64(len(data)) {
			return false
		}
		visit(string(data[4:8]), data[header:size])
		data = data[size:]
	}
	return true
}

func isValidMP4(data []byte) bool {
	if len(data) < 16 || len(data) > maxReelVideoBytes || string(data[4:8]) != "ftyp" {
		return false
	}
	var fileType, mediaData, videoTrack bool
	valid := true
	walk := func(data []byte, visit func(string, []byte)) {
		if !mp4Boxes(data, visit) {
			valid = false
		}
	}
	walk(data, func(kind string, body []byte) {
		switch kind {
		case "ftyp":
			fileType = len(body) >= 8 && len(body)%4 == 0
		case "mdat":
			mediaData = mediaData || len(body) > 0
		case "moov":
			walk(body, func(kind string, body []byte) {
				if kind != "trak" {
					return
				}
				walk(body, func(kind string, body []byte) {
					if kind != "mdia" {
						return
					}
					walk(body, func(kind string, body []byte) {
						if kind == "hdlr" && len(body) >= 12 && string(body[8:12]) == "vide" {
							videoTrack = true
						}
					})
				})
			})
		}
	})
	return valid && fileType && mediaData && videoTrack
}

func sha256Hex(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

func decodeReelMedia(videoB64 string, coverB64 *string) (video []byte, videoHash string, cover []byte, coverHash pgtype.Text, ok bool) {
	decoded, err := base64.StdEncoding.Strict().DecodeString(videoB64)
	if err != nil || !isValidMP4(decoded) {
		return nil, "", nil, pgtype.Text{}, false
	}
	video = decoded
	videoHash = sha256Hex(video)
	if coverB64 != nil && *coverB64 != "" {
		rawCover, errC := base64.StdEncoding.Strict().DecodeString(*coverB64)
		if errC != nil {
			return nil, "", nil, pgtype.Text{}, false
		}
		sanitized, okS := mediaimage.Sanitize(rawCover)
		if !okS {
			return nil, "", nil, pgtype.Text{}, false
		}
		cover = sanitized
		coverHash = pgtype.Text{String: sha256Hex(cover), Valid: true}
	}
	return video, videoHash, cover, coverHash, true
}

func writeReelJSON[T any](w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func writeReelMedia(w http.ResponseWriter, data []byte, err error, contentType, cacheControl string) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 {
		httpapi.WriteError(w, 404)
		return
	}
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", cacheControl)
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func (a Content) ListPublishedReels(w http.ResponseWriter, r *http.Request, params httpapi.ListPublishedReelsParams) {
	limit := int32(20)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 50 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	raw, err := a.queries.ListPublishedReels(r.Context(), limit)
	writeReelJSON[[]httpapi.PublicDiscoveryReel](w, raw, err)
}

func (a Content) GetPublishedReelVideo(w http.ResponseWriter, r *http.Request, id int64, digest string) {
	if !httpapi.ValidSafeID(id) || !bannerDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.GetPublishedReelMedia(r.Context(), queries.GetPublishedReelMediaParams{
		ReelID: id,
		Kind:   "video",
		Sha256: digest,
	})
	writeReelMedia(w, data, err, "video/mp4", "no-store")
}

func (a Content) GetPublishedReelCover(w http.ResponseWriter, r *http.Request, id int64, digest string) {
	if !httpapi.ValidSafeID(id) || !bannerDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.GetPublishedReelMedia(r.Context(), queries.GetPublishedReelMediaParams{
		ReelID: id,
		Kind:   "cover",
		Sha256: digest,
	})
	writeReelMedia(w, data, err, "image/png", "no-store")
}

func (a Content) ListOperatorReels(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorReelsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	limit := int32(50)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 100 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	var status pgtype.Text
	var before pgtype.Int8
	if params.Before != nil {
		if *params.Before < 1 || *params.Before > 9007199254740991 {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	if params.Status != nil {
		s := string(*params.Status)
		if !validReelStatus(s) {
			httpapi.WriteError(w, 400)
			return
		}
		status = pgtype.Text{String: s, Valid: true}
	}
	raw, err := a.queries.OperatorListReels(r.Context(), queries.OperatorListReelsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		Status:     status,
		LimitCount: limit,
		BeforeID:   before,
	})
	writeReelJSON[[]httpapi.ManagedDiscoveryReel](w, raw, err)
}

func (a Content) GetOperatorReelVideo(w http.ResponseWriter, r *http.Request, id int64, digest string) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !bannerDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorGetReelMedia(r.Context(), queries.OperatorGetReelMediaParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		ReelID:  id,
		Kind:    "video",
		Sha256:  digest,
	})
	writeReelMedia(w, data, err, "video/mp4", "private, no-store")
}

func (a Content) GetOperatorReelCover(w http.ResponseWriter, r *http.Request, id int64, digest string) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !bannerDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorGetReelMedia(r.Context(), queries.OperatorGetReelMediaParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		ReelID:  id,
		Kind:    "cover",
		Sha256:  digest,
	})
	writeReelMedia(w, data, err, "image/png", "private, no-store")
}

func parseOptionalTime(raw any) (pgtype.Timestamptz, bool) {
	if raw == nil {
		return pgtype.Timestamptz{}, true
	}
	s, ok := raw.(string)
	if !ok {
		return pgtype.Timestamptz{}, false
	}
	trimmed := strings.TrimSpace(s)
	if trimmed == "" {
		return pgtype.Timestamptz{}, true
	}
	t, err := time.Parse(time.RFC3339, trimmed)
	if err != nil {
		return pgtype.Timestamptz{}, false
	}
	return pgtype.Timestamptz{Time: t.UTC(), Valid: true}, true
}

func (a Content) CreateOperatorReel(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		maxReelBodyBytes,
		[]string{"requestId", "storeId", "targetType", "targetId", "title", "videoBase64", "rightsReference", "rightsConfirmed", "sortOrder", "publish"},
		[]string{"description", "coverBase64", "startsAt", "endsAt"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, okID := httpapi.ParseCanonicalUUID(fields["requestId"])
	storeID, okStore := httpapi.ParseStrictInt64(fields["storeId"], 1, 9_000_000_000_000_000)
	targetType, okTT := fields["targetType"].(string)
	targetID, okTID := httpapi.ParseStrictInt64(fields["targetId"], 1, 9_000_000_000_000_000)
	rawTitle, okTitle := fields["title"].(string)
	title, validTitle := validReelText(rawTitle, 2, 120)
	videoB64, okVid := fields["videoBase64"].(string)
	rawRights, okR := fields["rightsReference"].(string)
	rights, validRights := validReelText(rawRights, 2, 200)
	rightsConfirmed, okRC := fields["rightsConfirmed"].(bool)
	sortOrder, okSO := httpapi.ParseStrictInt32(fields["sortOrder"], 0, 10000)
	publish, okPub := fields["publish"].(bool)
	if !okID || !okStore || !okTT || !validReelTargetType(targetType) || !okTID ||
		!okTitle || !validTitle || !okVid || !okR || !validRights || !okRC || !rightsConfirmed || !okSO || !okPub {
		httpapi.WriteError(w, 400)
		return
	}
	var desc pgtype.Text
	if rawDesc, exists := fields["description"]; exists && rawDesc != nil {
		s, isStr := rawDesc.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okD := validReelText(s, 0, 500)
		if !okD {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			desc = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	var coverPtr *string
	if rawCover, exists := fields["coverBase64"]; exists && rawCover != nil {
		s, isStr := rawCover.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		coverPtr = &s
	}
	startsAt, okStart := parseOptionalTime(fields["startsAt"])
	endsAt, okEnd := parseOptionalTime(fields["endsAt"])
	if !okStart || !okEnd || (startsAt.Valid && endsAt.Valid && !endsAt.Time.After(startsAt.Time)) {
		httpapi.WriteError(w, 400)
		return
	}
	video, videoHash, cover, coverHash, okMedia := decodeReelMedia(videoB64, coverPtr)
	if !okMedia {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorCreateReel(r.Context(), queries.OperatorCreateReelParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:       pgtype.UUID{Bytes: reqID, Valid: true},
		StoreID:         storeID,
		TargetType:      targetType,
		TargetID:        targetID,
		Title:           title,
		Description:     desc,
		VideoData:       video,
		VideoSha256:     videoHash,
		CoverImage:      cover,
		CoverSha256:     coverHash,
		RightsReference: rights,
		RightsConfirmed: true,
		SortOrder:       sortOrder,
		StartsAt:        startsAt,
		EndsAt:          endsAt,
		Publish:         publish,
	})
	writeReelJSON[httpapi.ManagedDiscoveryReel](w, raw, err)
}

func (a Content) ReviewOperatorReel(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		2048,
		[]string{"expectedRevision", "action"},
		[]string{"note", "sortOrder", "startsAt", "endsAt"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rev, okRev := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 2_000_000_000)
	action, okAct := fields["action"].(string)
	if !okRev || !okAct || !validReelReviewAction(action) {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := fields["note"]; exists && rawNote != nil {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okN := validReelText(s, 0, 500)
		if !okN {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			note = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	if action == "reject" && !note.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	var sortOrder pgtype.Int4
	if rawSO, exists := fields["sortOrder"]; exists && rawSO != nil {
		so, okSO := httpapi.ParseStrictInt32(rawSO, 0, 10000)
		if !okSO {
			httpapi.WriteError(w, 400)
			return
		}
		sortOrder = pgtype.Int4{Int32: so, Valid: true}
	}
	startsAt, okStart := parseOptionalTime(fields["startsAt"])
	endsAt, okEnd := parseOptionalTime(fields["endsAt"])
	if !okStart || !okEnd {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorReviewReel(r.Context(), queries.OperatorReviewReelParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ReelID:           id,
		ExpectedRevision: rev,
		Action:           action,
		Note:             note,
		SortOrder:        sortOrder,
		StartsAt:         startsAt,
		EndsAt:           endsAt,
	})
	writeReelJSON[httpapi.ManagedDiscoveryReel](w, raw, err)
}

func (a Content) ListStoreReels(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantListStoreReels(r.Context(), queries.MerchantListStoreReelsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		StoreID: id,
	})
	writeReelJSON[[]httpapi.ManagedDiscoveryReel](w, raw, err)
}

func (a Content) SubmitStoreReel(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		maxReelBodyBytes,
		[]string{"requestId", "targetType", "targetId", "title", "videoBase64", "rightsReference", "rightsConfirmed"},
		[]string{"description", "coverBase64"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, okID := httpapi.ParseCanonicalUUID(fields["requestId"])
	targetType, okTT := fields["targetType"].(string)
	targetID, okTID := httpapi.ParseStrictInt64(fields["targetId"], 1, 9_000_000_000_000_000)
	rawTitle, okTitle := fields["title"].(string)
	title, validTitle := validReelText(rawTitle, 2, 120)
	videoB64, okVid := fields["videoBase64"].(string)
	rawRights, okR := fields["rightsReference"].(string)
	rights, validRights := validReelText(rawRights, 2, 200)
	rightsConfirmed, okRC := fields["rightsConfirmed"].(bool)
	if !okID || !okTT || !validReelTargetType(targetType) || !okTID ||
		(targetType == "store" && targetID != id) ||
		!okTitle || !validTitle || !okVid || !okR || !validRights || !okRC || !rightsConfirmed {
		httpapi.WriteError(w, 400)
		return
	}
	var desc pgtype.Text
	if rawDesc, exists := fields["description"]; exists && rawDesc != nil {
		s, isStr := rawDesc.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okD := validReelText(s, 0, 500)
		if !okD {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			desc = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	var coverPtr *string
	if rawCover, exists := fields["coverBase64"]; exists && rawCover != nil {
		s, isStr := rawCover.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		coverPtr = &s
	}
	video, videoHash, cover, coverHash, okMedia := decodeReelMedia(videoB64, coverPtr)
	if !okMedia {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantSubmitStoreReel(r.Context(), queries.MerchantSubmitStoreReelParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		StoreID:         id,
		RequestID:       pgtype.UUID{Bytes: reqID, Valid: true},
		TargetType:      targetType,
		TargetID:        targetID,
		Title:           title,
		Description:     desc,
		VideoData:       video,
		VideoSha256:     videoHash,
		CoverImage:      cover,
		CoverSha256:     coverHash,
		RightsReference: rights,
		RightsConfirmed: true,
	})
	writeReelJSON[httpapi.ManagedDiscoveryReel](w, raw, err)
}
