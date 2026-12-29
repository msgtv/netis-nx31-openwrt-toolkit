# Netis NX31 OpenWrt Toolkit

Набор Windows Batch/PowerShell-модулей для перевода роутера Netis NX31 с заводской прошивки на OpenWrt 25.12.5 и последующей настройки OpenWrt через единое меню.

## Назначение

Toolkit объединяет проверенную последовательность операций:

- обнаружение Ethernet-адаптера и сети роутера;
- Quick Setup и смену LAN stock-роутера через Reverse API;
- резервное копирование шести разделов MTD;
- запись загрузчика `fip.bin`/`bl2.bin`, стирание UBI и TFTP recovery;
- `sysupgrade` на OpenWrt 25.12.5;
- настройку LAN `192.168.112.1`, Wi-Fi, русификации LuCI и Podkop.

## Поддерживаемое оборудование

- Роутер Netis NX31 (Mediatek Filogic, целевая платформа `mediatek/filogic`).
- Целевая прошивка: OpenWrt 25.12.5, образ `openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb`.
- Физическое подключение компьютера к LAN-порту роутера Ethernet-кабелем.

## Требования к Windows

- Windows 11 с правами администратора.
- Встроенный Windows PowerShell 5.1 и командлеты `Get-NetAdapter`, `Get-NetIPConfiguration`, `Get-NetIPAddress`, `Get-NetRoute`, `Get-NetIPInterface`.
- В комплекте `resources/OpenSSH/` находятся `ssh.exe`, `scp.exe`, `sshpass.exe`, `ssh-keygen.exe`, `ssh-keyscan.exe`.
- WMIC не используется.

## Подготовка компьютера

1. Распакуйте проект в каталог без ограничений по длине пути. Пути с пробелами и кириллицей поддерживаются.
2. Подключите компьютер Ethernet-кабелем к LAN-порту роутера.
3. На время прошивки отключите антивирус и брандмауэр Windows, затем включите их обратно.
4. Проверьте наличие образов в `resources/Data/`:
   - `fip.bin`, `bl2.bin`;
   - `openwrt-mediatek-filogic-netis_nx31-initramfs-recovery.itb`;
   - `openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb`.
5. Настройте при необходимости `config.bat` в корне проекта.

## Подготовка роутера

- Заранее задайте пароль администратора stock-роутера. Пароль не хранится в `config.bat`: он запрашивается скрыто при запуске.
- Для OpenWrt подготовьте имя Wi-Fi, пароль Wi-Fi (8-63 символа), ссылку на подписку VLESS ALGA VPN и индивидуальный пароль root (не менее 8 символов). Секреты запрашиваются скрыто и временно хранятся только в DPAPI-файлах.
- Не используйте пароль `root=root`: toolkit устанавливает индивидуальный пароль root в конце настройки OpenWrt.

## Структура проекта

```text
netis_nx31.bat                  единая точка входа и главное меню
netis_nx31_full_setup.bat       обёртка совместимости для полного комплекса
config.bat                      пользовательская конфигурация
config/
  defaults.bat                  значения по умолчанию и технические константы
  config.internal.bat           производные параметры и внутренние пути
modules/
  common/                       инициализация, журнал, ошибки, проверки, SSH/SCP, DPAPI
  network/                      Quick Setup, LAN 112, Wi-Fi, сетевая проверка
  backup/                       резервное копирование, проверка и восстановление
  firmware/                     загрузчик, UBI, TFTP, sysupgrade, сценарий прошивки
  system/                       полный комплекс, postflash, русификация, Podkop, API
  diagnostics/                  диагностика сети, SSH, HTTP и Reverse API
resources/
  Data/                         образы прошивки
  OpenSSH/                      встроенные утилиты OpenSSH
  tftpd/                        tftpd64 и конфигурация
  api/                          Reverse API router_api.ps1
backups/                        резервные копии по сессиям
logs/                           журналы toolkit и сессий
temp/                           временные файлы
docs/                           подробная документация
```

## Главное меню

Запустите `netis_nx31.bat` от имени администратора. Меню содержит:

1. Полный комплекс.
2. Quick Setup + настройка сети.
3. Резервное копирование.
4. Прошивка роутера.
5. Настройка сети на 112.
6. Настройка Wi-Fi.
7. Русификация OpenWrt.
8. Установка и настройка Podkop.
9. Диагностика и проверка подключения.
0. Выход.

После каждого сценария выводится результат и предлагается вернуться в главное меню. Консоль автоматически не закрывается. Временные секреты и запущенные toolkit процессы `tftpd` очищаются.

Старый `netis_nx31_full_setup.bat` сохранён как обёртка: он запускает пункт 1 через `netis_nx31.bat`.

## Настройка config.bat

Пользовательский `config.bat` содержит только основные параметры:

```bat
set "CFG_LAN_IP=192.168.112.1"
set "CFG_LAN_MASK=255.255.255.0"
set "CFG_LAN_DHCP_ENABLED=1"

set "CFG_WIFI_SSID=Netis_NX31"
set "CFG_WIFI_2G_ENABLED=1"
set "CFG_WIFI_5G_ENABLED=1"
set "CFG_WIFI_ENCRYPTION=psk2"

set "CFG_INSTALL_RUSSIAN=1"
set "CFG_INSTALL_PODKOP=1"
set "CFG_API_READY=1"
```

Пароли в `config.bat` не хранятся. Шифрование Wi-Fi по умолчанию `psk2` (проверенный совместимый режим); допустим также `sae-mixed`. Полное описание переменных и внутренних параметров: [docs/configuration.md](docs/configuration.md).

