package main

import (
	"context"
	"log"
	"os"
	"os/signal"
	"syscall"

	"github.com/riqobth/bthwani/backend/internal/bootstrap"
)

func main() {
	stop, release := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer release()
	if err := bootstrap.Run(stop, os.Getenv, os.Stdout); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}
