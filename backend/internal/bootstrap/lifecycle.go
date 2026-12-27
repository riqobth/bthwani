package bootstrap

import (
	"context"
	"errors"
	"net"
	"net/http"
	"time"
)

// Stop accepting work on cancellation, but give in-flight requests their own
// bounded drain interval. Also join the shutdown path if Serve fails early.
func serveUntilStopped(srv *http.Server, l net.Listener, stop context.Context, timeout time.Duration) error {
	running, cancel := context.WithCancel(stop)
	defer cancel()
	done := make(chan struct{})
	go func() {
		defer close(done)
		<-running.Done()
		drain, release := context.WithTimeout(context.WithoutCancel(running), timeout)
		defer release()
		if srv.Shutdown(drain) != nil {
			_ = srv.Close()
		}
	}()
	err := srv.Serve(l)
	cancel()
	<-done
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}
