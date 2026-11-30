#!/usr/bin/env bash
# Запуск от root на сервере с Docker Compose и systemd.
set -euo pipefail

panel_state() {
  docker compose exec -T --user www-data submw php -r '
    $dir = "/var/www/html/data/";
    if (!touch($dir . ".host-update-ready")) exit(2);
    $result = $dir . ".host-update-result";
    if ($argv[1] === "claim") {
        $request = $dir . ".host-update-request";
        if (!is_file($request)) exit;
        if (file_put_contents($result, "running", LOCK_EX) === false || !unlink($request)) exit(2);
        echo "requested";
    } else {
        if (file_put_contents($result, $argv[1], LOCK_EX) === false) exit(2);
    }
  ' "$1"
}

update_service() {
  docker compose pull submw && docker compose up -d --no-deps submw
}

if [[ ${1:-} == --poll ]]; then
  request="$(panel_state claim)" || exit 1
  [[ "$request" == requested ]] || exit 0
  if update_service; then
    # Compose может вернуть управление раньше, чем заработает exec.
    for attempt in {1..10}; do
      if panel_state done; then exit 0; fi
      sleep 2
    done
    exit 1
  fi
  panel_state failed || true
  exit 1
fi

if [[ $# -gt 2 || (${2:-} != '' && ${2:-} != --setup-only) ]]; then
  echo "Использование: bash $0 [каталог проекта] [--setup-only]" >&2
  exit 2
fi
[[ "$(id -u)" == 0 ]] || { echo 'Запустите скрипт через sudo.' >&2; exit 1; }
systemctl show-environment >/dev/null || { echo 'На сервере требуется работающий systemd.' >&2; exit 1; }
script="$(realpath -- "${BASH_SOURCE[0]}")"
cd -- "${1:-/opt/rem-submw}"
project="$(pwd -P)"
if ! services="$(docker compose config --services)"; then
  echo "Не удалось прочитать конфигурацию Docker Compose в $project." >&2
  exit 1
fi
if ! grep -Fxq submw <<< "$services"; then
  echo "Сервис submw не найден в $project. Доступные сервисы:" >&2
  printf '%s\n' "$services" >&2
  exit 1
fi
unit="$(systemd-escape --path --template=submw-update@.timer "$project")"

if [[ ${2:-} != --setup-only ]]; then
  update_service
fi

install -D -m 0755 -- "$script" /usr/local/libexec/submw-update
cat > /etc/systemd/system/submw-update@.service <<'UNIT'
[Unit]
Description=Process a subscription middleware update request
After=docker.service
Requires=docker.service

[Service]
Type=oneshot
WorkingDirectory=%f
Environment=HOME=/root
ExecStart=/usr/local/libexec/submw-update --poll
TimeoutStartSec=20min
UNIT
cat > /etc/systemd/system/submw-update@.timer <<'UNIT'
[Unit]
Description=Check for subscription middleware update requests

[Timer]
OnActiveSec=1s
OnUnitInactiveSec=15s
AccuracySec=1s

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now "$unit"
echo 'Готово. Откройте Админка → Обновление через несколько секунд.'
