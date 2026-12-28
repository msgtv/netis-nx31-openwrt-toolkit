@echo off
rem Конфигурация Netis NX31 для прошивки OpenWrt и настройки после прошивки.
rem Здесь хранятся все редактируемые несекретные параметры. Пароль администратора роутера
rem запрашивается интерактивно и никогда не хранится в этом файле.
rem Скрипты и ресурсы проекта находятся в папке src.

rem --- Общие ---
rem CFG_LAN_BASE: три первых октета LAN-подсети без завершающей точки, например 192.168.114.
set "CFG_LAN_BASE=192.168.1"
rem CFG_ROUTER_IP: целевой LAN IP роутера после настройки (вычисляется из CFG_LAN_BASE); используется для финальных проверок и HTTP URL.
set "CFG_ROUTER_IP=%CFG_LAN_BASE%.1"
rem CFG_LAN_IP: целевой LAN IP, применяемый SetLan и проверяемый как адрес роутера в целевой подсети (вычисляется из CFG_LAN_BASE).
set "CFG_LAN_IP=%CFG_LAN_BASE%.1"
rem CFG_LAN_MASK: целевая маска LAN-подсети, применяемая SetLan.
set "CFG_LAN_MASK=255.255.255.0"
rem CFG_LAN_PREFIX: целевая длина префикса CIDR, соответствующая CFG_LAN_MASK.
set "CFG_LAN_PREFIX=24"
rem CFG_LAN_NETWORK: адрес целевой LAN-сети для проверок подсети и DHCP (вычисляется из CFG_LAN_BASE).
set "CFG_LAN_NETWORK=%CFG_LAN_BASE%.0"
rem CFG_DHCP_ENABLED: целевое состояние DHCP-сервера, применяемое SetLan; 1 = включён, 0 = выключен.
set "CFG_DHCP_ENABLED=1"
rem CFG_PC_STATIC_IP: статический IPv4-адрес ПК после настройки (вычисляется из CFG_LAN_BASE).
set "CFG_PC_STATIC_IP=%CFG_LAN_BASE%.254"
rem CFG_PC_STATIC_MASK: маска подсети статического адреса ПК.
set "CFG_PC_STATIC_MASK=255.255.255.0"
rem CFG_PC_STATIC_PREFIX: длина префикса CIDR статического адреса ПК, соответствующая CFG_PC_STATIC_MASK.
set "CFG_PC_STATIC_PREFIX=24"
rem CFG_PC_STATIC_GATEWAY: основной шлюз на адаптере ПК (вычисляется из CFG_LAN_BASE, обычно LAN IP роутера).
set "CFG_PC_STATIC_GATEWAY=%CFG_LAN_BASE%.1"
rem CFG_PC_STATIC_DNS: DNS-сервер на адаптере ПК (вычисляется из CFG_LAN_BASE, обычно LAN IP роутера).
set "CFG_PC_STATIC_DNS=%CFG_LAN_BASE%.1"
rem CFG_POLL_INTERVAL: интервал опроса в секундах для циклов сети, DHCP, линка и ожидания SSH.
set "CFG_POLL_INTERVAL=5"
rem CFG_LINK_TIMEOUT: максимальное время ожидания восстановления Ethernet-линка после смены LAN в секундах.
set "CFG_LINK_TIMEOUT=60"
rem CFG_DHCP_TIMEOUT: максимальное время ожидания обновления DHCP и проверки целевой подсети в секундах.
set "CFG_DHCP_TIMEOUT=180"
rem CFG_ROUTER_READY_TIMEOUT: максимальное время ожидания веб-интерфейса и готовности роутера в секундах.
set "CFG_ROUTER_READY_TIMEOUT=180"
rem CFG_HTTP_CONNECT_TIMEOUT: таймаут подключения и одного HTTP-запроса в секундах для net.ps1 и Reverse API.
set "CFG_HTTP_CONNECT_TIMEOUT=3"
rem CFG_SSH_WAIT_RETRIES: число попыток SSH-аутентификации в режиме wait (интервал CFG_POLL_INTERVAL).
set "CFG_SSH_WAIT_RETRIES=120"
rem CFG_MAX_RETRIES: число попыток SSH-аутентификации в быстром режиме и общий счётчик быстрых повторов.
set "CFG_MAX_RETRIES=3"

