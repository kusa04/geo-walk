// tileproxy は、Valhalla が HTTP で取りに来る tile を、署名つきで S3 から読んで返す中継。
//
// Valhalla の tile_url は AWS の署名を付けられないので、非公開のバケットを直接は読めない。
// 同じコンテナの中でこれを動かし、Valhalla には http://127.0.0.1:8765/{tilePath} を読ませる。
// S3 へは、Lambda の実行ロールの権限で GetObject する。バケットは非公開のままでよい。
package main

import (
	"context"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"path"
	"strconv"
	"strings"

	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/s3/types"
)

func main() {
	bucket := os.Getenv("TILE_BUCKET")
	if bucket == "" {
		log.Fatal("TILE_BUCKET が要る")
	}
	// バケットの中で tiles を置いた場所(例: tiles/2026-12-23)。空でもよい。
	prefix := os.Getenv("TILE_PREFIX")
	addr := os.Getenv("TILE_PROXY_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8765"
	}

	cfg, err := config.LoadDefaultConfig(context.Background())
	if err != nil {
		log.Fatalf("AWS の設定が読めない: %v", err)
	}
	client := s3.NewFromConfig(cfg, func(o *s3.Options) {
		// 手元の S3 互換サーバーで試すときだけ使う。
		o.UsePathStyle = os.Getenv("TILE_S3_PATH_STYLE") == "1"
	})

	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			http.Error(w, "GET だけ", http.StatusMethodNotAllowed)
			return
		}
		key := path.Join(prefix, strings.TrimPrefix(r.URL.Path, "/"))
		out, err := client.GetObject(r.Context(), &s3.GetObjectInput{Bucket: &bucket, Key: &key})
		if err != nil {
			// tile のない場所(海など)は、ふつうに起きる。
			var noKey *types.NoSuchKey
			if errors.As(err, &noKey) {
				http.NotFound(w, r)
				return
			}
			log.Printf("S3 から読めない: %s: %v", key, err)
			http.Error(w, "S3 から読めない", http.StatusBadGateway)
			return
		}
		defer func() { _ = out.Body.Close() }()
		if out.ContentLength != nil {
			w.Header().Set("Content-Length", strconv.FormatInt(*out.ContentLength, 10))
		}
		if _, err := io.Copy(w, out.Body); err != nil {
			log.Printf("途中で切れた: %s: %v", key, err)
		}
	})
	log.Printf("tileproxy: %s → s3://%s/%s", addr, bucket, prefix)
	log.Fatal(http.ListenAndServe(addr, nil))
}
