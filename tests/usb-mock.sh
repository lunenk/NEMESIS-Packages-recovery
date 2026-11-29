#!/usr/bin/env bash
# Mock unit + USB for usb/NEMESIS.sh: needs Linux, mksh, gcc. Run: bash tests/usb-mock.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { if eval "$2"; then echo "  ok   $1"; else echo "  FAIL $1"; fail=1; fi; }
setup() {
    T=$(mktemp -d); U=$T/usb; D=$T/data; M=$T/mock
    mkdir -p $U/bin/x86_64 $D/apps $D/queue $M
    gcc -O2 -o $U/bin/x86_64/registry-write $R/src/registry-write.c || exit 1
    sed -e "s#^root=/data/nemesis#root=$D#" -e "s#/data/local/tmp/#$T/tmp-#" -e "s#/system/bin/sh#$(which mksh)#" $R/usb/NEMESIS.sh > $U/NEMESIS.sh
    : > $T/queue-list
    cat > $M/nemesis <<M
#!/bin/sh
case "\$1" in
 version) echo 1.17.2 ;;
 queue) case "\$2" in
   list) cat $T/queue-list ;;
   uninstall) grep -q "^\$3|" $D/packages.db || { echo "not installed: \$3" >&2; exit 1; }
              [ -e $D/queue/job.lock ] && flock -n $D/queue/job.lock true || { echo locked >&2; exit 9; }
              echo "\$3" >> $T/uninstalled; echo "queued 1 \$3" ;;
 esac ;;
