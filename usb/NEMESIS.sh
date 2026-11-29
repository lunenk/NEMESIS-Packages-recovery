#!/system/bin/sh
# Reads NEMESIS metadata, registry files and Android package status.
# The only output file is written to the USB working directory.
if [ "${1:-}" = guarded ]; then cd "${0%/*}" || exit 1; fi
report=NEMESIS-installed-packages.txt
root=/data/nemesis
usb=$PWD

# Android's mksh supplies print even on KitKat. -r preserves literal backslashes.
line() {
    print -r -- "$1"
}

tab=$(print -n -- '\t')
cr=$(print -n -- '\r')
trim() {
    value=$1
    while :; do
        case "$value" in ' '*|"$tab"*|"$cr"*) value=${value#?} ;; *) break ;; esac
    done
    while :; do
        case "$value" in *' '|*"$tab"|*"$cr") value=${value%?} ;; *) break ;; esac
    done
    line "$value"
}

valid_id() {
    case "$1" in ''|.*|-*|*..*|*[!A-Za-z0-9_.-]*) return 1 ;; esac
    [ "${#1}" -le 64 ]
}

# Parse only fields used in the report. Descriptor text is treated as data.
read_meta() {
    section= id= name= version= type= legacy_type= format= declared_apps=
    apk= component= kind=
    while IFS= read -r row || [ -n "$row" ]; do
        row=$(trim "$row")
        case "$row" in
            \[*\])
                record_app
                section=${row#\[}; section=${section%\]}
                apk= component= kind=
                ;;
            ''|'#'*|';'*) ;;
            *=*)
                key=$(trim "${row%%=*}")
                val=$(trim "${row#*=}")
                case "$val" in \"*\") val=${val#\"}; val=${val%\"} ;; esac
                case "$section:$key" in
                    nemesis:id) id=$val ;;
                    nemesis:name) name=$val ;;
                    nemesis:package-version) version=$val ;;
                    nemesis:version) format=$val ;;
                    nemesis:type) type=$val ;;
                    nemesis:types) legacy_type=$val ;;
                    app.*:kind) kind=$val ;;
                    app.*:package) apk=$val ;;
                    app.*:component) component=$val ;;
                esac
                ;;
        esac
    done <"$1"
    record_app
    case "$format" in ''|1.0) type=${legacy_type:-$type} ;; *) type=${type:-$legacy_type} ;; esac
}

