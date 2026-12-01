#!/bin/sh
# Установка плагина Zabbix 4.5.5 (совместим с Grafana 11.2) в Grafana.
set -eu
D=/mnt/c/Users/zalof/Projects/Programming/itmo-acn/lab_2/scripts/wsl-docker.sh
PLUGIN=/mnt/c/Users/zalof/AppData/Local/Temp/zabbix-plugin-455/alexanderzobnin-zabbix-app

sh "$D" exec grafana rm -rf /var/lib/grafana/plugins/alexanderzobnin-zabbix-app
sh "$D" cp "$PLUGIN" grafana:/var/lib/grafana/plugins/alexanderzobnin-zabbix-app
sh "$D" restart grafana
sh "$D" exec grafana ls /var/lib/grafana/plugins/alexanderzobnin-zabbix-app | head -5
