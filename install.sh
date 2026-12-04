#!/bin/sh
# aminus-boot-theme installer -- Debian (forky) GRUB2 + Plymouth, seamless handoff.
# Idempotent: every run converges the system to the same state.
#
#   sudo ./install.sh                 install / re-apply
#   sudo ./install.sh --uninstall     revert everything this script changed
#   sudo ./install.sh --no-rebuild    skip update-initramfs / update-grub
#   AMINUS_GFXMODE=2560x1440,auto sudo -E ./install.sh   override GRUB mode
set -eu

NAME=aminus
SRC=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PLY_DIR=/usr/share/plymouth/themes/$NAME
GRUB_THEME_DIR=/boot/grub/themes/$NAME
GRUB_SNIPPET=/etc/grub.d/06_aminus_handoff
GRUB_DROPIN=/etc/default/grub.d/aminus.cfg
PLY_CONF=/etc/plymouth/plymouthd.conf
STATE=/var/lib/aminus-boot-theme

ACTION=install
REBUILD=1
for a in "$@"; do
  case "$a" in
    --uninstall) ACTION=uninstall ;;
    --no-rebuild) REBUILD=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

log()  { printf '\033[1;37m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run as root"

# ini_get FILE SECTION KEY
ini_get() {
  [ -f "$1" ] || return 0
  awk -v s="[$2]" -v k="$3" '
    /^\[/ { in_s = ($0 == s); next }
    in_s { split($0, kv, "="); gsub(/[ \t]/, "", kv[1]); if (kv[1] == k) { sub(/^[^=]*=[ \t]*/, ""); print; exit } }
  ' "$1"
}

# ini_set FILE SECTION KEY VALUE  (creates file/section/key as needed)
ini_set() {
  _f=$1 _s=$2 _k=$3 _v=$4
  [ -f "$_f" ] || { mkdir -p "$(dirname "$_f")"; : > "$_f"; }
  awk -v s="[$_s]" -v k="$_k" -v v="$_v" '
    BEGIN { done = 0; seen = 0 }
    /^\[/ {
      if (in_s && !done) { print k "=" v; done = 1 }
      in_s = ($0 == s); if (in_s) seen = 1; print; next
    }
    in_s { split($0, kv, "="); gsub(/[ \t]/, "", kv[1]);
           if (kv[1] == k) { if (!done) { print k "=" v; done = 1 } next } }
    { print }
    END { if (!done) { if (!seen) print s; print k "=" v } }
  ' "$_f" > "$_f.aminus.tmp" && cat "$_f.aminus.tmp" > "$_f" && rm -f "$_f.aminus.tmp"
}

# ini_del FILE SECTION KEY
ini_del() {
  [ -f "$1" ] || return 0
  awk -v s="[$2]" -v k="$3" '
    /^\[/ { in_s = ($0 == s); print; next }
    in_s { split($0, kv, "="); gsub(/[ \t]/, "", kv[1]); if (kv[1] == k) next }
    { print }
  ' "$1" > "$1.aminus.tmp" && cat "$1.aminus.tmp" > "$1" && rm -f "$1.aminus.tmp"
}

# Record a plymouthd.conf key's original value once, so uninstall can restore it.
remember() {
  [ -f "$STATE/orig.$1" ] && return 0
  if v=$(ini_get "$PLY_CONF" Daemon "$1") && [ -n "$v" ]; then
    printf '%s\n' "$v" > "$STATE/orig.$1"
  else
    : > "$STATE/orig.$1"   # empty file = key was absent
  fi
}

restore() {
  [ -f "$STATE/orig.$1" ] || return 0
  v=$(cat "$STATE/orig.$1")
  if [ -n "$v" ]; then ini_set "$PLY_CONF" Daemon "$1" "$v"; else ini_del "$PLY_CONF" Daemon "$1"; fi
}

rebuild() {
  [ "$REBUILD" -eq 1 ] || { warn "--no-rebuild: run update-initramfs -u -k all && update-grub yourself"; return 0; }
  log "rebuilding initramfs (all kernels)"
  update-initramfs -u -k all
  log "regenerating grub.cfg"
  update-grub
}

verify_initramfs() {
  command -v lsinitramfs >/dev/null 2>&1 || return 0
  img=/boot/initrd.img-$(uname -r)
  [ -f "$img" ] || return 0
  listing=$(lsinitramfs "$img")
  for want in "themes/$NAME/$NAME.script" "themes/$NAME/frame-69.png" "plymouth/script.so"; do
    if printf '%s\n' "$listing" | grep -q "$want"; then log "initramfs ok: $want"; else warn "initramfs missing: $want"; fi
  done
  if printf '%s\n' "$listing" | grep -qE 'plymouth/label(-pango|-freetype)?\.so'; then
    log "initramfs ok: label plugin (LUKS prompt text)"
  else
    warn "initramfs has no plymouth label plugin -- prompt/messages will render without text"
  fi
  if printf '%s\n' "$listing" | grep -qE '\.(ttf|otf)$'; then
    log "initramfs ok: font(s) present"
  else
    warn "initramfs has no fonts -- install fonts-dejavu-core"
  fi
}

# ------------------------------------------------------------------ uninstall
if [ "$ACTION" = uninstall ]; then
  log "removing GRUB theme, snippet, drop-in"
  rm -rf "$GRUB_THEME_DIR"
  rm -f "$GRUB_SNIPPET" "$GRUB_DROPIN"
  log "restoring plymouthd.conf"
  restore Theme; restore DeviceScale; restore ShowDelay
  rm -rf "$PLY_DIR"
  if [ -z "$(ini_get "$PLY_CONF" Daemon Theme)" ] && command -v plymouth-set-default-theme >/dev/null; then
    plymouth-set-default-theme --reset || true
  fi
  rm -rf "$STATE"
  rebuild
  log "uninstalled"
  exit 0
fi

# -------------------------------------------------------------------- install
for d in plymouth/$NAME grub/$NAME; do
  [ -d "$SRC/$d" ] || die "missing $SRC/$d -- run from the unpacked bundle"
done

log "checking packages"
need=""
for p in plymouth plymouth-label fonts-dejavu-core grub-common; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" || need="$need $p"
done
if [ -n "$need" ]; then
  log "installing:$need"
  apt-get update -qq
  # shellcheck disable=SC2086
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $need
fi

gv=$(grub-mkconfig --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -1 || true)
fit=fitheight
if [ -n "$gv" ] && [ "$(printf '%s\n2.12\n' "$gv" | sort -V | head -1)" != 2.12 ]; then
  warn "GRUB $gv < 2.12: no desktop-image scale/align support; using full-frame handoff image"
  fit=legacy
fi

mkdir -p "$STATE"

log "installing Plymouth theme -> $PLY_DIR"
rm -rf "$PLY_DIR"
install -d -m 0755 "$PLY_DIR"
install -m 0644 "$SRC/plymouth/$NAME"/* "$PLY_DIR/"

log "configuring $PLY_CONF"
remember Theme; remember DeviceScale; remember ShowDelay
ini_set "$PLY_CONF" Daemon Theme "$NAME"
ini_set "$PLY_CONF" Daemon DeviceScale 1     # 1:1 pixels; geometry is authored for 2160p
ini_set "$PLY_CONF" Daemon ShowDelay 0       # first frame immediately -> no black gap

log "installing GRUB theme -> $GRUB_THEME_DIR"
rm -rf "$GRUB_THEME_DIR"
install -d -m 0755 "$GRUB_THEME_DIR"
install -m 0644 "$SRC/grub/$NAME"/* "$GRUB_THEME_DIR/"
if [ "$fit" = legacy ]; then
  # Pre-2.12: stretch the 16:9 full frame instead (exact on 16:9 modes).
  cp "$GRUB_THEME_DIR/handoff.png" "$GRUB_THEME_DIR/background.png"
  sed -i '/^desktop-image-\(scale-method\|h-align\|v-align\):/d' "$GRUB_THEME_DIR/theme.txt"
fi

log "installing $GRUB_SNIPPET"
install -m 0755 "$SRC/grub/06_aminus_handoff" "$GRUB_SNIPPET"

log "installing $GRUB_DROPIN"
install -d -m 0755 "$(dirname "$GRUB_DROPIN")"
install -m 0644 "$SRC/grub/aminus.cfg" "$GRUB_DROPIN"
if [ -n "${AMINUS_GFXMODE:-}" ]; then
  sed -i "s|^GRUB_GFXMODE=.*|GRUB_GFXMODE=\"$AMINUS_GFXMODE\"|" "$GRUB_DROPIN"
fi

# Settings in /etc/default/grub that would defeat the theme.
if grep -qE '^[[:space:]]*GRUB_TERMINAL=["'\'']?console' /etc/default/grub 2>/dev/null; then
  warn "/etc/default/grub sets GRUB_TERMINAL=console -- comment it out or the theme will not load"
fi

rebuild
verify_initramfs

log "done. Test without rebooting:"
echo "    sudo plymouthd --debug; sudo plymouth show-splash; sleep 8; sudo plymouth quit"
echo "    sudo plymouthd; sudo plymouth show-splash; sudo plymouth ask-for-password --prompt='test'; sudo plymouth quit"