rem --- Reverse API ---
rem CFG_API_READY: явный флаг готовности Reverse API; 0 = отключён или не готов, 1 = включён. Ставить 1 только после реализации и проверки Check, QuickSetup и SetLan.
set "CFG_API_READY=1"
rem CFG_API_MODULE: путь к PowerShell-модулю Reverse API относительно папки src.
set "CFG_API_MODULE=api\router_api.ps1"

rem --- Параметры Quick Setup / Reverse API ---
rem CFG_QUICK_ROUTER_MODE: роль устройства в Quick Setup; поддерживаемое захваченное значение - router.
set "CFG_QUICK_ROUTER_MODE=router"
rem CFG_QUICK_WIFI_SSID: SSID Wi-Fi 2.4 ГГц; к SSID Wi-Fi 5 ГГц добавляется суффикс -5G.
set "CFG_QUICK_WIFI_SSID=Netis_NX31"
rem CFG_QUICK_WIFI_PASSWORD: заполнитель пароля Wi-Fi WPA2; это не пароль администратора роутера.
set "CFG_QUICK_WIFI_PASSWORD=ChangeMeWiFi123"
rem CFG_QUICK_LAN_IP: резервный целевой LAN IP для Quick Setup (вычисляется из CFG_LAN_BASE); проверяется, но текущий захваченный Quick Setup не меняет LAN (SetLan использует CFG_LAN_IP).
set "CFG_QUICK_LAN_IP=%CFG_LAN_BASE%.1"
rem CFG_QUICK_LAN_MASK: резервная целевая маска LAN для Quick Setup; проверяется, но текущий захваченный Quick Setup не меняет LAN.
set "CFG_QUICK_LAN_MASK=255.255.255.0"
rem CFG_QUICK_LAN_PREFIX: резервный целевой префикс LAN для Quick Setup; проверяется, но текущий захваченный Quick Setup не меняет LAN.
set "CFG_QUICK_LAN_PREFIX=24"
rem CFG_QUICK_DHCP_ENABLED: резервный флаг DHCP для Quick Setup; проверяется, но SetLan использует CFG_DHCP_ENABLED.
set "CFG_QUICK_DHCP_ENABLED=1"
rem CFG_QUICK_DHCP_START: первый адрес DHCP-клиента для расчёта dhcp_start (вычисляется из CFG_LAN_BASE).
set "CFG_QUICK_DHCP_START=%CFG_LAN_BASE%.100"
rem CFG_QUICK_DHCP_END: последний адрес DHCP-клиента для расчёта dhcp_limit (вычисляется из CFG_LAN_BASE).
set "CFG_QUICK_DHCP_END=%CFG_LAN_BASE%.249"
rem CFG_QUICK_DHCP_LEASE_MIN: время аренды DHCP в минутах; проверяется, но захваченный API SetLan не передаёт lease (по умолчанию у роутера 720 минут).
set "CFG_QUICK_DHCP_LEASE_MIN=720"

rem --- SSH ---
rem CFG_SSH_PORT: TCP-порт для SSH-проверок и команд SSH/SCP.
set "CFG_SSH_PORT=22"
rem CFG_SSH_CONNECT_TIMEOUT: значение ConnectTimeout для SSH в секундах.
set "CFG_SSH_CONNECT_TIMEOUT=5"
rem CFG_SSH_OPTS: дополнительные параметры ssh.exe, например политика ключей хоста.
set "CFG_SSH_OPTS=-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=NUL"

rem --- Имена прошивок и удалённые пути ---
rem CFG_REMOTE_TMP: временный каталог на роутере для загружаемых файлов и образов.
set "CFG_REMOTE_TMP=/tmp"
rem CFG_FILE_FIP: имя файла образа FIP, записываемого на роутер.
set "CFG_FILE_FIP=fip.bin"
rem CFG_FILE_BL2: имя файла образа BL2, записываемого на роутер.
set "CFG_FILE_BL2=bl2.bin"
rem CFG_MTD_FIP: имя MTD-раздела для записи образа FIP.
set "CFG_MTD_FIP=FIP"
rem CFG_HTTP_URL: базовый HTTP URL роутера, построенный из CFG_ROUTER_IP.
set "CFG_HTTP_URL=http://%CFG_ROUTER_IP%"

