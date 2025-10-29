#!/bin/bash

# === Настройки ===
TOKEN="${BOT_TOKEN:?Set BOT_TOKEN environment variable before run}"
OFFSET=0
DATA_DIR="$HOME/telegram-currency-bot"
DATA_FILE="$DATA_DIR/currencies.json"
CONFIG_FILE="$DATA_DIR/config.json"
ADMINS_FILE="$DATA_DIR/admins.json"
WAITING_FOR_RATE_FILE="$DATA_DIR/waiting_admin.txt"
WAITING_FOR_MARKUP_FILE="$DATA_DIR/waiting_markup.txt"
LOG_FILE="$DATA_DIR/bot_activity.log"
LAST_RATES_FILE="$DATA_DIR/last_rates.json"

# === Инициализация ===
mkdir -p "$DATA_DIR"
touch "$LOG_FILE"

if [ ! -f "$ADMINS_FILE" ]; then
  echo "[]" > "$ADMINS_FILE"
fi

if [ ! -f "$CONFIG_FILE" ]; then
  echo '{"markup": {"RUB": 1.5, "USD": 0.8}}' > "$CONFIG_FILE"
fi

if [ ! -f "$DATA_FILE" ]; then
  echo '{"USDT": {"EUR": 0.93}}' > "$DATA_FILE"
fi

# === Утилиты ===
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"; }

is_admin() {
  local id="$1"
  jq -e --arg id "$id" '. | index(($id|tonumber))' "$ADMINS_FILE" >/dev/null 2>&1
  return $?
}

get_markup() {
  jq -r --arg k "$1" '.markup[$k] // 0' "$CONFIG_FILE"
}

# === Получение курса из внешнего API ===
get_rub_price() {
  local url="https://api.example.com/market/rates"
  local raw price

  raw=$(curl -s --max-time 5 "$url")
  price=$(echo "$raw" | jq -r '.data[] | select(.symbol=="USDT/RUB") | .close' 2>/dev/null)

  if [[ -n "$price" && "$price" != "null" && "$price" != "" ]]; then
    log "✅ Курс обновлён: $price RUB"
    echo "$price"
  else
    log "⚠️ API не вернул корректный курс, возврат 91.0"
    echo "91.0"
  fi
}

# === Автообновление курсов ===
update_rates() {
  local rub usd now
  rub=$(get_rub_price)
  usd="1.0"
  now=$(date '+%Y-%m-%d %H:%M:%S')
  echo "{\"RUB\": $rub, \"USD\": $usd, \"timestamp\": \"$now\"}" > "$LAST_RATES_FILE"
  log "💾 Курс сохранён: RUB=$rub USD=$usd"
}

format_number() { printf "%'.2f" "$1" | sed 's/,/./g'; }

# === Автообновление каждые 10 минут ===
(
  while true; do
    update_rates
    sleep 600
  done
) &

# === Основной цикл ===
while true; do
  UPDATES=$(curl -s "https://api.telegram.org/bot$TOKEN/getUpdates?offset=$OFFSET")
  IDS=($(echo "$UPDATES" | jq -r '.result[]?.update_id'))

  if [ -z "${IDS[*]}" ]; then
    sleep 2
    continue
  fi

  for UPDATE_ID in "${IDS[@]}"; do
    UPDATE=$(echo "$UPDATES" | jq -c --argjson id "$UPDATE_ID" '.result[] | select(.update_id == $id)')
    CHAT_ID=$(echo "$UPDATE" | jq -r '.message.chat.id')
    TEXT=$(echo "$UPDATE" | jq -r '.message.text' | xargs)
    USER_NAME=$(echo "$UPDATE" | jq -r '.message.from.username // .message.from.first_name')
    log "Получено от $CHAT_ID ($USER_NAME): $TEXT"

    case "$TEXT" in
      "/start"|"/help")
        if is_admin "$CHAT_ID"; then
          MSG="👋 Привет! Я бот для расчёта в USDT.
Введи сумму (например: 100) — я покажу эквивалент в RUB, USD и EUR.

🛡️ *Админ-команды:*
/setrate — задать курс EUR вручную
/setmarkup — задать наценку (бот спросит валюту и процент)
/getmarkup — показать текущие наценки
/resetmarkup — сбросить наценки
/admins — список админов"
        else
          MSG="👋 Привет! Я бот для расчёта в USDT.
