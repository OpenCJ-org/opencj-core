#!/usr/bin/env bash
set -euo pipefail
runtime=/workspace/dev-tools/local/runtime
mod="$runtime/mods/opencj"
mkdir -p "$mod"
# Keep administrative files and deployment pins in the established runtime
# directory while clients use a separate namespace from public servers.
client_mod="$runtime/mods/opencj_dev"
if [[ ! -e "$client_mod" && ! -L "$client_mod" ]]; then
    ln -s opencj "$client_mod"
fi
[[ "$client_mod" -ef "$mod" ]] || {
    echo 'Development mod must resolve to the existing runtime mod directory.' >&2
    exit 1
}
# Windows keeps Linux symlinks in a Docker volume, with config edited on the host.
if [[ -n "${OPENCJ_DEV_CONFIG:-}" ]]; then
    cp "$OPENCJ_DEV_CONFIG" "$mod/opencj-dev.cfg"
fi
[[ -f /mod-assets/mod.ff ]] || {
    echo 'Missing mod.ff in MOD_DIR.' >&2
    exit 1
}
# A native deployment may pin a known-good script release. Preserve it when
# restarting; deployment explicitly switches these links after validation.
for tree in opencj ocj maps; do
    if [[ ! -e "$mod/$tree" && ! -L "$mod/$tree" ]]; then
        ln -s "/workspace/server-gsc/$tree" "$mod/$tree"
    fi
    [[ -d "$mod/$tree" ]] || {
        echo "Missing script tree: $mod/$tree" >&2
        exit 1
    }
done
ln -sfn /mod-assets/mod.ff "$mod/mod.ff"
shopt -s nullglob
assets=(/mod-assets/*.iwd)
(( ${#assets[@]} > 0 )) || {
    echo 'Missing OpenCJ IWD in MOD_DIR.' >&2
    exit 1
}
# Relink every IWD so links to removed or renamed files disappear.
find "$mod" -maxdepth 1 -name '*.iwd' -type l -delete
for asset in "${assets[@]}"; do
    name=$(basename "$asset")
    if [[ "$name" == z_opencj.iwd ]]; then
        # Clients get each build's IWD under its own name, because Windows cannot
        # replace an IWD the game holds open. Advertise the same content-derived
        # name (dev-tools/scripts/dev_client_assets.py: client_iwd_name).
        name="z_opencj_$(sha256sum "$asset" | cut -c1-8).iwd"
    fi
    ln -sfn "$asset" "$mod/$name"
done
# The player guide reads the current release's note from the mod folder, where script
# file reads start (server-gsc/opencj/guide.gsc), as on installed servers
# (dev-tools/setup/runtime.py).
release_note="/workspace/docs/releases/$(cat /workspace/VERSION).md"
if [[ -f "$release_note" ]]; then
    ln -sfn "$release_note" "$mod/release-notes.md"
fi
cd "$runtime"
# The Steam bridge opens this library relative to the working directory.
if [[ -f /game/steamclient.so ]]; then
    ln -sfn /game/steamclient.so "$runtime/steamclient.so"
fi
# SERVER_NOAUTH=1 (in dev-tools/.env) starts without CoD4x client authentication,
# so clients without a CD key or Steam can join, such as unofficial client builds
# or test clients. It must be a start argument: sv_noauth is an init-only setting.
authorization=(+set sv_authorizemode 1)
if [[ "${SERVER_NOAUTH:-0}" == 1 ]]; then
    authorization=(+set sv_noauth 1 +set sv_authorizemode 0)
fi
exec /workspace/cod4x-server/bin/cod4x18_dedrun \
    +set fs_basepath /game \
    +set fs_homepath "$runtime" \
    +set fs_game mods/opencj_dev \
    +set dedicated 2 \
    +set net_ip 0.0.0.0 \
    +set net_port 28960 \
    +set sv_maxclients 4 \
    +set com_hunkMegs 1024 \
    "${authorization[@]}" \
    +set developer 1 \
    +set g_gametype cj \
    +exec opencj-dev.cfg \
    +set opencj_environment development \
    +set sv_timeout 1800 \
    +map "$START_MAP"
