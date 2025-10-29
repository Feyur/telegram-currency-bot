# 💱 Telegram Currency Bot (USDT → RUB)

Минималистичный Telegram-бот, который считает сумму в **USDT** и показывает эквивалент в **RUB / USD / EUR**.  
Курс **USDT→RUB** бот берёт из **внешнего API** (без привязки к конкретной бирже в коде), поддерживает **наценки** и **ручное** управление курсом EUR через админ-команды.

> Для разработки подобного бота под ваши задачи — обращайтесь: **https://feyur.ru**


---

## 🚀 Возможности

- Автообновление курса USDT→RUB из внешнего API (по умолчанию — каждые **10 минут**).
- Расчёт: `N USDT = X RUB / Y USD / Z EUR`.
- Управление **наценками** для RUB и USD через админ-команды.
- Ручная установка курса **USDT→EUR**.
- Список администраторов (по Telegram chat_id).
- Логи работы.

---

## 📁 Структура проекта

telegram-currency-bot/
├── bot_currency.sh          # основной исполняемый скрипт
├── README.md                # это описание
├── .gitignore               # исключения из git
├── config.json              # наценки (RUB/USD)
├── currencies.json          # ручные курсы (EUR)
└── admins.json.example      # пример списка админов

Файлы, создаваемые в процессе работы:

~/telegram-currency-bot/bot_activity.log   # логи
~/telegram-currency-bot/last_rates.json    # кеш актуальных курсов

---

## ⚙️ Требования и запуск

- Linux (Ubuntu/Debian) или совместимая система.
- Пакеты: `curl`, `jq`, `bash`.
- Токен Telegram-бота от @BotFather.

Установка зависимостей:
```bash
sudo apt update
sudo apt install -y curl jq


Токен не вшит в код. Перед запуском задайте переменную окружения:

Фоновый запуск:
nohup ./bot_currency.sh > bot.log 2>&1 &
tail -f bot_activity.log

Остановка:
pkill -f bot_currency.sh