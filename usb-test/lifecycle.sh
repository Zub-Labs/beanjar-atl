#!/bin/bash
# Sourced after BeanJar boot. Only use the disposable guest.
MID=io.github.sarahahzub.webosatl
smart=$MID.app.orgsmarttubebeta
vlc=$MID.app.orgvideolanvlc
root=/media/developer/apps/usr/palm/applications
m=$root/$MID
sam=luna://com.webos.applicationManager
api=http://127.0.0.1:8792
check_guest() {
    local i
    for i in 1 2 3 4; do
        gsh true >/dev/null && return 0
        res "guest_retry_$i" "$(vmstat_line)"
        pgrep -f 'qemu-system-' >/dev/null || break
        sleep 15
    done
    if pgrep -f 'qemu-system-' >/dev/null; then res failure guest_unreachable
    else res failure qemu_exited; fi
    exit 1
}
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
release=$(gsh 'head -1 /etc/starfish-release' | cut -c1-100)
res release "$release"
[[ $release == *"release ${EXPECTED#webOS-}-"* ]] || { res failure unexpected_firmware; exit 1; }
res arch "$(gsh 'uname -m')"
fail(){ res failure "$1"; exit 1; }
usb=/tmp/usb/atl-store
npm install -g --silent @webos-tools/cli >/tmp/npm.log 2>&1 || { res failure cli;exit 1; }
sleep 15
timeout 90 beanjar screensaver stop tv1 --json >/dev/null 2>&1
press HOME
sleep 8
for attempt in 1 2; do
    timeout 900 beanjar ares-install -d tv1 /w/manager.ipk >/tmp/install.log 2>&1
    res install_rc_$attempt "$?"
    tail -6 /tmp/install.log | cut -c1-140
    check_guest
    for i in {1..18}; do
        sleep 10
        reg=$(registered "$MID")
        [ "$reg" = yes ] && break
        [ "$i" = 2 ] && [ "$reg" = unknown ] && break
    done
    res manager_registry_$attempt "$reg"
    res manager_disk_$attempt "$(disk "$MID")"
    result=$(call_app "$sam/launch" "$MID")
    res manager_launch_$attempt "$result"
    if [ "$result" = -101 ]; then gsh "luna-send -n 1 $sam/dev/listApps '{}' | wc -c; ls -l $m/appinfo.json; grep -i webosatl /var/log/messages | tail -8 | cut -c1-230";fi
    [ "$result" = -101 ] || break
    check_guest
    res info_$attempt "$(call_app "$sam/getAppInfo" "$MID")"
done
if ! wait_page; then
    res first_http unavailable
    gsh "ls -ld $m $m/run /var/palm/jail/$MID; df -h | head -14; grep -iE 'failed|error|fatal' $m/run/nrmgr.log 2>/dev/null | tail -4 | cut -c1-140"
    close_app "$MID"
    # SAM can miss install events in BeanJar. Never restart services on a TV.
    if [ "$(registered "$MID")" = no ] && [ "$(disk "$MID")" = yes ]; then
        gsh 'test -e /var/luna/preferences/devmode_enabled && systemctl restart sam.service' || fail guest_sam
        res guest_sam restarted
        sleep 45
        res registry_after_restart "$(registered "$MID")"
    fi
    res manager_retry "$(call_app "$sam/launch" "$MID")"
    wait_page || fail manager235_http
