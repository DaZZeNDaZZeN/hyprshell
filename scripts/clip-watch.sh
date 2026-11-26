#!/usr/bin/env bash
# Helper invoked by `wl-paste --type ... --watch`.
# Reads clipboard data directly from stdin (provided by wl-paste --watch) to avoid recursive wl-paste deadlocks.

set -u
umask 077

mode="${1:-text}"
if [ "${CLIPBOARD_STATE:-data}" != "data" ]; then
    exit 0
fi

ensure_private_dir() {
    local d="$1"
    if [ -L "$d" ]; then
        return 1
    fi
    if [ ! -d "$d" ]; then
        mkdir -m 700 "$d" 2>/dev/null || return 1
    fi
    if [ -L "$d" ] || [ ! -O "$d" ]; then
        return 1
    fi
    chmod 700 "$d" 2>/dev/null || return 1
    return 0
}

if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR" ] && [ ! -L "$XDG_RUNTIME_DIR" ] && [ -O "$XDG_RUNTIME_DIR" ]; then
    ram_dir="$XDG_RUNTIME_DIR/hyprshell"
else
    ram_dir="/dev/shm/hyprshell-$(id -u)"
fi
cache_dir="$ram_dir/clip"

ensure_private_dir "$ram_dir" || exit 1
ensure_private_dir "$cache_dir" || exit 1

if [ "$mode" = "image" ]; then
    tmp="$(mktemp "$cache_dir/.tmp-XXXXXX.png" 2>/dev/null)" || exit 0
    cat > "$tmp" 2>/dev/null || { rm -f -- "$tmp"; exit 0; }
    if [ ! -s "$tmp" ]; then
        rm -f -- "$tmp"
        exit 0
    fi
    # Force explicit PNG coder so polyglot SVG/MVG/MSL payloads cannot invoke ImageMagick delegates
    dims="$(identify -format '%wx%h' -- "png:$tmp" 2>/dev/null || true)"
    if [ -z "$dims" ]; then
        rm -f -- "$tmp"
        exit 0
    fi
    hash="$(sha256sum -- "$tmp" | awk '{print substr($1,1,16)}')"
    dest="$cache_dir/clip-$hash.png"
    if [ -L "$dest" ]; then
        rm -f -- "$tmp"
        exit 1
    fi
    mv -f -- "$tmp" "$dest"
    chmod 600 "$dest" 2>/dev/null || true
    jq -nc --arg img "$dest" --arg txt "Image ($dims)" '{type: "image", image: $img, text: $txt}'
    exit 0
fi

if [ "$mode" = "text" ]; then
    txt="$(cat 2>/dev/null || true)"
    [ -z "$txt" ] && exit 0
    if [ "${#txt}" -gt 50000 ]; then
        exit 0
    fi
    # Ignore binary PNG headers or browser <img> HTML wrappers when copying an image
    if [[ "$txt" == $'\x89PNG'* ]] || [[ "$txt" =~ ^\<meta\ http-equiv=\"content-type\".*\<img\  ]]; then
        exit 0
    fi
    jq -nc --arg txt "$txt" '{type: "text", image: "", text: $txt}'
fi
