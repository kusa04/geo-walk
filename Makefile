.PHONY: check api-check server-check app-check ios-config

# push の前にまとめて確認する。CI(.github/workflows/ci.yml)も同じ内容を回す
check: api-check server-check app-check
	@$(MAKE) --no-print-directory ios-config

# API の定義(TypeSpec)の整形と、定義が通ること
api-check:
	$(MAKE) -C api check

# 整形・vet・lint・テスト
server-check:
	$(MAKE) -C server check

# 整形・analyze・テスト
app-check:
	cd app && flutter pub get
	cd app && dart format --output=none --set-exit-if-changed lib test
	cd app && flutter analyze
	cd app && flutter test

# Xcode から直接ビルドできるように、Flutter が作る iOS の設定を書き出し直す(macOS だけ)。
# `flutter pub get` は、自動で作る Swift パッケージの最低 iOS バージョンを既定の 15.0 に戻す。
# MapLibre は 15.5 を求めるので、そのままだと Xcode のビルドが止まる。
# 入口(FLUTTER_TARGET)は、いま設定されているものを保つ。`.env` があれば、その値も渡す。
ios-config:
	@if [ "$$(uname)" = Darwin ] && [ -d app/ios ]; then \
	  target=$$(sed -n 's/^FLUTTER_TARGET=//p' app/ios/Flutter/Generated.xcconfig 2>/dev/null); \
	  target=$${target:-lib/main.dart}; \
	  defines=$$([ -f .env ] && echo --dart-define-from-file=../.env); \
	  if (cd app && flutter build ios --simulator --debug --config-only -t "$$target" $$defines >/dev/null 2>&1); then \
	    echo "iOS の設定を書き出した(入口: $$target)"; \
	  else \
	    echo "iOS の設定を書き出せなかった。Xcode から動かす前に、app で flutter build ios --config-only を実行する"; \
	  fi; \
	fi