record_app() {
    case "$section:$kind" in
        app.*:apk)
            package=${apk:-${component%%/*}}
            if valid_id "$package"; then declared_apps="$declared_apps $package"; fi
            ;;
    esac
}

report_install_evidence() {
    for android_id in $declared_apps; do
        apk_path=$(pm path "$android_id" 2>/dev/null)
        case "$apk_path" in
            package:*) line "    Android 앱 등록 확인: $android_id" ;;
            *) line "    Android 앱 등록 확인 불가: $android_id" ;;
        esac
    done
    [ -r "$root/services.db" ] || return 0
    while IFS='|' read -r service service_kind service_path other; do
        case "$service:$service_path" in
            "$id/"*:"$root/apps/$id/"*)
                case "$service_path" in *'/../'*|*'/./'*) continue ;; esac
                if [ -f "$service_path" ]; then line "    서비스 등록 및 파일 확인: $service"; fi
                ;;
        esac
    done <"$root/services.db"
}

inventory() {
    root=$1
    line "NEMESIS 설치 패키지 확인용"
    line "설치 폴더를 기준으로 이름과 버전을 조회했습니다. 기기 데이터 변경 없음."
    if [ ! -d "$root/apps" ] || [ ! -r "$root/apps" ] || [ ! -x "$root/apps" ]; then
        line "설치 폴더를 읽을 수 없습니다."
        return 1
    fi
    registry= ids='|' registry_state="등록 파일 없음"
    if [ -f "$root/packages.db" ]; then
        if registry=$(cat "$root/packages.db"); then
            registry_state="등록 행 없음"
            while IFS='|' read -r registered_id registered_name locked registered_type; do
                case "$locked" in 0|1)
                    if valid_id "$registered_id"; then
                        ids="$ids$registered_id|"
                        registry_state="등록 파일 있음"
                    fi
                    ;;
                esac
            done <<ROWS
$registry
ROWS
        else
            registry_state="등록 파일 읽기 실패"
        fi
    fi
    line "$registry_state"
    line ""
    # Android apps that registered packages declare. A left-over folder naming one of them is not cleaned,
    # since NEMESIS's uninstall would run pm uninstall on an app another package still uses.
    registered_apps=' '
    oldifs=$IFS; IFS='|'
    for registered_id in $ids; do
        IFS=$oldifs
        [ -n "$registered_id" ] && [ -f "$root/apps/$registered_id/NEMESIS.data" ] &&
            [ ! -L "$root/apps/$registered_id" ] && [ ! -L "$root/apps/$registered_id/NEMESIS.data" ] || continue
        read_meta "$root/apps/$registered_id/NEMESIS.data"
        registered_apps="$registered_apps$declared_apps "
    done
    IFS=$oldifs
    total=0
    for dir in "$root"/apps/*; do
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        folder=${dir##*/}
        if ! valid_id "$folder" || [ ! -f "$dir/NEMESIS.data" ] || [ -L "$dir/NEMESIS.data" ]; then
            line "확인 제외: $folder (패키지 정보 없음 또는 경로 형식 불일치)"
            continue
        fi
        read_meta "$dir/NEMESIS.data"
        if [ "$folder" != "$id" ]; then
            line "확인 제외: $folder (폴더와 패키지 ID 불일치)"
            continue
        fi
        # A descriptor alone may be a left-over. Require a second payload entry.
        payload=
        for entry in "$dir"/*; do
            if [ "$entry" != "$dir/NEMESIS.data" ] && [ -e "$entry" ] && [ ! -L "$entry" ]; then
                payload=1
                break
            fi
        done
        if [ -z "$payload" ]; then
            line "확인 제외: $folder (설치 파일 확인 불가)"
            case "$ids" in *"|$id|"*) ;; *) note_orphan || return 1 ;; esac
            continue
        fi
        total=$((total + 1))
        case "$ids" in
            *"|$id|"*) status="등록 있음" ;;
            *) case "$registry_state" in
                "등록 파일 읽기 실패") status="등록 상태 미확인" ;;
                *) status="등록 목록에 없음" ;;
            esac ;;
        esac
        line "$total. ${name:-$id} [$id] | 버전 ${version:-미기재} | ${type:-유형 미기재} | $status"
        report_install_evidence
        if [ "$status" = "등록 목록에 없음" ] && safe_field "${name:-$id}" 127 && safe_field "$type" 63; then
            case "$id" in usb-handler|nemesis.update-monitor|nemesis.core) locked=1 ;; *) locked=0 ;; esac
            line "$id|${name:-$id}|$locked|$type" >>"$candidates" || return 1
        fi
        if [ "$status" = "등록 목록에 없음" ]; then note_orphan || return 1; fi
    done
    line ""
    line "확인된 패키지 폴더: $total개"
    [ "$registry_state" = "등록 파일 있음" ] || return 0
    # The reverse: a registered row whose package folder is gone. Only these can be taken off the list.
    line ""
    line "설치 폴더가 없는 등록 항목"
    stale_total=0
    while IFS='|' read -r registered_id registered_name locked registered_type; do
        case "$locked" in 0|1) ;; *) continue ;; esac
        valid_id "$registered_id" || continue
        [ ! -e "$root/apps/$registered_id" ] && [ ! -L "$root/apps/$registered_id" ] || continue
        stale_total=$((stale_total + 1))
        if [ "$locked" = 1 ] || protected_id "$registered_id"; then
            line "$stale_total. ${registered_name:-$registered_id} [$registered_id] | 설치 폴더 없음 | 정리 제외(HMG-API·NEMESIS 코어·잠금 항목)"
        elif state_left "$registered_id"; then
            line "$stale_total. ${registered_name:-$registered_id} [$registered_id] | 설치 폴더 없음 | 서비스나 LivePatch 기록이 남아 목록에서 빼지 않음. 매니저에서 Uninstall해 주세요."
        else
            line "$stale_total. ${registered_name:-$registered_id} [$registered_id] | 설치 폴더 없음 | 목록에서 뺄 수 있음"
            line "$registered_id" >>"$stale" || return 1
        fi
    done <<ROWS
$registry
ROWS
    line "설치 폴더가 없는 등록 항목: $stale_total개"
}

# An unregistered folder whose descriptor matches it. With a readable list that has rows, it can be
# registered for a moment so that NEMESIS's own uninstall removes it (hooks, Android apps, services, files).
note_orphan() {
    [ "$registry_state" = "등록 파일 있음" ] || return 0
    case "$id" in usb-handler|nemesis.update-monitor|nemesis.core) locked=1 ;; *) locked=0 ;; esac
    if [ "$locked" = 1 ] || protected_id "$id"; then
        line "    남은 폴더 정리 제외: HMG-API·NEMESIS 코어 항목"
        return 0
    fi
    if ! safe_field "${name:-$id}" 127 || ! safe_field "$type" 63; then
        line "    남은 폴더 정리 제외: 이름이나 유형에 쓸 수 없는 문자"
        return 0
    fi
    for android_id in $declared_apps; do
        case "$registered_apps" in *" $android_id "*)
            line "    남은 폴더 정리 제외: 등록된 다른 패키지가 같은 Android 앱($android_id)을 사용"
            return 0 ;;
        esac
    done
    line "    남은 폴더 정리 가능 (uninstall.txt)"
    line "$id|${name:-$id}|$locked|$type" >>"$orphans"
}

# True when NEMESIS still keeps a service or LivePatch record that names the ID. Dropping only the
# row would leave that record with no package to uninstall it. Any line containing the ID counts.
state_left() {
    [ -e "$root/livepatch/pkg/$1" ] || [ -e "$root/livepatch/work/$1" ] && return 0
    for state_file in "$root/services.db" "$root/livepatch/table" "$root/livepatch/props"; do
        [ -f "$state_file" ] || continue
        while IFS= read -r state_row || [ -n "$state_row" ]; do
            case "$state_row" in *"$1"*) return 0 ;; esac
        done <"$state_file"
    done
    return 1
}

# Never taken off the list here: HMG-API (removing it has left units stuck at boot) and NEMESIS's own packages.
protected_id() {
    case "$1" in hmgapi|usb-handler|nemesis|nemesis.*) return 0 ;; esac
    return 1
}

safe_field() {
    case "$1" in *'|'*|*"$tab"*|*"$cr"*) return 1 ;; esac
    [ "${#1}" -le "$2" ]
}

stop() { line "$1"; exit 1; }

snapshot_db() {
    if [ -L "$root/packages.db" ]; then return 1; fi
    if [ -f "$root/packages.db" ]; then
        line present
        cat "$root/packages.db" && line @end
    elif [ ! -e "$root/packages.db" ]; then
        line missing
        line @end
    else
        return 1
    fi
}

validate_db() {
    known='|'
    {
        IFS= read -r marker
        while IFS= read -r row; do
            case "$row" in ''|'#'*) continue ;; esac
            case "$row" in *'|'*'|'*'|'*'|'*) return 1 ;; *'|'*'|'*'|'*) ;; *) return 1 ;; esac
            key=${row%%\|*}; rest=${row#*\|}; rest=${rest#*\|}
            case "${rest%%\|*}" in 0|1) ;; *) return 1 ;; esac
            valid_id "$key" || return 1
            case "$known" in *"|$key|"*) return 1 ;; esac
            known="$known$key|"
        done
    } <<ROWS
${baseline%@end}
ROWS
}

scan() {
    boot=$(cat /proc/sys/kernel/random/boot_id) && [ -n "$boot" ] || stop "부팅 정보를 확인할 수 없습니다."
    baseline=$(snapshot_db) || stop "등록 파일을 읽을 수 없습니다."
    : >"$candidates" && : >"$stale" && : >"$orphans" || stop "후보 파일을 쓸 수 없습니다."
    inventory "$root" >"$report" || stop "설치 폴더를 확인할 수 없습니다."
    [ "$baseline" = "$(snapshot_db)" ] || stop "조회 중 등록 파일이 바뀌었습니다. 다시 조회해 주세요."
    state=$(line "$boot"; line "$baseline"; cat "$report" "$candidates"; line @stale; cat "$stale"; line @orphans; cat "$orphans"; line @done)
}

write_plan() {
    line "$state" > NEMESIS-recovery-plan.txt || stop "USB에 조회 결과를 저장할 수 없습니다."
    {
        line '# 보고서에서 확인한 항목만 줄 맨 앞의 #을 빼고 저장하세요.'
        line '# 예: # example.app → example.app'
        while IFS='|' read -r key rest; do line "# $key"; done < "$candidates"
    } >allow.txt || stop "USB에 allow.txt를 저장할 수 없습니다."
    {
        line '# 설치 폴더가 없어 목록에서 뺄 항목만 줄 맨 앞의 #을 빼고 저장하세요.'
        line '# 등록 행만 지웁니다. HMG-API, NEMESIS 코어와 잠긴 항목은 여기에 나오지 않습니다.'
        while IFS= read -r key; do line "# $key"; done < "$stale"
    } >remove.txt || stop "USB에 remove.txt를 저장할 수 없습니다."
    {
        line '# 등록 없이 /data/nemesis/apps에 남은 패키지 폴더 중 지울 항목만 줄 맨 앞의 #을 빼고 저장하세요.'
        line '# 잠시 등록한 뒤 NEMESIS 제거로 그 패키지의 제거 스크립트, Android 앱, 서비스, 폴더를 지웁니다.'
        line '# allow.txt에서 고른 ID는 여기서 고르지 않습니다. HMG-API와 NEMESIS 코어는 나오지 않습니다.'
        while IFS='|' read -r key rest; do line "# $key"; done < "$orphans"
    } >uninstall.txt || stop "USB에 uninstall.txt를 저장할 수 없습니다."
    line "조회 완료. NEMESIS-installed-packages.txt를 확인해 주세요."
}

# read_ids <file>: the uncommented IDs of a USB list, as |id|id|. A missing file is an empty list.
read_ids() {
    ids_read='|'
    [ -f "$1" ] || return 0
    first=1
    while IFS= read -r row || [ -n "$row" ]; do
        if [ "$first" = 1 ]; then row=${row#"$bom"}; fi
        first=0
        key=$(trim "$row")
        case "$key" in ''|'#'*) continue ;; esac
        valid_id "$key" || return 1
        case "$ids_read" in *"|$key|"*) return 1 ;; esac
        ids_read="$ids_read$key|"
    done < "$1"
}

# selected: IDs to add back (allow.txt). removing: IDs to take off the list (remove.txt).
# cleanup: left-over folders to register and then uninstall (uninstall.txt).
approved_ids() {
    read_ids allow.txt || return 1
    selected=$ids_read
    read_ids remove.txt || return 1
    removing=$ids_read
    read_ids uninstall.txt || return 1
    cleanup=$ids_read
    oldifs=$IFS; IFS='|'
    for key in $cleanup; do
        [ -n "$key" ] || continue
        case "$selected" in *"|$key|"*) IFS=$oldifs; return 1 ;; esac
    done
    IFS=$oldifs
}

recover() {
    version=$(nemesis version) || stop "NEMESIS 버전을 확인할 수 없습니다."
    case "$version" in 1.17.1|1.17.2) ;; *) stop "복구를 확인한 버전은 NEMESIS 1.17.1과 1.17.2입니다." ;; esac
    queue=$(nemesis queue list) || stop "설치 대기열 조회에 실패했습니다."
    [ -z "$queue" ] || stop "설치 대기열이 비어 있어야 복구할 수 있습니다."
    saved=$(cat NEMESIS-recovery-plan.txt) || stop "저장한 조회 결과가 없습니다."
    scan
    if [ "$saved" != "$state" ]; then
        write_plan
        stop "조회 이후 상태가 바뀌어 승인 목록을 초기화했습니다. 보고서를 다시 확인해 주세요."
    fi
    validate_db || stop "기존 등록 파일에 읽을 수 없는 행이 있습니다. 원본을 보존했습니다."
    applied='|'
    : >"$work/approved" || stop "임시 파일 생성에 실패했습니다."
    while IFS='|' read -r key label locked type; do
        case "$selected" in
            *"|$key|"*) line "$key|$label|$locked|$type" >>"$work/approved" || exit 1
                         applied="$applied$key|" ;;
        esac
    done <"$candidates"
    # Approvals must resolve to the live candidates, independent of edit order.
    while IFS= read -r key; do
        [ -n "$key" ] || continue
        case "$applied" in *"|$key|"*) ;; *) stop "복구 후보에 없는 ID: $key" ;; esac
    done <<IDS
$(oldifs=$IFS; IFS='|'; for key in $selected; do line "$key"; done; IFS=$oldifs)
IDS
    while IFS= read -r key; do
        [ -n "$key" ] || continue
        found=
        while IFS= read -r candidate; do
            if [ "$candidate" = "$key" ]; then found=1; break; fi
        done <"$stale"
        [ -n "$found" ] || stop "목록에서 뺄 후보에 없는 ID: $key"
    done <<IDS
$(oldifs=$IFS; IFS='|'; for key in $removing; do line "$key"; done; IFS=$oldifs)
IDS
    : >"$work/cleanup" || stop "임시 파일 생성에 실패했습니다."
    while IFS= read -r key; do
        [ -n "$key" ] || continue
        row=
        while IFS= read -r orphan; do
            case "$orphan" in "$key|"*) row=$orphan; break ;; esac
        done <"$orphans"
        [ -n "$row" ] || stop "남은 폴더 정리 후보에 없는 ID: $key"
        line "$row" >>"$work/approved" && line "$key" >>"$work/cleanup" || exit 1
    done <<IDS
$(oldifs=$IFS; IFS='|'; for key in $cleanup; do line "$key"; done; IFS=$oldifs)
IDS
    [ -s "$work/approved" ] || [ "$removing" != '|' ] || stop "선택한 패키지가 없습니다."
    n=1
    while [ -e "NEMESIS-packages-before-recovery-$n.db" ]; do n=$((n + 1)); done
    backup="NEMESIS-packages-before-recovery-$n.db"
    case "$baseline" in
        present*)
            (set -C; cat "$root/packages.db" >"$backup") || stop "기존 등록 파일을 USB에 백업하지 못했습니다."
            [ "$baseline" = "$(line present; cat "$backup" && line @end)" ] || stop "백업이 조회 결과와 다릅니다."
            # Rows keep their bytes and order; only the approved stale rows are left out.
            : >"$work/kept.db" || exit 1
            if [ "$removing" = '|' ]; then
                cat "$backup" >"$work/kept.db" || exit 1
                case "$baseline" in *'
'@end) ;; *) [ -s "$work/approved" ] && { line "" >>"$work/kept.db" || exit 1; } ;; esac
            else
                while IFS= read -r row || [ -n "$row" ]; do
                    case "$row" in ''|'#'*) ;; *) case "$removing" in *"|${row%%\|*}|"*) continue ;; esac ;; esac
                    line "$row" >>"$work/kept.db" || exit 1
                done <"$backup"
            fi
            cat "$work/kept.db" "$work/approved" >"$work/new.db" || exit 1
            marker=present
            ;;
        *)
            (set -C; : >"$backup") || stop "USB에 백업 표시를 만들지 못했습니다."
            cat "$work/approved" >"$work/new.db" || exit 1
            marker=missing
            ;;
    esac
    sync
    [ "$baseline" = "$(snapshot_db)" ] || stop "반영 직전에 등록 파일이 바뀌었습니다."
    "$work/registry-write" replace "$root" "$work/new.db" "$marker" || stop "등록 파일 반영에 실패했습니다."
    actual=$(cat "$root/packages.db" && line @end) || stop "반영 결과를 확인하지 못했습니다."
    [ "$actual" = "$(cat "$work/new.db" && line @end)" ] || stop "반영 결과가 예상과 다릅니다. USB 백업을 보관해 주세요."
    if [ "$selected" != '|' ]; then
        line "복구한 패키지:"
        while IFS='|' read -r key label rest; do
            case "$selected" in *"|$key|"*) line "$key | $label" ;; esac
        done <"$work/approved"
    fi
    if [ -s "$work/cleanup" ]; then
        line "제거하려고 잠시 등록한 남은 폴더:"
        while IFS= read -r key; do line "$key"; done <"$work/cleanup"
    fi
    if [ "$removing" != '|' ]; then
        line "목록에서 뺀 패키지:"
        oldifs=$IFS; IFS='|'
        for key in $removing; do [ -n "$key" ] && line "$key"; done
        IFS=$oldifs
    fi
    line "복구 전 백업: $backup ($marker)"
    scan
    write_plan
}

# Commented allow.txt and remove.txt are the default and cannot trigger a write.
bom='﻿'
if [ "${1:-}" = guarded ]; then
    work=$2
    candidates="$work/candidates"
    stale="$work/stale"
    orphans="$work/orphans"
    approved_ids && { [ "$selected" != '|' ] || [ "$removing" != '|' ] || [ "$cleanup" != '|' ]; } ||
        stop "allow.txt, remove.txt, uninstall.txt 중 한 곳에 유효한 패키지 ID를 한 줄에 하나씩 적어 주세요."
    recover
    exit $?
fi
work=/data/local/tmp/nemesis-registry-recovery-$$
umask 077
mkdir "$work" || exit 1
trap 'rm -r "$work"' EXIT
candidates="$work/candidates"
stale="$work/stale"
orphans="$work/orphans"
main() {
    if [ ! -f NEMESIS-recovery-plan.txt ] || [ ! -f allow.txt ]; then
        scan
        write_plan
        return
    fi
    approved_ids || stop "allow.txt, remove.txt, uninstall.txt의 형식이 올바르지 않거나 같은 ID를 allow.txt와 uninstall.txt에 함께 적었습니다."
    if [ "$selected" = '|' ] && [ "$removing" = '|' ] && [ "$cleanup" = '|' ]; then scan; write_plan; return; fi
    abi=$(getprop ro.product.cpu.abi)
    case "$abi" in
        armeabi-v7a|arm64-v8a|x86|x86_64) ;;
        *) stop "복구 바이너리를 지원하지 않는 Android ABI입니다: ${abi:-확인 불가}" ;;
    esac
    cat "bin/$abi/registry-write" >"$work/registry-write" && chmod 700 "$work/registry-write" || stop "복구 프로그램 준비에 실패했습니다."
    "$work/registry-write" guard "$root" /system/bin/sh "$usb/NEMESIS.sh" guarded "$work" || return 1
    # The queue locks are released now, so NEMESIS's own queue runs each uninstall.
    [ -s "$work/cleanup" ] || return 0
    line ""
    line "남은 폴더 제거 요청:"
    failed=0
    while IFS= read -r key; do
        if out=$(nemesis queue uninstall "$key" 2>&1); then line "$key | 제거 대기열에 추가함"
        else line "$key | 제거 요청 실패: $out"; failed=1
        fi
    done <"$work/cleanup"
    line "NEMESIS 매니저의 Package Manager에서 제거 결과를 확인해 주세요."
    line "제거에 실패한 항목은 매니저 목록에 남으므로 매니저에서 다시 Uninstall할 수 있습니다."
    return "$failed"
}
main >NEMESIS-recovery-result.txt 2>&1
result=$?
sync
exit "$result"
