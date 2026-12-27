#!/usr/bin/env bash
# Called only in a private per-launch directory supplied by the Linux bridge.
set -u
launcher=$1
shift
ordinary_launch() {
    unset NOOKEN_T3_PREVIEW_SOCKET
    exec "$launcher" "$@"
}

# An installed desktop can lag the player by one pinned release.
resolved=$(readlink -f -- "$launcher") || ordinary_launch "$@"
app=${resolved%/launch}
version=${app##*/t3-}
case "$version" in
    0.1.18-nightly.20261221.6559) release=df9b72a0d50914aa0fb982f1c424f01f5410975200359b0a404c0d359fcae0a0 ;;
    0.1.17-nightly.20261215.6275) release=30e3a667cc0477272d23aba0ed609a7eb6815f6e0d76d980566f7fa0912931ba ;;
    *) ordinary_launch "$@" ;;
esac
wrapper=7af2517e4dab199610dee29a5e469fa6c14d3d545228f376a22a255fe58ea077
work=${BASH_SOURCE[0]%/*}
[[ $resolved == */.local/opt/nooken/t3-"$version"/launch &&
   -f $app/.nooken-sha256 && $(<"$app/.nooken-sha256") == "$release" &&
   $(sha256sum -- "$resolved") == "$wrapper "* &&
   -f $app/resources/app.asar && -x $app/t3code &&
   -f $work/t3_preview.cjs && -f $work/t3_keyring.cjs ]] || ordinary_launch "$@"
if [[ ! -S ${NOOKEN_T3_PREVIEW_SOCKET:-} ]]; then
    unset NOOKEN_T3_PREVIEW_SOCKET
fi

# Electron resolves resources beside its executable. A hard link gives this
# launch a separate entry point without copying or writing the executable.
# Run the pinned launcher verbatim so its Wayland and sandbox settings apply.
prepare() {
    mkdir -m 700 -- "$work/resources" "$work/resources/app" &&
        ln -- "$app/t3code" "$work/t3code" &&
        cp -- "$resolved" "$work/launch" &&
        ln -s -- "$app"/*.pak "$app"/*.bin "$app"/*.so* "$app"/{locales,chrome_crashpad_handler,icudtl.dat,vk_swiftshader_icd.json} "$work/" &&
        ln -s -- "$app/resources" "$work/resources/original" &&
        ln -s -- "$work/t3_preview.cjs" "$work/resources/app/index.cjs" &&
        printf '{"name":"t3code","version":"%s","main":"index.cjs"}\n' "$version" > "$work/resources/app/package.json"
}
prepare || ordinary_launch "$@"
exec "$work/launch" "$@"