esac
M
    printf '#!/bin/sh\necho x86_64\n' > $M/getprop
    printf '#!/bin/sh\n[ "$2" = com.orphan.app ] && echo package:/data/app/x.apk\nexit 0\n' > $M/pm
    chmod +x $M/*
    PATH=$M:$PATH
}
mkpkg() { mkdir -p $D/apps/$1; printf '[nemesis]\nid=%s\nname=%s\npackage-version=1.0\nversion=2.0\ntype=tool\n%s' $1 "$2" "${4:-}" > $D/apps/$1/NEMESIS.data; [ "${3:-payload}" = payload ] && echo x > $D/apps/$1/payload; true; }
scan() { (cd $U && mksh ./NEMESIS.sh); rc=$?; }
apply() { (cd $U && mksh ./NEMESIS.sh); rc=$?; }
pick() { sed -i "s/^# $2\$/$2/" $U/$1; }
echo "case 1: stale row removal, orphan cleanup, recovery together"
setup
printf 'kept.pkg|Kept|0|tool\nghost.a|Ghost A|0|tool\nusb-handler|USB|1|core\nghost.b|Ghost B|0|\nhmgapi|HMG-API|0|api\n' > $D/packages.db
mkpkg kept.pkg Kept payload $'[app.0]\nkind=apk\npackage=com.kept.app\n'
mkpkg usb-handler USB
mkpkg orphan.one "Orphan One" payload $'[app.0]\nkind=apk\npackage=com.orphan.app\n'
mkpkg orphan.desc "Orphan Desc" none
mkpkg orphan.shared "Orphan Shared" payload $'[app.0]\nkind=apk\npackage=com.kept.app\n'
mkpkg back.one "Back One"
mkpkg nemesis.extra "NEMESIS extra"
scan
check "scan rc 0" '[ $rc = 0 ]'
check "remove.txt lists ghost.a, ghost.b only" '[ "$(grep -E "^# [a-z][a-z0-9._-]*$" $U/remove.txt | tr "\n" " ")" = "# ghost.a # ghost.b " ]'
check "hmgapi stale row is never offered" '! grep -q hmgapi $U/remove.txt $U/uninstall.txt $U/allow.txt'
check "nemesis.* folder is never offered for uninstall" '! grep -q nemesis.extra $U/uninstall.txt'
check "uninstall.txt lists back.one orphan.desc orphan.one" '[ "$(grep -E "^# [a-z][a-z0-9._-]*$" $U/uninstall.txt | sort | tr "\n" " ")" = "# back.one # orphan.desc # orphan.one " ]'
check "shared-app orphan excluded with reason" 'grep -q "com.kept.app" $U/NEMESIS-installed-packages.txt && ! grep -q orphan.shared $U/uninstall.txt'
pick remove.txt ghost.a; pick uninstall.txt orphan.one; pick uninstall.txt orphan.desc; pick allow.txt back.one
cp $D/packages.db $T/before.db
apply; cat $U/NEMESIS-recovery-result.txt | sed 's/^/    | /'
check "apply rc 0" '[ $rc = 0 ]'
check "db = old rows minus ghost.a + back.one + orphans" '[ "$(cat $D/packages.db)" = "$(printf "kept.pkg|Kept|0|tool\nusb-handler|USB|1|core\nghost.b|Ghost B|0|\nhmgapi|HMG-API|0|api\nback.one|Back One|0|tool\norphan.desc|Orphan Desc|0|tool\norphan.one|Orphan One|0|tool")" ]'
check "queued uninstall only for orphans" '[ "$(sort $T/uninstalled | tr "\n" " ")" = "orphan.desc orphan.one " ]'
check "backup equals old db" 'cmp -s $U/NEMESIS-packages-before-recovery-1.db $T/before.db'
check "lists reset (all commented)" '! grep -qv "^#" $U/allow.txt $U/remove.txt $U/uninstall.txt'
rm -rf $T

echo "case 2: tampered remove.txt (non-candidate, protected)"
setup
printf 'kept.pkg|Kept|0|tool\nhmgapi|HMG-API|0|api\n' > $D/packages.db
mkpkg kept.pkg Kept
scan
echo hmgapi >> $U/remove.txt; cp $D/packages.db $T/before.db
apply
check "refused" '[ $rc != 0 ] && grep -q "후보에 없는 ID: hmgapi" $U/NEMESIS-recovery-result.txt'
check "db untouched" 'cmp -s $D/packages.db $T/before.db'
echo kept.pkg > $U/remove.txt; apply
check "registered row with folder refused" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db'
echo kept.pkg > $U/uninstall.txt; : > $U/remove.txt; apply
check "registered package refused for uninstall" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db && [ ! -e $T/uninstalled ]'
rm -rf $T

echo "case 3: same ID in allow.txt and uninstall.txt"
setup
printf 'kept.pkg|Kept|0|tool\n' > $D/packages.db
mkpkg kept.pkg Kept; mkpkg orphan.one "Orphan One"
scan; pick allow.txt orphan.one; pick uninstall.txt orphan.one; cp $D/packages.db $T/before.db
apply
check "refused, db untouched" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db'
rm -rf $T

echo "case 4: state changed after scan"
setup
printf 'kept.pkg|Kept|0|tool\nghost.a|Ghost A|0|tool\n' > $D/packages.db
mkpkg kept.pkg Kept
scan; pick remove.txt ghost.a
mkpkg ghost.a "Ghost A"   # folder came back
cp $D/packages.db $T/before.db
apply
check "stopped and db untouched" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db && grep -q "승인 목록을 초기화" $U/NEMESIS-recovery-result.txt'
rm -rf $T

echo "case 5: registry missing entirely -> no cleanup offered, recovery still works"
setup
mkpkg orphan.one "Orphan One"
scan
check "uninstall.txt has no ids" '! grep -q "^# orphan" $U/uninstall.txt'
check "allow.txt offers recovery" 'grep -q "^# orphan.one" $U/allow.txt'
pick allow.txt orphan.one; apply
check "recovered" '[ $rc = 0 ] && [ "$(cat $D/packages.db)" = "orphan.one|Orphan One|0|tool" ]'
rm -rf $T

echo "case 6: no trailing newline, remove last row and all rows"
setup
printf 'kept.pkg|Kept|0|tool\nghost.a|Ghost A|0|tool' > $D/packages.db
mkpkg kept.pkg Kept
scan; pick remove.txt ghost.a; apply
check "last row removed" '[ $rc = 0 ] && [ "$(cat $D/packages.db)" = "kept.pkg|Kept|0|tool" ]'
rm -rf $D/apps/kept.pkg
scan; pick remove.txt kept.pkg; apply
check "all rows removed -> empty db" '[ $rc = 0 ] && [ -f $D/packages.db ] && [ ! -s $D/packages.db ]'
rm -rf $T

echo "case 6b: stale rows with service or LivePatch records are not offered"
setup
printf 'kept.pkg|Kept|0|tool\nghost.svc|Ghost Svc|0|tool\nghost.lp|Ghost LP|0|tool\nghost.prop|Ghost Prop|0|tool\nghost.free|Ghost Free|0|tool\n' > $D/packages.db
mkpkg kept.pkg Kept
printf 'ghost.svc/daemon|restart|%s/apps/ghost.svc/d.sh\n' $D > $D/services.db
mkdir -p $D/livepatch/pkg/ghost.lp; printf 'ro.x|1|ghost.prop\n' > $D/livepatch/props
scan
check "only ghost.free offered" '[ "$(grep -E "^# [a-z][a-z0-9._-]*$" $U/remove.txt | tr "\n" " ")" = "# ghost.free " ]'
check "report tells to uninstall in Manager" '[ "$(grep -c "매니저에서 Uninstall" $U/NEMESIS-installed-packages.txt)" = 3 ]'
echo ghost.svc >> $U/remove.txt; cp $D/packages.db $T/before.db; apply
check "forced ghost.svc refused" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db'
rm -rf $T

echo "case 7: old-style USB (allow.txt only) still recovers"
setup
printf 'kept.pkg|Kept|0|tool' > $D/packages.db
mkpkg kept.pkg Kept; mkpkg orphan.one "Orphan One"
scan; rm $U/remove.txt $U/uninstall.txt; pick allow.txt orphan.one; apply
check "recovered with newline join" '[ $rc = 0 ] && [ "$(cat $D/packages.db)" = "$(printf "kept.pkg|Kept|0|tool\norphan.one|Orphan One|0|tool")" ]'
rm -rf $T

echo "case 8: queue busy"
setup
printf 'kept.pkg|Kept|0|tool\nghost.a|Ghost A|0|tool\n' > $D/packages.db
mkpkg kept.pkg Kept
scan; pick remove.txt ghost.a; echo "1 install x queued" > $T/queue-list; cp $D/packages.db $T/before.db
apply
check "refused, db untouched" '[ $rc != 0 ] && cmp -s $D/packages.db $T/before.db'
rm -rf $T
echo; [ $fail = 0 ] && echo ALL PASS || echo SOME FAILED
[ $fail = 0 ]