fi
res stock_http 200
gsh "umask 077;curl -sm 15 -o /dev/null -w '%{http_code}' -c /tmp/bjcookie --data-urlencode pin=\$(cat $m/run/pin) $api/pin" | grep -qx 303 || { res failure login;exit 1; }
idle() {
    gsh "curl -sm 10 -b /tmp/bjcookie $api/api/state" | python3 -c 'import sys,json;sys.exit(json.load(sys.stdin).get("busy")!="")' 2>/dev/null
}
upload() {
    local name=$1 app=$2 rc i trial state deadline
    gsh_in "mkdir -p /media/developer/temp && cat >/media/developer/temp/bj.apk" <"/w/$name.apk" >/dev/null || return 1
    for trial in 1 2; do
        for i in {1..60}; do idle && break; sleep 5; done
        idle || return 1
        rc=$(gshl "curl -sm 2100 -X POST --data-binary @/media/developer/temp/bj.apk -b /tmp/bjcookie '$api/api/upload?name=$name.apk'" | python3 -c '
import sys,json
try:
 d=json.load(sys.stdin)
 print("accepted" if d.get("ok") else "busy" if "busy" in d.get("msg","") else "rejected")
except Exception: print("unknown")')
        res "$name-upload-$trial" "$rc"
        [ "$rc" = busy ] || break
        sleep 10
    done
    deadline=$((SECONDS+1200))
    i=0
    while (( SECONDS < deadline )); do
        state=$(gsh "curl -sm 30 -b /tmp/bjcookie $api/api/state" | python3 -c '
import sys,json
try:
 busy=json.load(sys.stdin)["busy"]
 print("idle" if busy=="" else "busy")
except Exception: print("no_reply")')
        if [ "$state" = idle ] && [ "$(disk "$app")" = yes ] && [ "$(registered "$app")" = yes ]; then return 0; fi
        if (( i%6==0 )); then
            check_guest
            res "$name-wait-$i" "manager=$state disk=$(disk "$app") registry=$(registered "$app")"
        fi
        i=$((i+1))
        sleep 5
    done
    return 1
}
for name in smart vlc; do
    check_guest
    if [ "$name" = smart ]; then app=$smart; else app=$vlc; fi
    if upload "$name" "$app"; then res "$name-install" verified; else
        res "$name-registry" "$(registered "$app")"
        res "$name-disk" "$(disk "$app")"
        check_guest
        res failure "$name-install"; exit 1
    fi
done
gsh 'rm -f /tmp/bjcookie /media/developer/temp/bj.apk' >/dev/null
close_app "$MID"
test_app() {
    local name=$1 app=$2 d=$root/$2/run i stable=0 state frame=0 pic
    local start=$SECONDS procs misses=0
    res "$name-launch" "$(call_app "$sam/launch" "$app")"
    for i in {1..110}; do
        sleep 5
        state=$(fg)
        if (( i%5==0 )); then
            procs=$(gsh "uid=\$(stat -c %u /var/palm/jail/$app) && ps -eo uid,pid,comm | awk -v uid=\$uid '\$1==uid{print \$2,\$3}'" | tr '\n' ' ')
            res "$name-poll-$i" "t=$((SECONDS-start)) fg=$state processes=$procs"
            gsh "wc -c $d/app.log; grep -ac 'dex2oat' $d/app.log; du -sk $d/home/.cache/art/arm 2>/dev/null" | head -4
            if [ -z "$procs" ] && [ "$state" != "$app" ];then
                misses=$((misses+1))
                if (( i>=25 && misses>=2 ));then check_guest; break; fi
            else
                misses=0
            fi
        fi
        if [ "$state" = "$app" ]; then
            if [ "$frame" = 0 ] && gsh "grep -q 'frame .* drawn by Skia' $d/app.log" >/dev/null; then
                frame=$i
                res "$name-frame-poll" "$i"
                res "$name-frame-seconds" "$((SECONDS-start))"
            fi
            if [ "$frame" != 0 ]; then stable=$((stable+1)); fi
        else
            stable=0
            :
        fi
        if [ "$stable" -ge 4 ]; then
            shot "$name" >/dev/null
            pic=$(find "$OUT/shots" -name "*-$name.png" | head -1)
            if [ "$(fg)" = "$app" ]; then
                [ -s "$pic" ] && cp "$pic" "$OUT/evidence/$name.png"
                res "$name-status" foreground_after_frame
                return 0
            fi
            break
        fi
    done
    res "$name-status" unverified
    res "$name-fatal-lines" "$(gsh "grep -cE 'SIGSEGV|SIGABRT|FATAL|undefined symbol|OutOfMemory' $d/app.log 2>/dev/null" | grep -xE '[0-9]+')"
    return 1
}
frames_ok=yes
pair(){
    local stage=$1 name app
    for name in ${2:-smart vlc}; do
        if [ "$name" = smart ]; then app=$smart; else app=$vlc; fi
        gsh "if test -f $root/$app/run/app.log; then mv $root/$app/run/app.log /tmp/$stage-$name.old; fi" || fail rotate
        if ! test_app "$stage-$name" "$app"; then
            res "$stage-$name-fg" "$(fg)"
            gsh "tail -35 $root/$app/run/app.log | cut -c1-180; df -h /media/developer; cat /proc/meminfo | head -6"
            gsh "j=/var/palm/jail/$app; grep -F \$j/tmp /proc/self/mountinfo | head -12; stat -c '%u %g %a %d:%i %n' \$j $root/$app/bin/run.sh $root/$app/run \$j/tmp/usb \$j$usb/runtime/AppRun \$j$usb/apps/$app/private/.ready $usb/apps/$app/private/.ready; ls -la $root/$app/run|head -18"
            gsh "ls -ld $root/$app/run/private /var/palm/jail/$app; grep -iaE 'fatal|abort|error|cannot|failure' $root/$app/run/app.log | tail -4 | cut -c1-140"
            close_app "$app"
            gsh "if test -f $root/$app/run/app.log; then mv $root/$app/run/app.log /tmp/$stage-$name.retry; fi" || fail rotate
            test_app "$stage-$name-retry" "$app" || frames_ok=no
        fi
        close_app "$app"
    done
}
helper(){
    local j
    j=$(gshl "sh /tmp/usb-command $1 ${2:-}" | tail -1)
    printf '%s' "$j" | python3 -c 'import sys,json
d=json.load(sys.stdin)
print({k:d[k] for k in ("notice","error","online","runtime","image","moved","pending","queued","enabled","prepared") if k in d})
sys.exit("error" in d)' || {
        case "$j" in
            *"Unexpected jail USB directory"*) res mount_issue parent_identity ;;
            *"Unsafe jail mount target"*) res mount_issue target ;;
            *"Unexpected jail volume"*) res mount_issue foreign_volume ;;
            *"USB invisible"*) res mount_issue not_visible ;;
            *"Jail USB mount failed"*) res mount_issue syscall ;;
            *"close "*|*"Close ATL"*) res mount_issue busy ;;
        esac
        fail "helper-$1"
    }
    reply=$j
}
verify(){
    helper status
    echo "$reply" | python3 -c 'import sys,json
d=json.load(sys.stdin)
assert d["online"] and d["runtime"] and d["enabled"] and d["moved"]==2 and not d["pending"] and d["queued"]==0' || fail "$1-state"
    gsh "set -e; grep -q ' $usb ext4 ' /proc/mounts
    test \"\$(stat -c %d:%i $m/rt/)\" = \"\$(stat -c %d:%i $usb/runtime)\"
    grep -Fq 'atl32-v0.2.$1-' $usb/runtime/IMAGE
    for a in $smart $vlc;do
      test \"\$(readlink $root/\$a/app.apk)\" = $usb/apps/\$a/payload/app.apk && test -s $root/\$a/app.apk || exit 1
    done" || fail "$1-links"
    res "storage-$1" verified
    # Record what the app jail sees separately from the host link check.
    local a j visible
    for a in "$smart" "$vlc"; do
        j=/var/palm/jail/$a
        if gsh "test -x $j$usb/runtime/AppRun && test -f $j$usb/apps/$a/private/.ready && test \"\$(stat -c %d:%i $j$usb)\" = \"\$(stat -c %d:%i $usb)\"" >/dev/null; then
            visible=yes
        else
            visible=no
        fi
        res "jail-$1-${a##*.}" "$visible"
    done
}
pair internal
# Hot plug after startup to avoid changing boot-time media and app discovery.
qmp '{"execute":"device_add","arguments":{"driver":"usb-storage","bus":"usb-bus.0","drive":"atlstick","id":"testusb"}}' || fail hotplug
sleep 15
# Prepare the empty developer mount alias and Homebrew boot directory in this VM only.
gsh 'set -e
umask 022
ls -l /sys/class/block/sd* || :
df -h /media/developer || :
mkdir -p /var/lib/webosbrew/init.d /mnt/lg/appstore/developer
if [ "$(stat -c %d:%i /mnt/lg/appstore/developer)" != "$(stat -c %d:%i /media/developer)" ]; then
  mount -o bind /media/developer /mnt/lg/appstore/developer
  echo developer_alias_added
