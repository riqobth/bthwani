package main

import (
 "context"
 "fmt"
 "os"
 "github.com/getkin/kin-openapi/openapi3"
)

func main() {
 if len(os.Args) != 2 {
  fmt.Fprintln(os.Stderr, "usage: validate-contract <local OpenAPI file>")
  os.Exit(2)
 }
 doc, err := openapi3.NewLoader().LoadFromFile(os.Args[1])
 if err == nil {
  err = doc.Validate(context.Background())
 }
 if err != nil {
  fmt.Fprintln(os.Stderr, err)
  os.Exit(1)
 }
 fmt.Println("PASS canonical OpenAPI validation")
}
