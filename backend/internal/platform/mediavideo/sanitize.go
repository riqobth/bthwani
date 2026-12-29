package mediavideo

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// ErrInvalid indicates an unsupported, malformed or out-of-bounds video.
var ErrInvalid = errors.New("invalid video")

// ErrUnavailable indicates a temporary local processing failure.
var ErrUnavailable = errors.New("video processing unavailable")
var videoSlots = make(chan struct{}, 2)

const (
	maxVideoDuration  = 30
	maxVideoDimension = 1920
	maxVideoPixels    = 1920 * 1080
	maxVideoFPS       = 30
)

type probeResult struct {
	Streams []struct {
		Type        string `json:"codec_type"`
		Codec       string `json:"codec_name"`
		Width       int    `json:"width"`
		Height      int    `json:"height"`
		Rate        string `json:"avg_frame_rate"`
		Frames      string `json:"nb_frames"`
		Disposition struct {
			Attached int `json:"attached_pic"`
		} `json:"disposition"`
	} `json:"streams"`
	Format struct {
		Duration string `json:"duration"`
	} `json:"format"`
}

type limitedBuffer struct{ bytes.Buffer }

// Retain only a bounded diagnostic prefix, without stopping the child if it
// produces more error output.
type limitedDiagnostic struct{ bytes.Buffer }

func (b *limitedDiagnostic) Write(p []byte) (int, error) {
	n := len(p)
	if left := 65536 - b.Len(); left > 0 {
		if len(p) > left {
			p = p[:left]
		}
		_, _ = b.Buffer.Write(p)
	}
	return n, nil
}

func (b *limitedBuffer) Write(p []byte) (int, error) {
	if len(p) > 65536-b.Len() {
		return 0, ErrInvalid
	}
	return b.Buffer.Write(p)
}

// anonymousFile creates an unlinked file. The child receives only the open
// descriptor; private media never has a durable pathname.
func anonymousFile() (*os.File, error) {
	f, err := os.CreateTemp("", "bthwani-video-")
	if err != nil {
		return nil, ErrUnavailable
	}
	if err = os.Remove(f.Name()); err != nil {
		f.Close()
		return nil, ErrUnavailable
	}
	return f, nil
}

func videoTools() (string, string, error) {
	ffmpeg := os.Getenv("BTHWANI_FFMPEG")
	if ffmpeg == "" {
		ffmpeg = "ffmpeg"
	}
	path, err := exec.LookPath(ffmpeg)
	if err != nil {
		return "", "", ErrUnavailable
	}
	probe := filepath.Join(filepath.Dir(path), "ffprobe")
	if _, err = exec.LookPath(probe); err != nil {
		return "", "", ErrUnavailable
	}
	return path, probe, nil
}

func runVideo(ctx context.Context, binary string, files []*os.File, stdout io.Writer, args ...string) error {
	cmd := exec.CommandContext(ctx, binary, args...)
	cmd.ExtraFiles = files
	cmd.Stdout = stdout
	var diagnostic limitedDiagnostic
	cmd.Stderr = &diagnostic
	// Avoid inheriting user-controlled FFmpeg configuration or environment.
	cmd.Env = []string{"PATH=/usr/bin:/bin", "LC_ALL=C"}
	if err := cmd.Run(); err != nil {
		if ctx.Err() != nil {
			return ErrUnavailable
		}
		var exit *exec.ExitError
		if !errors.As(err, &exit) || exit.ExitCode() == 126 || exit.ExitCode() == 127 {
			return ErrUnavailable
		}
		message := diagnostic.String()
		for _, failure := range []string{"Unknown encoder", "Unrecognized option", "Option not found", "Permission denied", "No space left on device", "Cannot allocate memory"} {
			if strings.Contains(message, failure) {
				return ErrUnavailable
			}
		}
		return ErrInvalid
	}
	return nil
}

func probeVideo(ctx context.Context, binary string, f *os.File) (probeResult, error) {
	var result probeResult
	var out limitedBuffer
	err := runVideo(ctx, binary, []*os.File{f}, &out,
		"-v", "error", "-max_alloc", "67108864", "-threads", "1",
		"-protocol_whitelist", "file", "-f", "mov", "-enable_drefs", "0", "-use_absolute_path", "0",
		"-show_entries", "format=duration:stream=codec_type,codec_name,width,height,avg_frame_rate,nb_frames:stream_disposition=attached_pic",
		"-of", "json", "/dev/fd/3")
	if err != nil {
		return result, err
	}
	if json.Unmarshal(out.Bytes(), &result) != nil {
		return result, ErrInvalid
	}
	return result, nil
}

