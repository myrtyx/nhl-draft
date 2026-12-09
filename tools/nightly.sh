#!/bin/sh
# Ночной снимок Yahoo — на lynx, cron myrtyx 09:05, 10:05, 12:05 по Риге
# (последние матчи NHL кончаются около 08:30 по Риге). Мартин приходит —
# данные уже свежие, tools/refresh.sh на маке это видит и не ждёт.
#   tools/nightly.sh            тихо выходит, если NHL не сыграл дней, которых нет в снимке
#   tools/nightly.sh --force    снять, даже если нечего (проверка)
#   tools/nightly.sh --moves    только ходы команд (cron каждые 3 ч: соперники ходят весь день)
# Каждый заход сперва дописывает в журнал сайта ходы всех команд из журнала
# трансферов Yahoo (yahoo_moves.py). Дальше как refresh.sh: проекции → check.js →
# коммит и push data/yahoo_*.json (deploy key lynx), счёт недели → hockey_yahoo.json сайта.
# Звонит в Life Dash: сразу — если умерла сессия Yahoo (на маке login.py, потом
# yahoo_state.py), иначе — если не вышло и в последний заход дня (12:05).
set -u
cd "$(dirname "$0")/.."
export YAHOO_STATE="$HOME/.config/nhl-yahoo/state.json"
PY=.venv/bin/python
ALERT="$HOME/.nhl-nightly-alert"
echo "== $(date '+%F %T')"

alert() {  # $1 — тег, $2 — текст; один звонок на тег, пока не починится
  [ "$(cat "$ALERT" 2>/dev/null)" = "$1" ] && return
  echo "$1" > "$ALERT"
  TEXT="$2" TAG="$1" python3 - <<'EOF'
import json, os, re, urllib.request
env = open(os.path.expanduser("~/workspace/life-dash/app/.env")).read()
token = re.search(r"^KANBAN_INGEST_TOKEN=(.*)$", env, re.M).group(1).strip().strip('"')
body = {"text": os.environ["TEXT"], "source": "system", "important": True,
        "title": "Хоккей: ночной снимок Yahoo", "tag": "nhl-nightly-" + os.environ["TAG"]}
req = urllib.request.Request("http://127.0.0.1:3001/api/ingest/notify", data=json.dumps(body).encode(),
                             headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
urllib.request.urlopen(req, timeout=20).read()
EOF
}

fail() {  # $1 — код выхода шага, $2 — шаг
  if [ "$1" -eq 4 ]; then
    alert dead "Сессия Yahoo на lynx умерла. На маке: tools/login.py (войти в окне), потом tools/yahoo_state.py."
  elif [ "$(date +%H)" -ge 12 ]; then
    alert "fail-$2" "Сегодня не снялся ($2, код $1). Лог: ~/logs/nhl-nightly.log на lynx."
  fi
  echo "!! $2: код $1"
  exit "$1"
}

if [ "${1:-}" = "--moves" ]; then
  $PY tools/yahoo_moves.py || fail $? moves
  exit 0
fi
$PY tools/yahoo_moves.py; rc=$?  # не вышло — снимок всё равно делаю, позовёт заход --moves
[ $rc -eq 4 ] && fail 4 moves
[ $rc -ne 0 ] && echo "!! moves: код $rc"

if [ "${1:-}" != "--force" ]; then
  $PY tools/yahoo_week.py --check; rc=$?
  [ $rc -eq 3 ] && exit 0
  [ $rc -ne 0 ] && fail $rc check
fi

# недописанный снимок прошлого захода (упал check.js) мешает pull — его всё равно переснимаю
git checkout -q -- data/yahoo_proj.json data/yahoo_p7.json
git pull -q --rebase origin main || fail $? pull
# Сломанные проекции не мешают счёту недели: 09.12 упавший check.js оставил сайт
# без вторника (сыгранный день по угаданному составу — Перфетти «на лавке»).
# Проекции тогда не коммитятся, счёт снимается, звонок — после счёта.
proj=""
$PY tools/scrape.py; rc=$?
[ $rc -eq 4 ] && fail 4 scrape
[ $rc -ne 0 ] && proj="scrape (код $rc)"
if [ -z "$proj" ]; then
  CHECK_PREPARE_MS=6000 node tools/check.js; rc=$?  # проц lynx медленнее мака
  [ $rc -ne 0 ] && proj="check.js (код $rc)"
fi
if [ -n "$proj" ]; then
  echo "!! проекции: $proj — не коммичу, счёт снимаю"
  git checkout -q -- data/yahoo_proj.json data/yahoo_p7.json
elif ! git diff --quiet -- data/yahoo_proj.json data/yahoo_p7.json; then
  git -c user.name=Martins -c user.email=martins.rots@gmail.com commit -q \
    -m "Yahoo-проекции $(date +%d.%m) (lynx)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" \
    -- data/yahoo_proj.json data/yahoo_p7.json
  git push -q origin main || { git pull -q --rebase origin main && git push -q origin main; } || fail $? push
fi
$PY tools/yahoo_week.py || fail $? yahoo_week
if [ -n "$proj" ]; then  # следующие заходы дня выйдут на --check, так что звоню сейчас
  alert proj "Проекции Yahoo не обновились: $proj. Счёт недели снят. Лог: ~/logs/nhl-nightly.log на lynx."
  echo "== счёт снят, проекции нет $(date '+%T')"
  exit 1
fi
rm -f "$ALERT"
echo "== готово $(date '+%T')"
