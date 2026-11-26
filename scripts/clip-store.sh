#!/usr/bin/env bash
# Secure clipboard storage helper for Hyprshell.
# Uses KWallet (via kwallet-query) when available; otherwise stores nothing on disk (RAM only).

set -u
umask 077

action="${1:-load}"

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

ensure_private_dir "$ram_dir" || exit 1
ensure_private_dir "$ram_dir/clip" || exit 1

staging_file="$ram_dir/.clip-staging.json"
legacy_json="${XDG_CONFIG_HOME:-$HOME/.config}/hyprshell/clipboard.json"
legacy_cache="${XDG_CACHE_HOME:-$HOME/.cache}/hyprshell/clip"

# Always remove legacy plaintext disk cache and any leftover staging file
if [ -d "$legacy_cache" ] && [ ! -L "$legacy_cache" ]; then
    rm -rf -- "$legacy_cache" 2>/dev/null || true
fi
if [ -e "$staging_file" ]; then
    shred -u "$staging_file" 2>/dev/null || rm -f -- "$staging_file" 2>/dev/null || true
fi

detect_wallet() {
    command -v kwallet-query >/dev/null 2>&1 || return 1
    local kwrc="${XDG_CONFIG_HOME:-$HOME/.config}/kwalletrc"
    if [ -f "$kwrc" ] && grep -qiE '^[[:space:]]*Enabled[[:space:]]*=[[:space:]]*false' "$kwrc" 2>/dev/null; then
        return 1
    fi

    if command -v busctl >/dev/null 2>&1; then
        local enabled
        enabled="$(busctl --user --timeout=2 call org.kde.kwalletd6 /modules/kwalletd6 org.kde.KWallet isEnabled 2>/dev/null | awk '{print $2}')"
        if [ "$enabled" = "false" ]; then
            return 1
        fi
    fi

    local wallet=""
    if command -v busctl >/dev/null 2>&1; then
        wallet="$(busctl --user --timeout=2 call org.kde.kwalletd6 /modules/kwalletd6 org.kde.KWallet localWallet 2>/dev/null | sed -n 's/^s "\(.*\)"$/\1/p')"
    fi
    if [ -z "$wallet" ] && [ -f "$kwrc" ]; then
        wallet="$(sed -n 's/^[[:space:]]*Default Wallet[[:space:]]*=[[:space:]]*//p' "$kwrc" | head -n1)"
    fi
    [ -z "$wallet" ] && wallet="kdewallet"
    # Reject option-like wallet names
    case "$wallet" in
        -*|*$'\n'*) return 1 ;;
    esac

    kwallet-query -l -- "$wallet" >/dev/null 2>&1 || return 1
    printf '%s' "$wallet"
    return 0
}

filter_existing_images() {
    CLIP_DIR="$ram_dir/clip" python3 -c '
import json, os, re, sys
clip_dir = os.path.realpath(os.environ.get("CLIP_DIR", ""))
uid = os.getuid()
try:
    items = json.loads(sys.stdin.read() or "[]")
    if not isinstance(items, list):
        items = []
except Exception:
    items = []
out = []
for e in items:
    if not isinstance(e, dict):
        continue
    if e.get("type") == "image":
        p = e.get("image") or ""
        if not p or os.path.islink(p):
            continue
        rp = os.path.realpath(p)
        base = os.path.basename(rp)
        if not clip_dir or os.path.dirname(rp) != clip_dir or not re.match(r"^clip-[0-9a-f]{16}\.png$", base):
            continue
        try:
            st = os.lstat(rp)
            if st.st_uid != uid or not os.path.isfile(rp):
                continue
        except OSError:
            continue
        e = dict(e)
        e["image"] = rp
    out.append(e)
print(json.dumps(out))
' 2>/dev/null || printf '[]'
}

if [ "$action" = "load" ]; then
    legacy_data=""
    if [ -f "$legacy_json" ] && [ ! -L "$legacy_json" ]; then
        legacy_data="$(cat -- "$legacy_json" 2>/dev/null || true)"
        shred -u "$legacy_json" 2>/dev/null || rm -f -- "$legacy_json" 2>/dev/null || true
    fi

    if wallet="$(detect_wallet)"; then
        raw=""
        if kwallet-query -f hyprshell -l -- "$wallet" 2>/dev/null | grep -qx "clipboard"; then
            raw="$(kwallet-query -f hyprshell -r clipboard -- "$wallet" 2>/dev/null || true)"
        fi
        if [ -z "$raw" ] && [ -n "$legacy_data" ]; then
            cleaned="$(printf '%s' "$legacy_data" | filter_existing_images)"
            printf '%s' "$cleaned" | kwallet-query -f hyprshell -w clipboard -- "$wallet" >/dev/null 2>&1 || true
            raw="$cleaned"
        fi
        cleaned="$(printf '%s' "${raw:-[]}" | filter_existing_images)"
        jq -nc --arg ramDir "$ram_dir" --argjson entries "$cleaned" '{backend: "kwallet", ramDir: $ramDir, entries: $entries}'
    else
        cleaned="$(printf '%s' "${legacy_data:-[]}" | filter_existing_images)"
        jq -nc --arg ramDir "$ram_dir" --argjson entries "$cleaned" '{backend: "ram", ramDir: $ramDir, entries: $entries}'
    fi
    exit 0
fi

if [ "$action" = "save" ]; then
    # Read clipboard JSON directly from stdin (no plaintext staging file on disk/tmpfs)
    data="$(cat 2>/dev/null || true)"
    [ -z "$data" ] && exit 0
    cleaned="$(printf '%s' "$data" | filter_existing_images)"
    if wallet="$(detect_wallet)"; then
        printf '%s' "$cleaned" | kwallet-query -f hyprshell -w clipboard -- "$wallet" >/dev/null 2>&1 || true
    fi
    exit 0
fi