fi
stat -c "%u:%a %n" /mnt/lg/appstore /var/lib/webosbrew /var/lib/webosbrew/init.d
blkid /dev/sda1 || :
' || fail guest_layout
gsh_in 'umask 077; cat >/tmp/usb-command' </w/cmd || fail command
gsh "grep -E ' /tmp/usb | /var/palm/jail/[^ ]+/tmp/usb ' /proc/self/mountinfo | head -18"
timeout 600 beanjar ares-install -d tv1 /w/helper.ipk >/tmp/helper.log 2>&1 || fail helper_install
sleep 10
gsh "stat -c '%u:%g %n' /var/palm/jail/$MID*; ls -l /sys/class/block/sd*; blkid /dev/sda1" || fail usb_device
# Old SAM builds can acknowledge close before the UID has exited.
# Wait for the real helper to clear its busy notice, never bypass the guard.
for attempt in {1..12}; do
    helper status
    [[ $reply == *"Close ATL and all Android apps first."* ]] || break
    res "waiting_for_idle_$attempt" yes
    if (( attempt == 1 || attempt == 6 )); then
        for a in "$smart" "$vlc" "$MID"; do close_app "$a"; done
    fi
    sleep 10
done
[[ $reply != *"Close ATL and all Android apps first."* ]] || fail apps_still_active
choice=$(echo "$reply"|python3 -c 'import json,sys,re
o,=json.load(sys.stdin)["options"]
assert o["ready"] and not o["format"] and o["label"].startswith("/dev/sda1 ") and re.fullmatch("[0-9a-f]{74}",o["token"])
print(o["token"])') || fail usb_preflight
helper runtime "$choice"
helper sync
verify 235
pair usb235
helper prepareUpdate
gsh "test -d $m/rt && test ! -L $m/rt && test -s $usb/runtime/IMAGE" || fail prepare_update
helper cancelUpdate
verify 235
helper prepareUpdate
res preparation_and_cancel verified
for trial in 1 2; do
    gsh "df -h /mnt/lg/appstore; cat $m/rt/IMAGE"
    timeout 900 beanjar ares-install -d tv1 /w/upgrade.ipk >/tmp/upgrade.log 2>&1
    res upgrade_rc_$trial "$?"
    tail -8 /tmp/upgrade.log | cut -c1-200
    check_guest
    sleep 20
    if gsh "grep -q 'v0.2.240-' $m/rt/IMAGE"; then break; fi
    gsh "ls -ld $m/rt; grep -i webosatl /var/log/messages | tail -8 | cut -c1-200"
    sleep 15
done
gsh "grep -q 'v0.2.240-' $m/rt/IMAGE" || fail upgrade_install
sleep 15
helper sync
verify 240
# Keep webOS 5 in the original order. On 6, separate cold startup from reinstallation.
if gsh "grep -q 'release 6[.]5' /etc/starfish-release"; then
    pair before_reinstall vlc
fi
# IPK 241 uses the unchanged runtime 240. Check the installed manager separately.
gsh "grep -Eq '\"version\"[[:space:]]*:[[:space:]]*\"0[.]2[.]241\"' $m/appinfo.json" || fail manager_version
res manager241_launch "$(call_app "$sam/launch" "$MID")"
wait_page || fail manager241_http
res manager241_http 200
gsh "umask 077;curl -sm 15 -o /dev/null -w '%{http_code}' -c /tmp/bjcookie --data-urlencode pin=\$(cat $m/run/pin) $api/pin" | grep -qx 303 || { res failure login;exit 1; }
cache_probe(){
    gsh "ls -ld $root/$vlc/run/home/.cache/art/arm $usb/apps/$vlc/private/home/.cache/art; cat $root/$vlc/run/home/.cache/art/arm/.atl-prep 2>/dev/null; du -sk $root/$vlc/run/home/.cache/art/arm; sha256sum $usb/apps/$vlc/payload/app.apk"
}
cache_probe
old=$(gsh "stat -c %i $usb/apps/$vlc/payload/app.apk") || fail stat
gshl "curl -sm 300 -b /tmp/bjcookie --data '{\"id\":\"$vlc\"}' $api/api/rebuild" | python3 -c 'import json,sys; assert json.load(sys.stdin)["ok"]' || fail queue
for i in {1..60}; do
    if idle && gsh "test -s $usb/updates/$vlc"; then break; fi
    sleep 5
done
gsh "test -s $usb/updates/$vlc" || fail queue_missing
close_app "$MID"
helper sync
verify 240
gsh "cd $usb/apps/$vlc/payload && test \$(stat -c %i app.apk) != $old && test \$(stat -c %i .previous.apk) = $old" || fail apk_swap
res vlc_reinstall verified
cache_probe
pair usb241
cache_probe
# Prove a manager refresh leaves the compiled files intact across launches.
cache_manifest(){
    gsh "cd $root/$vlc/run/home/.cache/art/arm && ls -in *.vdex *.dex 2>/dev/null | sort"
}
before=$(cache_manifest)
cache_result=verified
printf '%s\n' "$before" | grep -q vdex || cache_result=no_art_cache
res manager_reopen "$(call_app "$sam/launch" "$MID")"
wait_page || fail reopen_http
sleep 45
close_app "$MID"
after=$(cache_manifest)
[ "$before" = "$after" ] || cache_result=art_cache_changed
res retained_art_cache "$cache_result"
pair warm241 vlc
helper restoreApps
helper restoreRuntime
gsh "set -e; for f in $root/$smart/app.apk $root/$vlc/app.apk $m/rt;do test -e \$f && ! test -L \$f || exit 1; done" || fail restore
res restored verified
helper eject
gsh "if grep -q '/usb/atl-store ' /proc/mounts; then exit 1; fi" || fail stale_mount
res eject verified
pair internal241
res storage_sequence complete
[ "$cache_result" = verified ] || fail "$cache_result"
[ "$frames_ok" = yes ] || fail unverified_launch
res sequence complete
exit 0
