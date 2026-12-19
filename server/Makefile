.PHONY: run test build clean

run:
	go run ./cmd/api

test:
	go vet ./...
	go test ./...

# Lambda (provided.al2023, arm64) 用。実行ファイル名は bootstrap にする必要がある。
build:
	GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o dist/bootstrap ./cmd/api
	cd dist && zip -q -j function.zip bootstrap

clean:
	rm -rf dist
