# Podkop

## Пункт 8 — Установка и настройка Podkop

Модуль работает с OpenWrt по SSH (беспарольный root или пароль root из DPAPI). Ссылка подписки VLESS ALGA VPN запрашивается открыто, хранится только в DPAPI и не выводится в логах.

Шаги:

1. Проверка SSH, вывод версии OpenWrt и архитектуры (`uname -m`).
2. Если Podkop уже установлен (`/etc/init.d/podkop` или команда `podkop`), upstream-installer пропускается. Иначе используется проверенный скрипт `itdoginfo/podkop`.
3. Применяются проверенные UCI-параметры `podkop.settings` и `podkop.main`, включая `dns_type=doh`, DNS `9.9.9.9`, bootstrap `9.9.9.11`, `dont_touch_dhcp=1`, списки и community lists.
4. Ссылка сохраняется в `/root/sub_link` с правами 600, запускается проверенный updater `podkop_urltest_proxy_links_updater`.
5. Настраивается dnsmasq: `noresolv=1`, `cachesize=0`, серверы `127.0.0.42` и `/*.ufanet.ru/79.140.16.5`, `uci commit dhcp`, перезапуск dnsmasq.
6. Проверяются `podkop.settings.dns_type`, `dhcp.@dnsmasq[0].noresolv`, наличие `127.0.0.42`, права `/root/sub_link`, процесс dnsmasq и наличие init-скрипта Podkop.

Повторный запуск не удаляет существующие настройки: поля задаются детерминированно, списки пересоздаются через `uci delete`/`add_list`.

В полном комплексе шаг Podkop выполняется только при `CFG_INSTALL_PODKOP=1`; тогда же запрашивается ссылка подписки.