rem CFG_WORKFLOW: имя профиля проекта, установлено в OpenWrt.
set "CFG_WORKFLOW=OpenWrt"
rem CFG_WORKFLOW_DIR: абсолютный путь к папке src со скриптами и ресурсами.
set "CFG_WORKFLOW_DIR=%~dp0src"
rem CFG_SSH_USER: SSH-пользователь для команд и проверок в профиле OpenWrt.
set "CFG_SSH_USER=admin"
rem CFG_MTD_BL2: имя MTD-раздела для записи BL2 в workflow OpenWrt.
set "CFG_MTD_BL2=spi0.0"
rem CFG_SYSUPGRADE_FILE: имя файла образа sysupgrade OpenWrt.
set "CFG_SYSUPGRADE_FILE=openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb"
rem CFG_SYSUPGRADE_FLAGS: флаги командной строки, передаваемые sysupgrade.
set "CFG_SYSUPGRADE_FLAGS=-F -n -v"
rem CFG_POSTFLASH_LAN_BASE: три первых октета LAN-подсети после прошивки OpenWrt (postflash), например 192.168.112.
set "CFG_POSTFLASH_LAN_BASE=192.168.112"
rem CFG_POSTFLASH_LAN_IP: LAN IP роутера после postflash-настройки (вычисляется из CFG_POSTFLASH_LAN_BASE).
set "CFG_POSTFLASH_LAN_IP=%CFG_POSTFLASH_LAN_BASE%.1"
rem CFG_POSTFLASH_LAN_MASK: маска LAN-подсети после прошивки OpenWrt.
set "CFG_POSTFLASH_LAN_MASK=255.255.255.0"
rem CFG_POSTFLASH_LAN_PREFIX: длина префикса CIDR LAN-подсети после прошивки OpenWrt.
set "CFG_POSTFLASH_LAN_PREFIX=24"
rem CFG_POSTFLASH_HTTP_URL: базовый HTTP URL роутера после postflash-настройки OpenWrt.
set "CFG_POSTFLASH_HTTP_URL=http://%CFG_POSTFLASH_LAN_IP%"
rem CFG_SYSUPGRADE_USER: SSH- и SCP-пользователь, используемый sysupgrade.bat.
set "CFG_SYSUPGRADE_USER=root"
rem CFG_BACKUP_MTD0: имя архива резервной копии первого MTD-раздела OpenWrt (spi0.0).
set "CFG_BACKUP_MTD0=mtd0_spi0.0.bin.gz"
rem CFG_BACKUP_MTD1: имя архива резервной копии второго MTD-раздела OpenWrt (BL2).
set "CFG_BACKUP_MTD1=mtd1_BL2.bin.gz"
rem CFG_BACKUP_MTD2: имя архива резервной копии третьего MTD-раздела OpenWrt (u-boot-env).
set "CFG_BACKUP_MTD2=mtd2_u-boot-env.bin.gz"
rem CFG_BACKUP_MTD3: имя архива резервной копии четвёртого MTD-раздела OpenWrt (Factory).
set "CFG_BACKUP_MTD3=mtd3_Factory.bin.gz"
rem CFG_BACKUP_MTD4: имя архива резервной копии пятого MTD-раздела OpenWrt (FIP).
set "CFG_BACKUP_MTD4=mtd4_FIP.bin.gz"
rem CFG_BACKUP_MTD5: имя архива резервной копии шестого MTD-раздела OpenWrt (ubi).
set "CFG_BACKUP_MTD5=mtd5_ubi.bin.gz"
rem CFG_BACKUP_FILES: список всех имён файлов резервных копий OpenWrt через пробел.
set "CFG_BACKUP_FILES=%CFG_BACKUP_MTD0% %CFG_BACKUP_MTD1% %CFG_BACKUP_MTD2% %CFG_BACKUP_MTD3% %CFG_BACKUP_MTD4% %CFG_BACKUP_MTD5%"
goto :validate

