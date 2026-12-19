# .claude/skills/

このリポジトリ用の Claude Code の skill。各 skill のディレクトリは `SKILL.md` が説明を兼ねる。

- `create-pr/`: いまのブランチを PR にして、CI を見張り、通ったらマージするところまで運ぶ。`scripts/watch-checks.sh` は CI の見張り用(Monitor ツールから呼ぶ)
- `code-reviewer/`: 差分のレビュー。create-pr が push の前に呼ぶ。外部のテンプレート(MIT、claude-code-templates)をそのまま置いているので、書き換えない

どちらも ascii-aquarium リポジトリで使っているものを持ってきた。create-pr はこのリポジトリ(Go のサーバーと Flutter のアプリ)に合わせて書き直してある。
