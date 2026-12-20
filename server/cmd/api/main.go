// Command api は spawnwalk の API サーバー。
//
// Lambda 上では Function URL 経由のリクエストを処理し、
// それ以外の環境では通常の HTTP サーバーとして起動する。
package main

import (
	"log"
	"net/http"
	"os"

	"github.com/aws/aws-lambda-go/lambdaurl"

	"github.com/kusa04/spawn-walk/server/internal/api"
)

func main() {
	handler := api.NewHandler()

	// Lambda の実行環境では AWS_LAMBDA_RUNTIME_API が設定される。
	if os.Getenv("AWS_LAMBDA_RUNTIME_API") != "" {
		lambdaurl.Start(handler)
		return
	}

	addr := ":" + envOr("PORT", "8080")
	log.Printf("listening on %s", addr)
	log.Fatal(http.ListenAndServe(addr, handler))
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
