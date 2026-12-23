.PHONY: check fmt openapi clean

node_modules: package.json package-lock.json
	npm ci
	@touch node_modules

# 整形と、定義が通ること。push の前と CI で回す
check: node_modules
	npm run --silent check

fmt: node_modules
	npm run --silent format

# OpenAPI を dist/openapi.yaml に書き出す(コミットしない)
openapi: node_modules
	npm run --silent openapi

clean:
	rm -rf dist node_modules
