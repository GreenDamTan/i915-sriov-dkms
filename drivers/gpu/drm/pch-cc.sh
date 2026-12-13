#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
# Kbuild invokes this only for objects in the selected module.
set -eu
cache=$1
shift
original=("$@")
normal() { exec "${original[@]}"; }
cc=$1
shift
[[ ${1:-} == -Wp,-MMD,* && ${!#} == *.c ]] || normal
src=${!#}
# Only move a guarded header already at the start of this translation unit.
# Do not cross defines, pragmas, conditionals or any C tokens.
header=$(awk '
    /\\$/ { exit }
    block {
        if (!/\*\//) next
        $0 = substr($0, index($0, "*/") + 2)
        if ($0 !~ /^[[:space:]]*$/) exit
        block=0
        next
    }
    /^[[:space:]]*$/ || /^[[:space:]]*\/\// { next }
    /^[[:space:]]*\/\*/ {
        if (!/\*\//) block=1
        else if (substr($0, index($0, "*/") + 2) !~ /^[[:space:]]*$/) exit
        next
    }
    { if ($1 == "#include" && NF == 2) print $2; exit }
' "$src")
case $header in
    '<drm/drm_print.h>'|'<drm/drm_managed.h>'|'<linux/debugfs.h>') ;;
    *) normal ;;
esac

# Keep the original forced includes in the PCH. Replaying compiler-version.h
# after loading it would include it twice. Restore the object name afterwards.
dep=$1
shift
common=() forced=() base=
while (( $# )); do
    case $1 in
        -include) forced+=("$1" "$2"); shift ;;
        -DKBUILD_BASENAME=*) base=${1#*=} ;;
        -c) break ;;
        -imacros*|-include*|-flto*|-fplugin*|@*) normal ;;
        *) common+=("$1") ;;
    esac
    shift
done
[[ $# == 4 && $2 == -o && $base =~ ^\"[a-zA-Z0-9_]+\"$ ]] || normal
key=$(printf '%s\0' "$cc" "${common[@]}" "${forced[@]}" "$header" | sha256sum)
group=$cache/${key%% *}
mkdir -p "$group" || normal
prefix=$group/pch.h
[[ ! -e $prefix.failed ]] || normal
if [[ ! -f $prefix.gch ]]; then
    (
        flock -x 9 || exit 1
        [[ ! -f $prefix.gch && ! -e $prefix.failed ]] || exit 0
        [[ -f $prefix ]] || printf '#include %s\n' "$header" > "$prefix"
        if "$cc" "${common[@]}" "${forced[@]}" -MD -MF /dev/null -x c-header "$prefix" -o "$prefix.tmp"; then
            mv "$prefix.tmp" "$prefix.gch"
        else
            touch "$prefix.failed"
            rm -f "$prefix.tmp"
        fi
    ) 9>"$prefix.lock" || normal
fi
[[ -f $prefix.gch ]] || normal
name=$cache/base-${base//\"/}.h
[[ -f $name ]] || printf '#define KBUILD_BASENAME %s\n' "$base" > "$name"
# Treat invalid PCH diagnostics as errors and retry with all original flags.
if "$cc" "$dep" "${common[@]}" -fpch-deps -Werror=invalid-pch -include "$prefix" -include "$name" "$@"; then
    echo "  PCH [M] $src $header"
else
    echo "PCH unavailable for $src, retrying with original flags" >&2
    normal
fi