func videoRate(s string) float64 {
	num, den, ok := strings.Cut(s, "/")
	if !ok {
		return 0
	}
	a, e1 := strconv.ParseFloat(num, 64)
	b, e2 := strconv.ParseFloat(den, 64)
	if e1 != nil || e2 != nil || b <= 0 {
		return 0
	}
	return a / b
}

func videoBounds(p probeResult, output bool) (float64, bool) {
	duration, err := strconv.ParseFloat(p.Format.Duration, 64)
	if err != nil || math.IsNaN(duration) || math.IsInf(duration, 0) || duration <= 0 || duration > maxVideoDuration {
		return 0, false
	}
	video, audio := 0, 0
	for _, s := range p.Streams {
		switch s.Type {
		case "video":
			video++
			rate := videoRate(s.Rate)
			if s.Disposition.Attached != 0 || s.Width <= 0 || s.Height <= 0 || s.Width > maxVideoDimension ||
				s.Height > maxVideoDimension || s.Width*s.Height > maxVideoPixels ||
				math.IsNaN(rate) || rate <= 0 || rate > maxVideoFPS || (output && s.Codec != "h264") {
				return 0, false
			}
			if output {
				n, e := strconv.Atoi(s.Frames)
				if e != nil || n <= 0 || n > maxVideoDuration*maxVideoFPS {
					return 0, false
				}
			}
		case "audio":
			audio++
			if output && s.Codec != "aac" {
				return 0, false
			}
		default:
			return 0, false
		}
	}
	return duration, video == 1 && audio <= 1
}

// Sanitize decodes and re-encodes a bounded MP4, removing container, stream,
// chapter and H.264 SEI metadata. The caller stores only the returned bytes.
// FFmpeg and ffprobe must be provisioned together. Linux /dev/fd is required.
func Sanitize(ctx context.Context, data []byte, maxBytes int) ([]byte, error) {
	if maxBytes <= 0 || maxBytes > 16<<20 || !ValidMP4(data, maxBytes) {
		return nil, ErrInvalid
	}
	select {
	case videoSlots <- struct{}{}:
		defer func() { <-videoSlots }()
	default:
		return nil, ErrUnavailable
	}
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	ffmpeg, ffprobe, err := videoTools()
	if err != nil {
		return nil, ErrUnavailable
	}
	in, err := anonymousFile()
	if err != nil {
		return nil, ErrUnavailable
	}
	defer in.Close()
	if _, err = in.Write(data); err != nil {
		return nil, ErrUnavailable
	}
	p, err := probeVideo(ctx, ffprobe, in)
	if err != nil {
		return nil, err
	}
	duration, ok := videoBounds(p, false)
	if !ok {
		return nil, ErrInvalid
	}
	out, err := anonymousFile()
	if err != nil {
		return nil, ErrUnavailable
	}
	defer out.Close()
	// The extra allowance ensures an output stopped by -fs cannot be accepted.
	err = runVideo(ctx, ffmpeg, []*os.File{in, out}, io.Discard,
		"-v", "error", "-nostdin", "-y", "-xerror", "-max_alloc", "67108864",
		"-threads", "1", "-filter_threads", "1", "-protocol_whitelist", "file",
		"-f", "mov", "-enable_drefs", "0", "-use_absolute_path", "0", "-err_detect", "explode", "-i", "/dev/fd/3",
		"-map", "0:v:0", "-map", "0:a:0?", "-map_metadata", "-1",
		"-map_metadata:s", "-1", "-map_chapters", "-1", "-fflags", "+bitexact",
		"-flags:v", "+bitexact", "-flags:a", "+bitexact", "-c:v", "libx264",
		"-threads", "1", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-vf", "fps=25",
		"-bsf:v", "filter_units=remove_types=6", "-c:a", "aac",
		"-fs", strconv.Itoa(maxBytes+65536), "-movflags", "+faststart", "-f", "mp4", "/dev/fd/4")
	if err != nil {
		return nil, err
	}
	st, err := out.Stat()
	if err != nil {
		return nil, ErrUnavailable
	}
	if st.Size() <= 0 || st.Size() > int64(maxBytes) {
		return nil, ErrInvalid
	}
	p, err = probeVideo(ctx, ffprobe, out)
	if err != nil {
		return nil, err
	}
	cleanDuration, ok := videoBounds(p, true)
	// Reject incomplete output, including a file stopped by the output limit.
	if !ok || math.Abs(cleanDuration-duration) > 0.25 {
		return nil, ErrInvalid
	}
	clean := make([]byte, int(st.Size()))
	if _, err = out.ReadAt(clean, 0); err != nil {
		return nil, ErrUnavailable
	}
	if !ValidMP4(clean, maxBytes) {
		return nil, ErrInvalid
	}
	return clean, nil
}
