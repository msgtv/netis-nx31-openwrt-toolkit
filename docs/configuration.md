# Конфигурация

## Пользовательский config.bat

`config.bat` в корне содержит только основные параметры.

| Переменная | Назначение | По умолчанию |
| --- | --- | --- |
| `CFG_LAN_IP` | Целевой LAN IP OpenWrt | `192.168.112.1` |
| `CFG_LAN_MASK` | Маска LAN OpenWrt | `255.255.255.0` |
| `CFG_LAN_DHCP_ENABLED` | DHCP на LAN OpenWrt: `1` вкл, `0` выкл | `1` |
| `CFG_WIFI_SSID` | SSID 2.4 ГГц; для 5 ГГц добавляется `-5G` | `Netis_NX31` |
| `CFG_WIFI_2G_ENABLED` | Настройка Wi-Fi 2.4 ГГц | `1` |
| `CFG_WIFI_5G_ENABLED` | Настройка Wi-Fi 5 ГГц | `1` |
| `CFG_WIFI_ENCRYPTION` | `psk2` или `sae-mixed` | `psk2` |
| `CFG_INSTALL_RUSSIAN` | Установка `luci-i18n-base-ru` в полном комплексе/postflash | `1` |
| `CFG_INSTALL_PODKOP` | Установка Podkop в полном комплексе/postflash | `1` |
| `CFG_API_READY` | Reverse API включён | `1` |

Пароли Wi-Fi, администратора, подписки и root в `config.bat` не задаются. SSID длиннее 32 байт или SSID с `-5G` длиннее 32 байт отклоняется.

## Загрузка конфигурации

Порядок:

1. `config/defaults.bat` — значения по умолчанию и технические константы.
2. `config.bat` — пользовательские переопределения.
3. `config/config.internal.bat` — производные значения, пути, псевдонимы модулей.
4. `modules/common/config_tools.ps1 -Action validate` — проверка значений.

Загрузка выполняется один раз через `modules/common/init.bat`; повторный вызов защищён `NX_INIT_DONE`.

## Внутренние параметры

`config/config.internal.bat` и `config/defaults.bat` не предназначены для обычной настройки. Там находятся:

- stock LAN `192.168.1.1/24`, DHCP `.100-.249`, lease 720 минут;
- статический IP ПК `192.168.1.254`, шлюз/DNS `192.168.1.1`;
- SSH-пользователи: `admin` для stock, `root` для OpenWrt;
- порт SSH, таймауты, задержки, число попыток;
- имена файлов прошивки, MTD-разделов и backup-файлов;
- пути к OpenSSH, Data, tftpd, API, логам, backups и temp;
- производные `CFG_LAN_PREFIX`, `CFG_LAN_NETWORK`, `CFG_LAN_PC_STATIC_IP`, DHCP-пул и URL;
- служебные псевдонимы для API и модулей: `CFG_ROUTER_IP`, `CFG_HTTP_URL`, `CFG_QUICK_WIFI_SSID`, `CFG_QUICK_ROUTER_MODE`.

Фактическое определение этих параметров находится в `config/defaults.bat` и `config/config.internal.bat`.

## Производные значения

- `CFG_LAN_PREFIX` вычисляется из `CFG_LAN_MASK`.
- `CFG_LAN_NETWORK` и broadcast вычисляются из IP и маски.
- DHCP-пул OpenWrt вычисляется автоматически; для `/24` это `.100-.249`.
- IP stock-роутера, статический IP ПК и DHCP stock заданы внутренними константами.
- `CFG_ROUTER_IP` равен `CFG_LAN_IP` (целевой OpenWrt); текущий IP stock-роутера определяется обнаружением сети.

## Секреты и DPAPI

- `NETIS_SECRET_FILE` — пароль администратора stock-роутера.
- `NETIS_WIFI_SECRET_FILE` — пароль Wi-Fi.
- `NETIS_SUB_SECRET_FILE` — ссылка подписки.
- `NETIS_ROOT_SECRET_FILE` — пароль root OpenWrt.

Файлы создаются во временном каталоге пользователя, имеют ограниченный ACL и удаляются `modules/common/errors.bat cleanup` и `modules/common/secrets.bat clear-all`.
