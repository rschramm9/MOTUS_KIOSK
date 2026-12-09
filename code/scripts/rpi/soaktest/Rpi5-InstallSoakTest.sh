#!/bin/bash
set -euo pipefail
[[ $(id -un) == admin ]] || { echo 'Run as admin'; exit 1; }
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config || exit 1
sudo visudo -cf Rpi5-Soak.sudoers
sudo install -o root -g root -m 0755 Rpi5-SoakDiagnostics /usr/local/sbin/Rpi5-SoakDiagnostics
sudo install -o root -g root -m 0440 Rpi5-Soak.sudoers /etc/sudoers.d/motus-soak
sudo visudo -c
mkdir -p ~/soaktest
install -m 0755 Rpi5-SoakTest.sh ~/soaktest/Rpi5-SoakTest.sh
sudo -K
sudo -n -k /usr/local/sbin/Rpi5-SoakDiagnostics
~/soaktest/Rpi5-SoakTest.sh
echo 'No cron job installed. Schedule only when starting qualification.'
