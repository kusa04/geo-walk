.PHONY: data tiles up down run ui test check clean

IMAGE ?= ghcr.io/valhalla/valhalla:latest
NAME  := spawnwalk-valhalla
PORT  ?= 8765

# Geofabrik の extract。国境をまたぐ組のためにエストニアとラトビア、見慣れた土地として四国。
EXTRACTS := europe/estonia europe/latvia asia/japan/shikoku

# extract を data/pbf/ に取ってくる(合計 約 360 MB)。あるものは取り直さない
data:
	@mkdir -p data/pbf
	@for e in $(EXTRACTS); do \
	  f=data/pbf/$$(basename $$e).osm.pbf; \
	  if [ -f $$f ]; then echo "$$f はある"; else echo "$$f を取る"; curl -fL --progress-bar -o $$f https://download.geofabrik.de/$$e-latest.osm.pbf; fi; \
	done

# extract から Valhalla の tiles を作り、時間と大きさを results/tiles.json に書く
tiles:
	./scripts/build-tiles.sh

# Valhalla を手元で起動する(http://localhost:8002。外からは繋がせない)
up:
	@docker rm -f $(NAME) >/dev/null 2>&1 || true
	docker run -d --name $(NAME) -p 127.0.0.1:8002:8002 -v "$(CURDIR)/data:/data" $(IMAGE) valhalla_service /data/valhalla.json 2
	@until curl -sf localhost:8002/status >/dev/null; do sleep 1; done; echo "Valhalla が起動した"

down:
	docker rm -f $(NAME)

# 全部の組を全部の候補に流し、results/results.json に書く。
# 外部 API は、cassettes/ に録った応答があれば再生し、なければ .env のキーで呼んで録る
run:
	go run .

# 見比べるページを開く
ui:
	@echo "http://localhost:$(PORT)/web/ を開く(止めるときは Ctrl-C)"
	@python3 -m http.server $(PORT) --bind 127.0.0.1

test:
	go test -race ./...

check:
	@out=$$(gofmt -l .); if [ -n "$$out" ]; then echo "gofmt が必要なファイル:"; echo "$$out"; exit 1; fi
	go vet ./...
	go test -race ./...

clean:
	rm -rf data/tiles data/admins.sqlite data/valhalla.json data/build.log
