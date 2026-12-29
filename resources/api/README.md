# Reverse API Netis NX31

`router_api.ps1` — интеграция Reverse API веб-интерфейса Netis NX31 через JSON-RPC `POST /ubus`.

Реализованные действия:

- `QuickSetup` — первоначальная настройка неинициализированного роутера (`initialized=0`) по захваченной последовательности мастера (`/guide/guide.html`, `192.168.0.1`).
- `SetLan` — авторизованная смена stock LAN-подсети и DHCP-пула через `routerd lan_config_set` / `lan_config_get`.
- `Check` — проверка окружения и конфигурации без запросов к роутеру и без побочных эффектов.

Пароль администратора читается из DPAPI-файла `NETIS_SECRET_FILE` только в памяти. Пароль Wi-Fi для `QuickSetup` читается из DPAPI-файла `NETIS_WIFI_SECRET_FILE`. Session id ubus хранится только в памяти, не выводится и не записывается на диск. Пароли, ссылки и session id не логируются.

## Готовность

В корневом `config.bat` установлен `CFG_API_READY=1`. Путь к модулю задаётся внутренне: `CFG_API_MODULE=%CFG_RESOURCES_DIR%\api\router_api.ps1`.

Batch-скрипты считают Reverse API готовым при выполнении условий:

1. `CFG_API_READY=1`;
2. файл модуля существует;
3. вызов `router_api.ps1 -Action Check` вернул код `0`.

`Action Check` не выполняет операции на роутере и не имеет побочных эффектов. Для проверки он читает конфигурацию и подтверждает доступность обоих DPAPI-секретов (admin и Wi-Fi).

## Поддерживаемые действия

| Действие | Назначение | Код |
| --- | --- | --- |
| `Check` | Проверить окружение и конфигурацию без запросов к роутеру | `0` — готово, `2` — ошибка конфигурации |
| `QuickSetup` | Пройти Quick Setup с SSID `CFG_QUICK_WIFI_SSID` (псевдоним `CFG_WIFI_SSID`), паролем Wi-Fi из DPAPI и установить пароль администратора из `NETIS_SECRET_FILE` | `0` — успех, `2` — ошибка |
| `SetLan` | Войти в веб-API, применить stock LAN `CFG_PREFLASH_LAN_*` и DHCP-пул, проверить результат через `lan_config_get` | `0` — успех, `2` — ошибка |

## Что делает QuickSetup

Перед изменениями модуль проверяет окружение, читает пароль администратора из `NETIS_SECRET_FILE` и пароль Wi-Fi из `NETIS_WIFI_SECRET_FILE` только в памяти, затем запрашивает `routerd param_status action=get`.

- Если `initialized=1` и `guidepage=1`, роутер уже прошёл Quick Setup: модуль ничего не записывает и завершается с кодом `0`. После этого `network_setup.bat` выполняет только `SetLan`.
- Если `initialized=0`, выполняется полный Quick Setup.
- При любой другой комбинации `initialized`/`guidepage` QuickSetup завершается ошибкой без изменений на роутере.

Одним batch-запросом к `/ubus` (sid `00000000000000000000000000000000`) выполняются:

1. `uci set wificfg 2G` — SSID `CFG_QUICK_WIFI_SSID`, пароль Wi-Fi, `WPAPSKWPA2PSK`/`AES`, `DeviceRole=1`.
2. `uci set wificfg 5G` — SSID `CFG_QUICK_WIFI_SSID + "-5G"`, тот же пароль.
3. `auto_update auto_update_set allow=1`.
4. `routerd passwd_set` — пользователь `admin`, пароль из `NETIS_SECRET_FILE`.
5. `uci apply timeout=60`.
6. `routerd wan_config_set` — WAN1, DHCP, MTU 1500.
7. `routerd wan_ipv6_config_set` — IPv6 выключен, `mode=route`.
8. `uci set system` — `timezone=-3`, `zonename=" Москва"`.
9. `uci apply timeout=60`.
10. `routerd param_status action=set`.

Успех подтверждается кодом `0` каждого ответа UBUS в batch, включая финальный `param_status set`.

## Вход в веб-API

1. `routerd login_name_get` с default token (нули) — имя входа (обычно `admin`).
2. `rkey get_rand_key` — 64 hex-символа: первые 32 — индекс ключа, последние 32 — ключ AES-128.
3. Пароль администратора шифруется AES-128-CBC: ключ `hex(rand_key[32:64])`, IV ASCII `poiewjhw49q35j4n`, PKCS#7, UTF-8. В запрос уходит `rand_key[0:32] + ciphertext_hex`.
4. `rkey.session login` с zero session: `username` + зашифрованный пароль. Запросы логина идут с `Content-Type: application/json;charset=UTF-8`.
5. Успех — непустой `ubus_rpc_session` в ответе. Session id подставляется в `params[0]` следующих вызовов. Cookies не используются.
6. `ErrCode` (неверный пароль) и `-11002` (блокировка) — остановка без повторов. Коды ubus `-32001`/`-32002` — один повторный вход и один повтор вызова. HTTP 429 — пауза по `Retry-After` (до 60 с) и один повтор.

## SetLan

1. Проверяет `CFG_PREFLASH_LAN_IP`, `CFG_PREFLASH_LAN_MASK`, `CFG_PREFLASH_LAN_PREFIX`, `CFG_PREFLASH_DHCP_ENABLED`, `CFG_PREFLASH_DHCP_START`, `CFG_PREFLASH_DHCP_END`, `CFG_PREFLASH_DHCP_LEASE_MIN`.
2. Проверяет маску/префикс, LAN IP не является адресом сети/широковещательным, DHCP-пул входит в подсеть и не включает LAN IP.
3. Пересчитывает пул в формат роутера: `dhcp_start` — смещение от адреса сети, `dhcp_limit` — число адресов. Для `192.168.1.100..192.168.1.249` это `dhcp_start=100`, `dhcp_limit=150`.
4. Входит в веб-API и отправляет `routerd lan_config_set`.
5. Требует `result[0] == 0`.
6. Пытается прочитать `routerd lan_config_get` и сверяет `ipaddr`, `netmask`, `dhcp_en`, `dhcp_start`, `dhcp_limit` и `dhcp_dns`. Если старый IP уже недоступен после принятого `lan_config_set`, модуль выводит предупреждение и завершается с кодом `0`: проверку нового IP, DHCP и SSH выполняет `network_setup.bat`.

Ограничения захваченного API:

- `lan_config_set` не принимает `dhcp_leasetime`; роутер возвращает значение по умолчанию 43200 с (720 минут). Переменная lease проверяется, но применить другой lease через этот API нельзя.
- `dhcp_dns` не передаётся: роутер сам устанавливает новый LAN IP как DNS.
- Отдельного `uci apply` или команды перезагрузки в дампе нет: `lan_config_set` применяет настройки сам.

## Контракт с batch-скриптами

- `0` — действие выполнено и проверено (для `Check` — API готов).
- `3` — Reverse API отключён (`CFG_API_READY` не равен `1`) или модуль отсутствует; вызывающий скрипт останавливает цепочку до смены LAN и операций прошивки.
- другое ненулевое значение — ошибка выполнения; модуль выводит диагностику без паролей/токенов.

Пароли не передаются аргументами. Batch-модули экспортируют путь к DPAPI-файлу в `NETIS_SECRET_FILE`/`NETIS_WIFI_SECRET_FILE`. Модуль пишет только безопасные сообщения в `NX_SESSION_LOG`.
