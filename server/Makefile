.PHONY: run build test vet fmt fmt-check lint check clean

run:
	go run ./cmd/api

# Lambda (provided.al2023, arm64) 用。実行ファイル名は bootstrap にする必要がある。
build:
	GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o dist/bootstrap ./cmd/api
	cd dist && zip -q -j function.zip bootstrap

test:
	go test -race ./...

vet:
	go vet ./...

fmt:
	gofmt -l -w .

# 整形されていないファイルがあれば、その一覧を出して失敗する
fmt-check:
	@out=$$(gofmt -l .); if [ -n "$$out" ]; then echo "gofmt が必要なファイル:"; echo "$$out"; exit 1; fi

lint:
	golangci-lint run

# push の前にまとめて確認する。CI の server ジョブも同じ 4 つを回す
check: fmt-check vet lint test

clean:
	rm -rf dist
