// Synthetic, memory-only SMTP sink for the local development profile.
// It accepts only example.invalid recipients and never forwards messages.
package main

import (
	"bufio"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/mail"
	"net/textproto"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"
)

type message struct {
	body string
	at   time.Time
}

type inbox struct {
	mu       sync.Mutex
	messages map[string]message
	token    string
}

func syntheticAddress(raw string) (string, bool) {
	addr, err := mail.ParseAddress(raw)
	if err != nil || addr.Address != raw || !strings.HasSuffix(strings.ToLower(raw), "@example.invalid") || len(raw) > 254 {
		return "", false
	}
	return strings.ToLower(raw), true
}

func (b *inbox) save(recipients []string, body string) {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	for key, item := range b.messages {
		if now.Sub(item.at) > 10*time.Minute {
			delete(b.messages, key)
		}
	}
	for _, key := range recipients {
		if _, exists := b.messages[key]; !exists && len(b.messages) >= 128 {
			continue
		}
		b.messages[key] = message{body: body, at: now}
	}
}

func (b *inbox) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	// The published inbox is loopback-only. Reject alternate hostnames and
	// cross-site browser requests, including DNS-rebinding attempts.
	host, _, err := net.SplitHostPort(r.Host)
	if err != nil || host != "127.0.0.1" ||
		(r.Header.Get("Origin") != "" && r.Header.Get("Origin") != "http://"+r.Host) ||
		r.Header.Get("Sec-Fetch-Site") == "cross-site" {
		http.Error(w, "host forbidden", http.StatusForbidden)
		return
	}
	if b.token == "" || subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+b.token)) != 1 {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	if r.Method != http.MethodGet || r.URL.Path != "/messages" {
		http.NotFound(w, r)
		return
	}
	to, ok := syntheticAddress(r.URL.Query().Get("to"))
	if !ok || len(r.URL.Query()) != 1 || len(r.URL.Query()["to"]) != 1 {
		http.Error(w, "invalid recipient", http.StatusBadRequest)
		return
	}
	b.mu.Lock()
	item, found := b.messages[to]
	if found && time.Since(item.at) > 10*time.Minute {
		delete(b.messages, to)
		found = false
	}
	b.mu.Unlock()
	if !found {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	_, _ = io.WriteString(w, item.body)
}

func smtpAddress(line, prefix string) (string, bool) {
	if len(line) < len(prefix) || !strings.EqualFold(line[:len(prefix)], prefix) {
		return "", false
	}
	value := strings.TrimSpace(line[len(prefix):])
	if !strings.HasPrefix(value, "<") || !strings.HasSuffix(value, ">") {
		return "", false
	}
	return value[1 : len(value)-1], true
}

func (b *inbox) serveSMTP(conn net.Conn) {
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(30 * time.Second))
	reader := bufio.NewReaderSize(conn, 4096)
	protocol := textproto.NewWriter(bufio.NewWriter(conn))
	reply := func(line string) bool { return protocol.PrintfLine("%s", line) == nil }
	if !reply("220 synthetic-local ESMTP") {
		return
	}
	var sender bool
	var recipients []string
	for {
		raw, err := reader.ReadSlice('\n')
		if err != nil {
			return
		}
		line := strings.TrimSpace(string(raw))
		upper := strings.ToUpper(line)
		switch {
		case strings.HasPrefix(upper, "EHLO "), strings.HasPrefix(upper, "HELO "):
			sender, recipients = false, nil
			if !reply("250 synthetic-local") {
				return
			}
		case strings.HasPrefix(upper, "MAIL FROM:"):
			_, valid := smtpAddress(line, "MAIL FROM:")
			sender, recipients = valid, nil
			if !valid {
				if !reply("501 invalid sender") {
					return
				}
			} else if !reply("250 OK") {
				return
			}
		case strings.HasPrefix(upper, "RCPT TO:"):
			address, valid := smtpAddress(line, "RCPT TO:")
			to, allowed := syntheticAddress(address)
			if !sender || !valid || !allowed || len(recipients) >= 8 {
				if !reply("550 synthetic recipients only") {
					return
				}
				continue
			}
			recipients = append(recipients, to)
			if !reply("250 OK") {
				return
			}
		case upper == "DATA":
			if !sender || len(recipients) == 0 {
				if !reply("503 recipient required") {
					return
				}
				continue
			}
			if !reply("354 end with <CRLF>.<CRLF>") {
				return
			}
			data, err := io.ReadAll(io.LimitReader(textproto.NewReader(reader).DotReader(), 65537))
			if err != nil || len(data) > 65536 {
				return
			}
			b.save(recipients, string(data))
			sender, recipients = false, nil
			if !reply("250 stored locally") {
				return
			}
		case upper == "RSET":
			sender, recipients = false, nil
			if !reply("250 OK") {
				return
			}
		case upper == "NOOP":
			if !reply("250 OK") {
				return
			}
		case upper == "QUIT":
			reply("221 bye")
			return
		default:
			if !reply("502 unsupported command") {
				return
			}
		}
	}
}

func loadToken() (string, error) {
	file := os.Getenv("MAIL_SINK_TOKEN_FILE")
	if file == "" {
		file = "/run/mail-sink-token"
	}
	raw, err := os.ReadFile(file)
	if err != nil {
		return "", err
	}
	token := strings.TrimSpace(string(raw))
	decoded, err := hex.DecodeString(token)
	if err != nil || len(decoded) != 32 {
		return "", fmt.Errorf("invalid inbox token")
	}
	return token, nil
}

func readMessage(token, raw string) int {
	address, ok := syntheticAddress(raw)
	if !ok {
		return 1
	}
	req, err := http.NewRequest(http.MethodGet, "http://127.0.0.1:8080/messages?"+url.Values{"to": {address}}.Encode(), nil)
	if err != nil {
		return 1
	}
	req.Header.Set("Authorization", "Bearer "+token)
	client := &http.Client{Timeout: 3 * time.Second, Transport: &http.Transport{Proxy: nil},
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Do(req)
	if err != nil {
		return 1
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return 3
	}
	if resp.StatusCode != http.StatusOK {
		return 1
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, 65537))
	if err != nil || len(body) > 65536 {
		return 1
	}
	if _, err := os.Stdout.Write(body); err != nil {
		return 1
	}
	return 0
}

func main() {
	token, err := loadToken()
	if err != nil {
		log.Fatal("inbox token unavailable")
	}
	if len(os.Args) == 3 && os.Args[1] == "read" {
		os.Exit(readMessage(token, os.Args[2]))
	}
	if len(os.Args) != 1 {
		log.Fatal("invalid arguments")
	}
	b := &inbox{messages: make(map[string]message), token: token}
	listener, err := net.Listen("tcp", ":1025")
	if err != nil {
		log.Fatal(err)
	}
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			go b.serveSMTP(conn)
		}
	}()
	listen := os.Getenv("MAIL_SINK_LISTEN")
	if listen == "" {
		listen = "127.0.0.1:8080"
	}
	server := &http.Server{Addr: listen, Handler: b, ReadHeaderTimeout: 3 * time.Second}
	log.Fatal(server.ListenAndServe())
}
