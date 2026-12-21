#!/usr/bin/env bash
# Native Linux Unreal, private wlroots displays and clients share one OS.
set -euo pipefail
cd -P "$(dirname "${BASH_SOURCE[0]}")"
project="$PWD/PuffinBay.uproject"
repo="$(cd ../.. && pwd -P)"
cache="$HOME/.cache/puffin/unreal"
engine="${UE_5_9_ROOT:-$HOME/.local/opt/UnrealEngine-5.9.0}/Engine"
case "${1:-}" in
  --build|--verify|--test-window|--test-wayland|--measure-wayland|--measure|--package|--editor|'') mode=${1:-} ;;
  *) echo 'Usage: bash experiments/unreal/RunLinux.sh [--build|--verify|--test-window|--test-wayland|--measure-wayland|--measure|--package|--editor]' >&2; exit 2 ;;
esac
for dir in "$repo" "$engine" "$HOME"; do
  if [[ ! -d "$dir" || "$(realpath "$dir")" == /mnt/[a-z]/* || "$(stat -f -c %T "$dir")" == 9p ]]; then
    echo "Use the Linux filesystem for the project and Unreal Engine 5.9. Missing or mounted path $dir" >&2
    exit 1
  fi
done
editor="$engine/Binaries/Linux/UnrealEditor"
if [[ ! -x "$editor" ]]; then
  echo "Missing Linux Unreal Editor at $editor. Extract Linux_Unreal_Engine_5.9.0.zip into the Linux engine directory." >&2
  exit 1
fi
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PUFFIN_COMPOSITOR_LIBRARY="$cache/compositor/libpuffin_wayland.so"
export PUFFIN_PROJECT="${PUFFIN_SOURCE_PROJECT:-$HOME}" GTK_USE_PORTAL=0 NO_CHROME_XDG_PORTAL_FILE_DIALOG=1
mkdir -p "$cache" Binaries/Linux
height=960
opts=(-vulkan -sm5 -nosplash -nop4 -NoLiveCoding -ddc=PuffinBay -windowed -ResX=1600 -NoScreenMessages -trace=none
  '-ini:EditorSettings:[/Script/UnrealEd.CrashReportsPrivacySettings]:bSendUnattendedBugReports=False')
engine_opts='-ini:Engine:[CrashReportClient]:bAgreeToCrashUpload=False'
if [[ -e /dev/dxg && -z ${VK_DRIVER_FILES:-} ]]; then
  icd="$cache/driver/puffin/dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json"
  if [[ ! -s "$icd" || "$mode" == --build || "$mode" == --package ]]; then
    echo "Checking the private WSL Vulkan driver. Log in $cache/driver-build.log"
    bash Tools/BuildDozen.sh >"$cache/driver-build.log" 2>&1 || { tail -30 "$cache/driver-build.log" >&2; exit 1; }
  fi
  export VK_DRIVER_FILES="$icd" PUFFIN_DZN_FAST_PRESENT=1
  # Speculative pipeline creation fails on Dozen. Use real draw state and
  # avoid per-draw D3D12 upload allocations for markers and dynamic uniforms.
  opts+=(-BayDozen -graphicsadapter=0 -gpubreadcrumbs=0)
  engine_opts+=',[SystemSettings]:r.PSOPrecaching=0,[SystemSettings]:r.Vulkan.DynamicGlobalUBs=0'
  # One RHI thread reduces submission overhead on the WSL D3D12 queue.
  # Keep Unreal's intermediate backbuffer for reliable screenshot readback.
  engine_opts+=',[SystemSettings]:r.Vulkan.RHIThread=1'
fi
if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
  source "$repo/platform/linux/unreal-refresh.sh"
  export SDL_VIDEO_DRIVER=wayland SDL_VIDEODRIVER=wayland
  opts+=(-sdlvideodriver=wayland)
  # UE 5.9's Linux Vulkan CPU pacer assumes 60 Hz. Keep the game's VSync
  # setting and pace normal play at the Wayland output's refresh rate.
  if [[ ( -z $mode || $mode == --editor ) && ${PUFFIN_APP_HZ:-} =~ ^[0-9]{2,3}$ ]] &&
     (( 10#$PUFFIN_APP_HZ > 60 && 10#$PUFFIN_APP_HZ <= 240 )); then
    engine_opts+=',[SystemSettings]:r.Vulkan.CPURHIThreadFramePacer=0'
    opts+=("-ExecCmds=t.MaxFPS $((10#$PUFFIN_APP_HZ))")
  fi
  if [[ -d /mnt/wslg && "$mode" != --measure && "$mode" != --verify ]]; then
    # Keep the original client height below the WSLg window controls.
    opts+=(-BayWaylandFrame)
    height=992
  fi
fi
opts+=("$engine_opts" "-ResY=$height")
if [[ ! -s Content/Bay/Island.json || ! -s Content/Bay/Meshes.bin ]]; then bash Tools/BakeLinux.sh; fi
if [[ "$mode" == --build || "$mode" == --package || ! -s Binaries/Linux/libUnrealEditor-PuffinBay.so ]]; then
  bash "$repo/platform/linux/unreal-backend.sh" --build
  install -m 755 "$cache/libBayServices.so" Binaries/Linux/libBayServices.so.new
  mv -f Binaries/Linux/libBayServices.so.new Binaries/Linux/libBayServices.so
  bash "$engine/Build/BatchFiles/Linux/Build.sh" PuffinBayEditor Linux Development \
    -Project="$project" -NoUBA -MaxParallelActions=10 -WaitMutex -NoHotReloadFromIDE
  # Rebuild generated materials with this editor, including changes to the
  # custom shader code which Unreal's C++ build does not track.
  "$editor" "$project" -run=BayPaint -nullrhi -unattended -nosplash -nop4 -ddc=PuffinBay -stdout
  test -s Content/Paint/Island.uasset
  test -s Content/Paint/Screen.uasset
  if [[ "$mode" == --build ]]; then exit 0; fi
fi
if [[ "$mode" == --package ]]; then
  out="$cache/packages/$(date +%Y%m%d-%H%M%S)-$$"
  bash "$engine/Build/BatchFiles/RunUAT.sh" BuildCookRun -project="$project" -target=PuffinBay \
    -platform=Linux -clientconfig=Development -nop4 -unattended -utf8output -skipbuildeditor \
    -ddc=PuffinBay -ubtargs="-NoUBA -MaxParallelActions=10" -build -cook -map=/Engine/Maps/Entry \
    -stage -pak -package -nodebuginfo -archive -archivedirectory="$out"
  test -x "$out/Linux/PuffinBay/Binaries/Linux/PuffinBay"
  echo "$out" > "$cache/package"
  exit 0
fi
game=("$editor" "$project" -game)
if [[ -s "$cache/package" && "$mode" != --editor ]]; then
  read -r out < "$cache/package"
  exe="$out/Linux/PuffinBay/Binaries/Linux/PuffinBay"
  if [[ "$out" == "$cache/packages/"* && -x "$exe" && "$exe" -nt Binaries/Linux/libUnrealEditor-PuffinBay.so ]]; then
    game=("$exe")
  fi
fi
case "$mode" in
  --verify|--measure|--test-window|--test-wayland|--measure-wayland)
    qa=$(mktemp -d "$cache/check.XXXXXXXX")
    echo "Captures and log in $qa"
    opts+=(-nosound -unattended -NoCrashDialog -NoVSync -forceres -stdout -FullStdOutLogOutput "-BayCapture=$qa/Island.png")
    if [[ "$mode" == --measure* ]]; then opts+=(-vulkanpresentmode=1); fi
    if [[ "$mode" == *-wayland || "$mode" == --test-window ]]; then
      mkdir -p "$qa"/{home,empty,config,data,state,cache}
      export HOME="$qa/home" PUFFIN_PROJECT="$qa/empty" PUFFIN_WORKSPACE_QA="$qa"
      export XDG_CONFIG_HOME="$qa/config" XDG_DATA_HOME="$qa/data" XDG_CACHE_HOME="$qa/cache" XDG_STATE_HOME="$qa/state"
      export GSETTINGS_BACKEND=keyfile
      unset DBUS_SESSION_BUS_ADDRESS DBUS_STARTER_ADDRESS DBUS_STARTER_BUS_TYPE
      if [[ "$mode" == --test-window ]]; then
        # Real viewport and mouse. The Windows test drives the matching
        # WSLg window from outside Unreal, with no injected game events.
        [[ ${2:-} =~ ^host-[a-f0-9]{16}$ ]] || { echo 'Use scripts/launch/windows/UnrealWayland.cmd --test-window' >&2; exit 2; }
        exec "${game[@]}" "${opts[@]}" "-UserDir=$qa/local" "-abslog=$qa/game.log" \
          "-ini:Game:[/Script/EngineSettings.GeneralProjectSettings]:ProjectDebugTitleInfo=$2"
      fi
      opts+=(-BayWaylandTest)
      if [[ "$mode" == --measure-wayland ]]; then opts+=(-BayWaylandMeasure); fi
    elif [[ "$mode" == --measure ]]; then
      opts+=(-BayMeasure)
    else
      opts+=(-BayVerify)
    fi
    "${game[@]}" "${opts[@]}" 2>&1 | tee "$qa/game.log"
    if grep -Eq 'Fatal error:|Ensure condition failed:|Puffin Bay failed:' "$qa/game.log"; then exit 1; fi
    if [[ "$mode" == *-wayland ]]; then
      grep -F 'BAY WAYLAND PASS' "$qa/game.log"
      test -s "$qa/Tiled.png"
      if [[ "$mode" == --measure-wayland ]]; then
        grep -F 'BAY WAYLAND MEASURE' "$qa/game.log"
        test -s "$qa/Fishbowl.png"
      fi
    else
      if [[ "$mode" == --measure ]]; then
        grep -F 'BAY BENCH 1600x960 ' "$qa/game.log"
      else
        grep -F 'BAY VERIFY passed' "$qa/game.log"
      fi
      test -s "$qa/Island.png"
    fi ;;
  *) exec "${game[@]}" "${opts[@]}" ;;
esac
