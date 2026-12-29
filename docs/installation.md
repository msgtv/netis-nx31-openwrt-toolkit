# Установка и подготовка

## Требования

- Windows 11, права администратора.
- Встроенный Windows PowerShell 5.1.
- Ethernet-кабель между компьютером и LAN-портом Netis NX31.
- Свободный каталог с допустимой длиной пути; пробелы и кириллица в пути поддерживаются.

## Запуск

1. Распакуйте проект целиком.
2. Проверьте `resources/Data/`, `resources/OpenSSH/`, `resources/tftpd/` и `resources/api/`.
3. Запустите `netis_nx31.bat` от имени администратора.
4. Выберите действие в меню.

Если запустить без прав администратора, `netis_nx31.bat` перезапускается с повышением прав. Старый `netis_nx31_full_setup.bat` запускает полный комплекс через новую точку входа.

## Проверка ресурсов

В `resources/Data/` должны находиться:

- `fip.bin`;
- `bl2.bin`;
- `openwrt-mediatek-filogic-netis_nx31-initramfs-recovery.itb`;
- `openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb`.

В `resources/OpenSSH/` находятся `ssh.exe`, `scp.exe`, `sshpass.exe`, `ssh-keygen.exe`, `ssh-keyscan.exe`.

Каталоги `resources/tftpd/` и `resources/Data/` должны оставаться соседними: `tftpd32.ini` использует относительные пути `.\Data` и `.\tftpd\`, а TFTP запускается с рабочим каталогом `resources/`.

## Секреты

Пароли администратора, Wi-Fi, подписки и root не хранятся в `config.bat`. Они запрашиваются скрыто и передаются между модулями через Windows DPAPI. Временные файлы удаляются при завершении сценария или ошибке.

## Логи и временные каталоги

`modules/common/init.bat` создаёт при необходимости:

- `backups/` — резервные копии;
- `logs/` и `logs/sessions/` — журналы;
- `temp/` — временные файлы.