## Полный комплекс

Пункт 1 выполняет последовательность:

1. Обнаружение сети и проверка stock-роутера.
2. Quick Setup и LAN `192.168.1.1` при необходимости через Reverse API.
3. Запрос Wi-Fi, ссылки подписки и нового пароля root (до необратимых операций).
4. Резервное копирование шести разделов с проверкой gzip и SHA-256.
5. Проверка backup, файлов прошивки и разделов `/proc/mtd`.
6. Запись FIP/BL2 с отдельным подтверждением.
7. Стирание UBI с отдельным подтверждением и перезагрузка.
8. Запуск TFTP, recovery initramfs, sysupgrade.
9. Ожидание загрузки OpenWrt, проверка SSH и HTTP.
10. LAN `192.168.112.1`, проверка интернета, русификация, Wi-Fi, Podkop/dnsmasq.
11. Установка индивидуального пароля root и закрытие беспарольного SSH.
12. Итоговая проверка HTTP/LuCI и отчёт.

Порядок этапов и рабочие команды сохранены из проверенной реализации.

## Отдельные сценарии

- **Quick Setup + настройка сети** работает только со stock-роутером, не запускает прошивку и не стирает разделы.
- **Резервное копирование** создаёт `backups/Netis_NX31_YYYY-MM-DD_HH-MM-SS/` с шестью `.bin.gz`, `backup.tar.gz` и `backup_info.txt`. Подменю также позволяет проверить копию и вручную восстановить выбранный раздел.
- **Прошивка** требует проверенную резервную копию и совместимую таблицу разделов, подтверждения FIP/BL2, UBI и sysupgrade. После загрузки OpenWrt устанавливает пароль root.
- **Сеть на 112** работает с OpenWrt по SSH/UCI, меняет LAN и DHCP, переподключает ПК и проверяет SSH/HTTP. WAN не изменяется.
- **Wi-Fi** настраивает `radio0` (2.4 ГГц) и `radio1` (5 ГГц) через UCI. Если диапазон отключён в `config.bat`, его настройки не меняются.
- **Русификация** определяет `apk`/`opkg`, устанавливает `luci-i18n-base-ru` при необходимости и проверяет фактическое наличие пакета.
- **Podkop** использует проверенные команды установки, UCI-настройки, updater подписки и dnsmasq. Повторный запуск не переустанавливает уже установленный Podkop.
- **Диагностика** проверяет сеть, SSH-сервер, HTTP/LuCI и конфигурацию Reverse API.

## Резервное копирование и восстановление

Каждая копия сохраняется в отдельный каталог с датой и временем. Старые копии не удаляются. Подробности: [docs/backup.md](docs/backup.md).

Восстановление доступно вручную из подменю резервного копирования. Требуется ввод `RESTORE`; восстановление раздела `ubi` из работающей системы запрещено — используйте recovery/sysupgrade. Автоматическая перезагрузка после восстановления не выполняется.

## Предупреждения перед прошивкой

- `flash_fip_bl2` записывает `fip.bin` в `FIP` и `bl2.bin` в `spi0.0`.
- `erase_ubi` безвозвратно стирает основной раздел UBI.
- `sysupgrade` запускает `sysupgrade -F -n -v`.
- Не выключайте питание во время записи загрузчика, стирания UBI и sysupgrade.
- Без проверенной резервной копии прошивка запрещена.
- Повторная прошивка загрузчика автоматически не выполняется.

Подробности: [docs/firmware.md](docs/firmware.md).

## Reverse API

Reverse API реализован в `resources/api/router_api.ps1` и поддерживает действия `Check`, `QuickSetup`, `SetLan`. `CFG_API_READY=1` включает API. Пароль администратора и пароль Wi-Fi читаются из DPAPI-файлов, session id ubus хранится только в памяти. Подробности: [docs/api.md](docs/api.md).

## Podkop

Установка и настройка используют проверенную реализацию: списки доменов/подсетей, community lists, updater подписки, `/root/sub_link` с правами 600, настройки dnsmasq и DNS. Подробности: [docs/podkop.md](docs/podkop.md).

## Документация

- [docs/installation.md](docs/installation.md) — установка и требования.
- [docs/configuration.md](docs/configuration.md) — конфигурация и внутренние параметры.
- [docs/network.md](docs/network.md) — Quick Setup, LAN 112, диагностика сети.
- [docs/wifi.md](docs/wifi.md) — Wi-Fi 2.4/5 ГГц.
- [docs/firmware.md](docs/firmware.md) — прошивка и восстановление.
- [docs/backup.md](docs/backup.md) — резервное копирование и восстановление.
- [docs/podkop.md](docs/podkop.md) — Podkop и dnsmasq.
- [docs/api.md](docs/api.md) — Reverse API.
- [docs/troubleshooting.md](docs/troubleshooting.md) — решение типовых проблем.
- [AGENTS.md](AGENTS.md) — архитектура и правила работы с репозиторием.

## Лицензия

MIT. См. [LICENSE](LICENSE).

## Источники и благодарности

- Идея взята из темы netis NX31 — пост qwerty27: <https://4pda.to/forum/index.php?showtopic=1100380&view=findpost&p=138399168>.
- Идея взята из темы netis NX30 V2 — пост vladigor: <https://4pda.to/forum/index.php?showtopic=1103591&view=findpost&p=143495450>.
- Также использована модернизация скрипта для роутера netis NX30 V2: <https://4pda.to/forum/index.php?showtopic=1103591&view=findpost&p=144087075>.
- Скрипты улучшены и переделаны под бинарники OpenSSH (включены в набор).
