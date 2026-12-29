@echo off
chcp 866 >nul
rem =====================================================
rem NETIS NX31 OPENWRT TOOLKIT
rem Значения по умолчанию и технические константы
rem =====================================================

rem --- Пользовательские настройки по умолчанию ---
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

rem --- Stock-прошивка: параметры, проверенные рабочим сценарием ---
set "CFG_PREFLASH_LAN_IP=192.168.1.1"
set "CFG_PREFLASH_LAN_MASK=255.255.255.0"
set "CFG_PREFLASH_LAN_PREFIX=24"
set "CFG_PREFLASH_DHCP_ENABLED=1"
set "CFG_PREFLASH_DHCP_START=192.168.1.100"
set "CFG_PREFLASH_DHCP_END=192.168.1.249"
set "CFG_PREFLASH_DHCP_LEASE_MIN=720"
set "CFG_PREFLASH_PC_IP=192.168.1.254"
set "CFG_PREFLASH_PC_MASK=255.255.255.0"
set "CFG_PREFLASH_PC_PREFIX=24"
set "CFG_PREFLASH_PC_GATEWAY=192.168.1.1"
set "CFG_PREFLASH_PC_DNS=192.168.1.1"

rem --- SSH ---
set "CFG_STOCK_SSH_USER=admin"
set "CFG_OPENWRT_SSH_USER=root"
set "CFG_SSH_PORT=22"
set "CFG_SSH_CONNECT_TIMEOUT=5"
set "CFG_SSH_OPTS=-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=NUL"
set "CFG_POLL_INTERVAL=5"
set "CFG_LINK_TIMEOUT=60"
set "CFG_DHCP_TIMEOUT=180"
set "CFG_ROUTER_READY_TIMEOUT=180"
set "CFG_HTTP_CONNECT_TIMEOUT=3"
set "CFG_SSH_WAIT_RETRIES=120"
set "CFG_MAX_RETRIES=3"

rem --- Прошивка и резервное копирование ---
set "CFG_REMOTE_TMP=/tmp"
set "CFG_FILE_FIP=fip.bin"
set "CFG_FILE_BL2=bl2.bin"
set "CFG_MTD_FIP=FIP"
set "CFG_MTD_BL2=spi0.0"
set "CFG_SYSUPGRADE_FILE=openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb"
set "CFG_SYSUPGRADE_FLAGS=-F -n -v"
set "CFG_INITRAMFS_FILE=openwrt-mediatek-filogic-netis_nx31-initramfs-recovery.itb"
set "CFG_QUICK_ROUTER_MODE=router"
set "CFG_BACKUP_MTD0=mtd0_spi0.0.bin.gz"
set "CFG_BACKUP_MTD1=mtd1_BL2.bin.gz"
set "CFG_BACKUP_MTD2=mtd2_u-boot-env.bin.gz"
set "CFG_BACKUP_MTD3=mtd3_Factory.bin.gz"
set "CFG_BACKUP_MTD4=mtd4_FIP.bin.gz"
set "CFG_BACKUP_MTD5=mtd5_ubi.bin.gz"
set "CFG_MTD_PART0=spi0.0"
set "CFG_MTD_PART1=BL2"
set "CFG_MTD_PART2=u-boot-env"
set "CFG_MTD_PART3=Factory"
set "CFG_MTD_PART4=FIP"
set "CFG_MTD_PART5=ubi"
exit /b 0
