// Local development TCP forwarding to the two fixed private services.
package main

import (
	"io"
	"log"
	"net"
	"time"
)

func forward(client net.Conn, target string) {
	defer client.Close()
	upstream, err := net.DialTimeout("tcp", target, 3*time.Second)
	if err != nil {
		return
	}
	defer upstream.Close()
	done := make(chan struct{})
	go func() {
		_, _ = io.Copy(upstream, client)
		if tcp, ok := upstream.(*net.TCPConn); ok {
			_ = tcp.CloseWrite()
		}
		close(done)
	}()
	_, _ = io.Copy(client, upstream)
	if tcp, ok := client.(*net.TCPConn); ok {
		_ = tcp.CloseWrite()
	}
	_ = client.Close()
	<-done
}

func main() {
	targets := map[string]string{":5432": "db:5432", ":4433": "identity:4433"}
	listeners := make(map[net.Listener]string, len(targets))
	for address, target := range targets {
		listener, err := net.Listen("tcp", address)
		if err != nil {
			log.Fatal(err)
		}
		listeners[listener] = target
	}
	for listener, target := range listeners {
		go func(listener net.Listener, target string) {
			for {
				client, err := listener.Accept()
				if err != nil {
					log.Fatal(err)
				}
				go forward(client, target)
			}
		}(listener, target)
	}
	select {}
}