Введи сумму (например: 100) — я покажу эквивалент в RUB, USD и EUR."
        fi
        ;;

      "/setrate")
        if is_admin "$CHAT_ID"; then
          echo "$CHAT_ID" > "$WAITING_FOR_RATE_FILE"
          MSG="📝 Введи новый курс EUR вручную, пример: EUR 0.93"
        else
          MSG="⛔ Нет прав."
        fi
        ;;

      "/setmarkup")
        if is_admin "$CHAT_ID"; then
          echo "$CHAT_ID" > "$WAITING_FOR_MARKUP_FILE"
          MSG="📝 Укажи валюту и процент, например:\nRUB 1.5 или USD 0.8"
        else
          MSG="⛔ Нет прав."
        fi
        ;;

      "/getmarkup")
        RUB_M=$(get_markup "RUB")
        USD_M=$(get_markup "USD")
        MSG="📊 Текущие наценки:\n🇷🇺 RUB: ${RUB_M}%\n🇺🇸 USD: ${USD_M}%"
        ;;

      "/resetmarkup")
        if is_admin "$CHAT_ID"; then
          jq '.markup.RUB = 0 | .markup.USD = 0' "$CONFIG_FILE" > "$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
          MSG="🔄 Наценки сброшены."
        else
          MSG="⛔ Нет прав."
        fi
        ;;

      "/admins")
        if is_admin "$CHAT_ID"; then
          ADMINS=$(jq -r '.[]' "$ADMINS_FILE" | tr '\n' ' ')
          MSG="🛡️ Текущие админы: $ADMINS"
        else
          MSG="⛔ Нет прав."
        fi
        ;;

      *)
        # Обработка установки наценки
        if [[ -f "$WAITING_FOR_MARKUP_FILE" && "$(cat "$WAITING_FOR_MARKUP_FILE")" == "$CHAT_ID" ]]; then
          PARTS=($TEXT)
          if [[ ${#PARTS[@]} -eq 2 && "${PARTS[0]}" =~ ^(RUB|USD|rub|usd)$ && "${PARTS[1]}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
            KEY=$(echo "${PARTS[0]}" | tr '[:lower:]' '[:upper:]')
            VAL="${PARTS[1]}"
            jq --arg k "$KEY" --argjson v "$VAL" '.markup[$k]=$v' "$CONFIG_FILE" > "$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
            MSG="✅ Наценка для $KEY установлена: ${VAL}%"
            rm -f "$WAITING_FOR_MARKUP_FILE"
          else
            MSG="⚠️ Используй формат: RUB 1.5 или USD 0.8"
          fi

        # Обработка установки курса EUR
        elif [[ -f "$WAITING_FOR_RATE_FILE" && "$(cat "$WAITING_FOR_RATE_FILE")" == "$CHAT_ID" ]]; then
          PARTS=($TEXT)
          if [[ ${#PARTS[@]} -eq 2 && "${PARTS[0]}" =~ ^[Ee][Uu][Rr]$ && "${PARTS[1]}" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
            VALUE="${PARTS[1]}"
            jq --argjson V "$VALUE" '.["USDT"].EUR=$V' "$DATA_FILE" > "$DATA_FILE.tmp" && mv "$DATA_FILE.tmp" "$DATA_FILE"
            MSG="✅ Курс USDT→EUR обновлён: $VALUE"
            rm -f "$WAITING_FOR_RATE_FILE"
          else
            MSG="⚠️ Используй формат: EUR 0.93"
          fi

        # Расчёт
        elif [[ "$TEXT" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
          AMOUNT="$TEXT"
          RUB_BASE=$(jq -r '.RUB' "$LAST_RATES_FILE" 2>/dev/null || echo 91.0)
          USD_BASE=1.0
          EUR_RATE=$(jq -r '.["USDT"].EUR // 0.93' "$DATA_FILE")
          RUB_MARKUP=$(get_markup "RUB")
          USD_MARKUP=$(get_markup "USD")

          RUB_RATE=$(awk "BEGIN {printf \"%.6f\", $RUB_BASE * (1 + $RUB_MARKUP / 100)}")
          USD_RATE=$(awk "BEGIN {printf \"%.6f\", $USD_BASE * (1 + $USD_MARKUP / 100)}")

          RUB_VAL=$(awk "BEGIN {printf \"%.2f\", $RUB_RATE * $AMOUNT}")
          USD_VAL=$(awk "BEGIN {printf \"%.2f\", $USD_RATE * $AMOUNT}")
          EUR_VAL=$(awk "BEGIN {printf \"%.2f\", $EUR_RATE * $AMOUNT}")

          MSG="💱 $AMOUNT USDT =
🇷🇺 RUB: $RUB_VAL
🇺🇸 USD: $USD_VAL
🇪🇺 EUR: $EUR_VAL"
        else
          MSG="⚠️ Неизвестная команда. Напиши /help"
        fi
        ;;
    esac

    MSG=$(echo -e "$MSG")
    curl -s -X POST "https://api.telegram.org/bot$TOKEN/sendMessage" \
      -d chat_id="$CHAT_ID" \
      --data-urlencode "text=$MSG" >/dev/null

    OFFSET=$((UPDATE_ID + 1))
  done
  sleep 2
done