:validate
rem CFG_OPENSSH_DIR: каталог со встроенными инструментами OpenSSH в папке src.
set "CFG_OPENSSH_DIR=%CFG_WORKFLOW_DIR%\OpenSSH"
rem CFG_SSH: полный путь к ssh.exe из встроенного каталога OpenSSH.
set "CFG_SSH=%CFG_OPENSSH_DIR%\ssh.exe"
rem CFG_SCP: полный путь к scp.exe из встроенного каталога OpenSSH.
set "CFG_SCP=%CFG_OPENSSH_DIR%\scp.exe"
rem CFG_SSHPASS: полный путь к sshpass.exe для SSH-аутентификации по паролю.
set "CFG_SSHPASS=%CFG_OPENSSH_DIR%\sshpass.exe"
rem CFG_SSH_KEYGEN: полный путь к ssh-keygen.exe из встроенного каталога OpenSSH.
set "CFG_SSH_KEYGEN=%CFG_OPENSSH_DIR%\ssh-keygen.exe"
rem CFG_SSH_KEYSCAN: полный путь к ssh-keyscan.exe из встроенного каталога OpenSSH.
set "CFG_SSH_KEYSCAN=%CFG_OPENSSH_DIR%\ssh-keyscan.exe"
rem CFG_DATA_DIR: каталог с образами прошивок и файлами в папке src.
set "CFG_DATA_DIR=%CFG_WORKFLOW_DIR%\Data"
rem CFG_BACKUP_DIR: каталог для хранения резервных копий разделов роутера в папке src.
set "CFG_BACKUP_DIR=%CFG_WORKFLOW_DIR%\Backup"
rem CFG_TFTPD_DIR: каталог со встроенными файлами TFTP-сервера.
set "CFG_TFTPD_DIR=%CFG_WORKFLOW_DIR%\tftpd"
rem CFG_TFTPD_BAT: bat-помощник, подготавливающий и запускающий TFTP-сервер для восстановления OpenWrt.
set "CFG_TFTPD_BAT=%CFG_TFTPD_DIR%\tftpd64.bat"
rem CFG_TFTPD_EXE: путь к исполняемому файлу встроенного TFTP-сервера.
set "CFG_TFTPD_EXE=%CFG_TFTPD_DIR%\tftpd64.exe"

for %%V in (CFG_WORKFLOW CFG_WORKFLOW_DIR CFG_LAN_BASE CFG_ROUTER_IP CFG_LAN_IP CFG_LAN_MASK
    CFG_LAN_PREFIX CFG_LAN_NETWORK CFG_DHCP_ENABLED CFG_PC_STATIC_IP CFG_PC_STATIC_MASK
    CFG_PC_STATIC_PREFIX CFG_PC_STATIC_GATEWAY CFG_PC_STATIC_DNS CFG_POLL_INTERVAL
    CFG_LINK_TIMEOUT CFG_DHCP_TIMEOUT CFG_ROUTER_READY_TIMEOUT CFG_HTTP_CONNECT_TIMEOUT
    CFG_SSH_WAIT_RETRIES CFG_MAX_RETRIES CFG_API_READY CFG_API_MODULE CFG_QUICK_ROUTER_MODE
    CFG_QUICK_WIFI_SSID CFG_QUICK_WIFI_PASSWORD CFG_QUICK_LAN_IP CFG_QUICK_LAN_MASK
    CFG_QUICK_LAN_PREFIX CFG_QUICK_DHCP_ENABLED CFG_QUICK_DHCP_START CFG_QUICK_DHCP_END
    CFG_QUICK_DHCP_LEASE_MIN CFG_SSH_USER CFG_SSH_PORT CFG_SSH_CONNECT_TIMEOUT CFG_SSH_OPTS
    CFG_OPENSSH_DIR CFG_SSH CFG_SCP CFG_SSHPASS CFG_SSH_KEYGEN CFG_SSH_KEYSCAN CFG_DATA_DIR
    CFG_BACKUP_DIR CFG_TFTPD_DIR CFG_TFTPD_BAT CFG_TFTPD_EXE CFG_REMOTE_TMP CFG_FILE_FIP
    CFG_FILE_BL2 CFG_MTD_FIP CFG_MTD_BL2 CFG_BACKUP_MTD0 CFG_BACKUP_MTD1 CFG_BACKUP_MTD2
    CFG_BACKUP_MTD3 CFG_BACKUP_MTD4 CFG_BACKUP_FILES CFG_HTTP_URL) do (
    if not defined %%V (
        echo [CONFIG] Missing required setting: %%V
        exit /b 1
    )
)

:validate_openwrt
for %%V in (CFG_SYSUPGRADE_FILE CFG_SYSUPGRADE_FLAGS CFG_SYSUPGRADE_USER CFG_BACKUP_MTD5 CFG_POSTFLASH_LAN_BASE CFG_POSTFLASH_LAN_IP CFG_POSTFLASH_LAN_MASK CFG_POSTFLASH_LAN_PREFIX CFG_POSTFLASH_HTTP_URL) do (
    if not defined %%V (
        echo [CONFIG] Missing required setting: %%V
        exit /b 1
    )
)
exit /b 0
