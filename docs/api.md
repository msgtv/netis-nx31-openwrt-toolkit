# Reverse API

## Назначение

`resources/api/router_api.ps1` реализует Reverse API веб-интерфейса Netis NX31 через JSON-RPC `POST /ubus`.

Действия:

- `Check` — проверка конфигурации и доступности DPAPI-секретов без запросов к роутеру.
- `QuickSetup` — первичная настройка stock-роутера и установка пароля администратора.
- `SetLan` — смена stock LAN и DHCP-пула.

`CFG_API_READY=1` в `config.bat` включает API. Batch-обёртка `modules/system/api.bat` возвращает код `3`, если API отключён или модуль отсутствует.

## Переменные окружения API

- `CFG_API_READY`, `CFG_API_MODULE`;
- `CFG_PREFLASH_LAN_IP`, `CFG_PREFLASH_LAN_MASK`, `CFG_PREFLASH_LAN_PREFIX`;
- `CFG_PREFLASH_DHCP_ENABLED`, `CFG_PREFLASH_DHCP_START`, `CFG_PREFLASH_DHCP_END`, `CFG_PREFLASH_DHCP_LEASE_MIN`;
- `CFG_QUICK_WIFI_SSID` (псевдоним `CFG_WIFI_SSID`), `CFG_QUICK_ROUTER_MODE=router`;
- `NET_ROUTER_IP`, `NETIS_SECRET_FILE`, `NETIS_WIFI_SECRET_FILE`;
- `CFG_HTTP_CONNECT_TIMEOUT`, `CFG_ROUTER_READY_TIMEOUT`.

## Безопасность

- Пароль администратора читается из `NETIS_SECRET_FILE` (DPAPI) в память.
- Пароль Wi-Fi читается из `NETIS_WIFI_SECRET_FILE` (DPAPI) в память.
- Session id ubus хранится только в памяти.
- Пароли, токены и session id не выводятся и не записываются в журнал.
- Ошибки и этапы пишутся в `NX_SESSION_LOG` без секретов.

## Документация действий

Подробная последовательность запросов `QuickSetup`, вход в API (AES-128-CBC, `rkey.session login`) и ограничения `SetLan` описаны в [resources/api/README.md](../resources/api/README.md).

## Коды возврата

- `0` — успех/готовность;
- `3` — API отключён или модуль не найден (уровень batch-обёртки);
- `2` — ошибка конфигурации или выполнения Reverse API.
