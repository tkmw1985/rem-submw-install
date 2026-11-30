#!/usr/bin/env bash
# REM subscription middleware — установка из зашифрованного бандла.
#   SUBMW_KEY='<ключ>' bash <(curl -fsSL https://raw.githubusercontent.com/tkmw1985/rem-submw-install/main/get.sh)
set -euo pipefail
BASE="${SUBMW_BASE:-https://raw.githubusercontent.com/tkmw1985/rem-submw-install/main}"
KEY="${SUBMW_KEY:-}"
[ -n "$KEY" ] || { echo "Задайте ключ: SUBMW_KEY='…' bash <(curl -fsSL $BASE/get.sh)"; exit 1; }
[ "$(id -u)" -eq 0 ] || { echo "Запусти от root: sudo -E bash ... (или через sudo)"; exit 1; }
for c in openssl docker curl tar; do command -v "$c" >/dev/null || { echo "нужен $c"; exit 1; }; done
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
echo "Скачиваю пакет…"
curl -fsSL "$BASE/rem-submw.enc" -o "$TMP/pkg.enc"
echo "Расшифровываю…"
openssl enc -d -aes-256-cbc -md sha256 -pbkdf2 -iter 200000 \
  -in "$TMP/pkg.enc" -out "$TMP/pkg.tgz" -pass "pass:$KEY" 2>/dev/null \
  || { echo "Неверный ключ или повреждённый пакет."; exit 1; }
mkdir -p "$TMP/x"; tar xzf "$TMP/pkg.tgz" -C "$TMP/x"
chmod +x "$TMP/x/run.sh"; ( cd "$TMP/x" && ./run.sh )
