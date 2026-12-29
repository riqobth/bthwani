package mediavideo

import (
	"bytes"
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestSanitizeRejectsInvalidInput(t *testing.T) {
	t.Setenv("BTHWANI_FFMPEG", filepath.Join(t.TempDir(), "missing"))
	if _, err := Sanitize(context.Background(), []byte("not video"), 1024); !errors.Is(err, ErrInvalid) {
		t.Fatal("accepted invalid video")
	}
	input, err := os.ReadFile("../../modules/content/testdata/synthetic-video.mp4")
	if err != nil {
		t.Fatal(err)
	}
	for _, limit := range []int{0, len(input) - 1} {
		if _, err := Sanitize(context.Background(), input, limit); !errors.Is(err, ErrInvalid) {
			t.Fatalf("expected invalid video for limit %d, got %v", limit, err)
		}
	}
	if _, err := Sanitize(context.Background(), input, 1<<20); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("expected unavailable tool, got %v", err)
	}
	videoSlots <- struct{}{}
	videoSlots <- struct{}{}
	defer func() { <-videoSlots; <-videoSlots }()
	if _, err := Sanitize(context.Background(), input, 1<<20); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("expected unavailable capacity, got %v", err)
	}
}

func TestSanitizeVideo(t *testing.T) {
	ffmpeg, _, err := videoTools()
	if err != nil {
		if os.Getenv("BTHWANI_REQUIRE_FFMPEG") == "1" {
			t.Fatal("FFmpeg and ffprobe are required")
		}
		t.Skip("FFmpeg and ffprobe are not installed")
	}
	fixture := "../../modules/content/testdata/synthetic-video.mp4"
	// This marker is deliberately placed in both container metadata and
	// H.264 SEI, which a stream copy would retain.
	tagged := filepath.Join(t.TempDir(), "tagged.mp4")
	cmd := exec.Command(ffmpeg, "-v", "error", "-y", "-i", fixture, "-c", "copy",
		"-metadata", "title=PRIVATE_CONTAINER_MARKER",
		"-bsf:v", "h264_metadata=sei_user_data=0123456789abcdef0123456789abcdef+PRIVATE_SEI_MARKER", tagged)
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
	input, err := os.ReadFile(tagged)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Contains(input, []byte("PRIVATE_SEI_MARKER")) {
		t.Fatal("fixture lacks SEI marker")
	}
	first, err := Sanitize(context.Background(), input, 1<<20)
	if err != nil {
		t.Fatal(err)
	}
	second, err := Sanitize(context.Background(), input, 1<<20)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(first, second) {
		t.Fatal("replay produced different bytes")
	}
	if !ValidMP4(first, 1<<20) || bytes.Contains(first, []byte("PRIVATE_CONTAINER_MARKER")) ||
		bytes.Contains(first, []byte("PRIVATE_SEI_MARKER")) {
		t.Fatal("output is invalid or retains metadata")
	}
	if _, err := Sanitize(context.Background(), input[:len(input)/2], 1<<20); err == nil {
		t.Fatal("accepted truncated input")
	}
	// Retain the container boxes while corrupting the encoded video payload.
	corrupt := append([]byte(nil), input...)
	mdat := bytes.Index(corrupt, []byte("mdat"))
	if mdat < 0 || mdat+36 > len(corrupt) {
		t.Fatal("fixture lacks media payload")
	}
	clear(corrupt[mdat+4 : mdat+36])
	if !ValidMP4(corrupt, 1<<20) {
		t.Fatal("corruption damaged the container")
	}
	if _, err := Sanitize(context.Background(), corrupt, 1<<20); !errors.Is(err, ErrInvalid) {
		t.Fatalf("expected invalid video, got %v", err)
	}
	if _, err := Sanitize(context.Background(), input, len(input)); err == nil && len(first) > len(input) {
		t.Fatal("accepted oversized output")
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := Sanitize(ctx, input, 1<<20); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("expected canceled processing to be unavailable, got %v", err)
	}
}

func TestSanitizeFragmentedVideo(t *testing.T) {
	if _, _, err := videoTools(); err != nil {
		if os.Getenv("BTHWANI_REQUIRE_FFMPEG") == "1" {
			t.Fatal("FFmpeg and ffprobe are required")
		}
		t.Skip("FFmpeg and ffprobe are not installed")
	}
	input, err := os.ReadFile("testdata/synthetic-fragmented.mp4")
	if err != nil {
		t.Fatal(err)
	}
	marker := []byte("BTHWANI_SYNTHETIC_PRIVATE_LOCATION_12345")
	if !bytes.Contains(input, marker) {
		t.Fatal("fragmented fixture lacks private metadata")
	}
	clean, err := Sanitize(context.Background(), input, 1<<20)
	if err != nil {
		t.Fatal(err)
	}
	if !ValidMP4(clean, 1<<20) || bytes.Contains(clean, marker) {
		t.Fatal("invalid or unclean fragmented video")
	}
	again, err := Sanitize(context.Background(), input, 1<<20)
	if err != nil || !bytes.Equal(clean, again) {
		t.Fatal("fragmented replay differs")
	}
}
