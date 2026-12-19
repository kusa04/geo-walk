.PHONY: check server-check app-check

# push の前にまとめて確認する。CI(.github/workflows/ci.yml)も同じ内容を回す
check: server-check app-check

# 整形・vet・lint・テスト
server-check:
	$(MAKE) -C server check

# 整形・analyze・テスト
app-check:
	cd app && flutter pub get
	cd app && dart format --output=none --set-exit-if-changed lib test
	cd app && flutter analyze
	cd app && flutter test
