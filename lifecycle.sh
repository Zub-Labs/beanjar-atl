#!/bin/bash
# Sourced after BeanJar boot. Only use the disposable guest.
MID=io.github.sarahahzub.webosatl
smart=$MID.app.orgsmarttubebeta
vlc=$MID.app.orgvideolanvlc
root=/media/developer/apps/usr/palm/applications
m=$root/$MID
sam=luna://com.webos.applicationManager
api=http://127.0.0.1:8792
check_guest() { gsh true >/dev/null || { res failure guest_unreachable; exit 1; }; }
call_app() {
    gsh "luna-send -n 1 $1 '{\"id\":\"$2\"}'" | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 print("ok" if d.get("returnValue") else int(d.get("errorCode",-1)))
except Exception: print("unknown")'
}
registered() {
    gsh "luna-send -n 1 $sam/dev/listApps '{}'" | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 assert d.get("returnValue") and isinstance(d["apps"],list)
 print("yes" if any(a.get("id")==sys.argv[1] for a in d["apps"]) else "no")
except Exception: print("unknown")' "$1"
}
disk() { gsh "if test -d $root/$1; then echo yes; else echo no; fi" | grep -xE 'yes|no' || echo unknown; }
close_app() { call_app "$sam/closeByAppId" "$1" >/dev/null; sleep 6; }
wait_page() {
    local i
    for i in {1..18}; do
        sleep 5
        gsh "curl -sm 6 -o /dev/null -w '%{http_code}' $api/" | grep -qx 200 && return 0
    done
    return 1
}
check_guest
res release "$(gsh 'head -1 /etc/starfish-release' | cut -c1-100)"
res arch "$(gsh 'uname -m')"
npm install -g --silent @webos-tools/cli >/tmp/npm.log 2>&1 || { res failure cli;exit 1; }
timeout 5400 beanjar vnc start tv1 >/tmp/vnc.log 2>&1 &
sleep 15
timeout 90 beanjar screensaver stop tv1 --json >/dev/null 2>&1
press HOME
sleep 8
# A marker-only exercise. Never launch the manager or install user APKs.
helper=$MID.clean
ar p /w/manager.ipk data.tar.gz |tar xzO --wildcards '*/bin/clean.ipk' >/w/clean.ipk || exit 1
for pkg in manager clean; do
    timeout 600 beanjar ares-install -d tv1 /w/$pkg.ipk >/tmp/install.log 2>&1
    res "$pkg-install" "$?"
done
sleep 10
probe() {
    res "$1-marker" "$(gsh "luna-send -n 1 -w 8000 luna://com.palm.db/find '{\"query\":{\"from\":\"$MID.service.alive:1\"}}'" |head -c300)"
    res "$1-helper" "$(registered "$helper")"
    gsh "luna-send -n 1 -w 8000 luna://com.palm.activitymanager/list '{\"details\":true}'" | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 print("activity list",d.get("returnValue"),len(d.get("activities",[])))
 for a in d.get("activities",[]):
  if "webosatl" in str(a): print(str(a)[:1200])
except Exception: print("no activity response")'
}
service() { gsh "luna-send -n 1 -w 30000 luna://$1.service/$2 '{}'" |head -c800; }
gsh "ls -l /media/developer/apps/usr/palm/services/$MID.service/;node --version;ls /var/log/ |head -50"
gsh_in "cat >>/media/developer/apps/usr/palm/services/$helper.service/service.js" </w/trace.js || exit 1
gsh_in "cat >>/media/developer/apps/usr/palm/services/$MID.service/service.js" < <(sed "/^var pub0/,$ d" /w/trace.js) || exit 1
for target in "$MID" "$helper";do gsh "echo 'setTimeout(function(){ console.log(\"BJ timer expired\"); },30000);' >>/media/developer/apps/usr/palm/services/$target.service/service.js";done
res marker-arm "$(service "$MID" arm)"
sleep 3;res retry-marker "$(service "$MID" arm)"
res helper-arm "$(service "$helper" arm)"
sleep 3;res retry-helper "$(service "$helper" arm)"
sleep 10
probe before
res remove "$(call_app luna://com.webos.appInstallService/dev/remove "$MID")"
sleep 30
probe after
if [ "$(registered "$helper")" = yes ]; then
    res manual-trigger "$(service "$helper" fired)"
    sleep 20
    probe manual
fi
gsh "grep -ahiE 'webosatl[.](clean|service)|clean: |LSHub|SIG[A-Z]+|node|node:|crash|BJ |segfault|service.js|TypeError|nodejs|uncaught exception|Cannot find module' /var/log/messages /var/log/legacy-log 2>/dev/null |grep -vE '[m]ount:|\x2emount' |tail -180 |cut -c1-420" |grep -Eiv 'pin|token|cookie|secret|password'
res sequence complete
