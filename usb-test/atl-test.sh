#!/bin/bash
set -euo pipefail
[[ $FILEID =~ ^[a-zA-Z0-9_-]+$ ]]
[[ $KERNEL = x86-64 || $KERNEL = arm64 ]]
mkdir -p out/evidence
fetch() {
    curl --retry 4 --retry-all-errors -fsSL --max-time 600 -o "$1" "$2"
    echo "$3  $1" | sha256sum -c -
}
base=https://github.com/Zub-Labs/beanjar-atl/releases/download/usb-test-241
fetch upgrade.ipk "$base/io.github.sarahahzub.webosatl_0.2.241_arm.ipk" e09d154259d5c1231e1bc17e12b85e5cf1ad9d14eed9a6b779e079256ea6adf5
fetch helper.ipk "https://github.com/Zub-Labs/beanjar-atl/releases/download/usb-helper-0.4.7/io.github.sarahahzub.atlstorage_0.4.7_all.ipk" 07e1f81b9cdaba0d32e677603f12b60021e8daf5a630ca33ee5b7e4fb45b70a6
ar p helper.ipk data.tar.gz | tar xzO --wildcards '*/installer.js' >installer.js
node -e 'global.window=global;require("./installer.js");process.stdout.write("#!/bin/sh\n"+atlSetup+" \"$@\"\n")' >cmd
fetch run.sh https://raw.githubusercontent.com/sarahahzub/beanjar-runner/916823ed522883f0cfb4f386564f1776ec563c97/run.sh 4ac0c4a33ef62786e3c4c206620cec78eb27b9674f2408e40d99deb824850925
fetch manager.ipk https://github.com/sarahahzub/WebOS-ATL/releases/download/v0.2.235/io.github.sarahahzub.webosatl_0.2.235_arm.ipk 24965463a586836e2456f02ba175953c13b73acaa143d814abd74ef905251a32
fetch smart.apk https://github.com/yuliskov/SmartTube/releases/download/32.93/SmartTube_beta_32.93_armeabi-v7a.apk f7b75bee44b006e653a3f006cfaa293c523a6a414219c46651326f76e821f94d
fetch vlc.apk https://download.videolan.org/pub/videolan/vlc-android/3.7.1/VLC-Android-3.7.1-armeabi-v7a.apk a6a7f940e4bd190c9a70f3f0dc97c1c402c10200af20edac7a1d452b24abd8a0
for attempt in 1 2 3; do
curl --retry 3 -fsSL --max-time 1500 -o firmware.zip "https://gscs-b2c.lge.com/downloadFile?fileId=$FILEID"
    if unzip -Z1 firmware.zip | grep -Ei '[.]epk$'; then break; fi
    test "$attempt" -lt 3 || exit 1
    sleep 30
done
# Reuse only the VM setup and boot sequence from the pinned public runner.
sed -i '/^if .*booted.* = brave /,$d;s/binutils procps/binutils fdisk e2fsprogs procps/;s/timeout 300 /timeout 900 /;s/timeout 1000 /timeout 2200 /' run.sh
grep -q '^shot booted' run.sh
sed -i '/^timeout 600 beanjar start/i source /w/disk.sh' run.sh
echo '[ -n "$booted" ] || exit 1; source /w/lifecycle.sh' >>run.sh
sudo docker run --rm --privileged --device /dev/kvm -v "$PWD:/w" -e KERNEL="$KERNEL" -e EXPECTED="$EXPECTED" \
    -e OUT=/w/out -e FW_ZIP=/w/firmware.zip -e BOOT_MIN=50 debian:trixie bash /w/run.sh
grep -q '^sequence=complete' out/results.txt
