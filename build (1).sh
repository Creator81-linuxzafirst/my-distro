#!/usr/bin/env bash
# Builds a Debian 13 Xfce live/installer ISO. Runs as root inside a Debian container.
set -euo pipefail
apt-get update
apt-get install -y live-build curl jq ca-certificates

mkdir -p iso && cd iso
lb config --distribution trixie --architectures amd64 \
  --archive-areas "main contrib non-free non-free-firmware" \
  --binary-images iso-hybrid --debian-installer none

C=config/includes.chroot
mkdir -p config/package-lists config/packages.chroot config/hooks/normal \
  $C/usr/local/bin $C/usr/share/applications $C/etc/xdg/autostart \
  $C/etc/sysctl.d $C/etc/skel/.config/Thunar $C/etc/skel/.config/gtk-3.0 $C/etc/skel/Share

cat > config/package-lists/desktop.list.chroot <<'L'
task-xfce-desktop
sudo
live-task-recommended
calamares
calamares-settings-debian
firefox-esr
plank
git
sassc
libglib2.0-bin
fonts-inter
bluetooth
blueman
bluez-obexd
network-manager-gnome
firmware-linux
firmware-iwlwifi
firmware-realtek
firmware-atheros
firmware-brcm80211
L

# LocalSend: latest official .deb
url=$(curl -fsSL https://api.github.com/repos/localsend/localsend/releases/latest \
  | jq -r '.assets[].browser_download_url | select(endswith("linux-x86-64.deb"))' | head -1)
ver=$(echo "$url" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
curl -fsSL "$url" -o "config/packages.chroot/localsend_${ver}_amd64.deb"

# Theme, installed for all users during the build
cat > config/hooks/normal/0500-theme.hook.chroot <<'H'
#!/bin/sh
set -e
cd /tmp
export HOME=/root SUDO_USER=root TERM=xterm
git clone --depth 1 https://github.com/vinceliuice/WhiteSur-gtk-theme
git clone --depth 1 https://github.com/vinceliuice/WhiteSur-icon-theme
./WhiteSur-gtk-theme/install.sh -d /usr/share/themes -c dark -t orange
./WhiteSur-icon-theme/install.sh -d /usr/share/icons -t orange
rm -rf WhiteSur-*
H
chmod +x config/hooks/normal/0500-theme.hook.chroot

# Applied once per user at first login
cat > $C/usr/local/bin/first-login <<'S'
#!/bin/sh
mark="$HOME/.config/.look-applied"
[ -e "$mark" ] && exit 0
sleep 5
set_() { xfconf-query -c "$1" -p "$2" --create -t "$3" -s "$4"; }
set_ xsettings /Net/ThemeName string WhiteSur-Dark-orange
set_ xsettings /Net/IconThemeName string WhiteSur-orange-dark
set_ xsettings /Gtk/FontName string "Inter 10"
set_ xfwm4 /general/theme string WhiteSur-Dark-orange
set_ xfwm4 /general/button_layout string "CHM|"
# keep only the top panel; Plank replaces the bottom one
xfconf-query -c xfce4-panel -p /panels -t int -s 1 -a && xfce4-panel -r
dock=net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/
gsettings set $dock zoom-enabled true
gsettings set $dock zoom-percent 150
for m in $(xrandr | awk '/ connected/{print $1}'); do
  set_ xfce4-desktop /backdrop/screen0/monitor$m/workspace0/last-image string /usr/share/backgrounds/dusk.svg
  set_ xfce4-desktop /backdrop/screen0/monitor$m/workspace0/image-style int 5
done
gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ icon-size 42
p=$(xfconf-query -c xfce4-panel -p /plugins -lv | awk '$2=="clock"{print $1; exit}')
if [ -n "$p" ]; then
  set_ xfce4-panel $p string genmon
  set_ xfce4-panel $p/command string /usr/local/bin/clock-panel
  set_ xfce4-panel $p/use-label bool false
  set_ xfce4-panel $p/update-period int 5000
  echo "#genmon-${p##*-} button { border-radius: 14px; border: 1px solid #ff9f0a; background: rgba(255,255,255,0.18); }" >> "$HOME/.config/gtk-3.0/gtk.css"
  xfce4-panel -r
fi
n=31
for label in File Edit View Settings; do
  b=/plugins/plugin-$n
  set_ xfce4-panel $b string genmon
  set_ xfce4-panel $b/command string "/usr/local/bin/bar-item $label"
  set_ xfce4-panel $b/use-label bool false
  set_ xfce4-panel $b/update-period int 60000
  n=$((n+1))
done
ids=$(xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids | grep -E '^[0-9]+$')
set -- $ids
first=$1; shift
args=""
set_ xfce4-panel /plugins/plugin-35 string genmon
set_ xfce4-panel /plugins/plugin-35/command string /usr/local/bin/perf-status
set_ xfce4-panel /plugins/plugin-35/use-label bool false
set_ xfce4-panel /plugins/plugin-35/update-period int 3000
for i in $first 31 32 33 34 "$@"; do
  [ "$i" = "${p##*-}" ] && args="$args -t int -s 35"
  args="$args -t int -s $i"
done
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -a $args
w=$(xrandr | grep -oE 'current [0-9]+' | awk '{print $2}')
set_ xfce4-panel /panels/panel-1/position string "p=0;x=$((w/2));y=24"
set_ xfce4-panel /panels/panel-1/position-locked bool true
set_ xfce4-panel /panels/panel-1/length double 98
set_ xfce4-panel /panels/panel-1/length-adjust bool false
set_ xfce4-panel /panels/panel-1/size uint 32
xfce4-panel -r
touch "$mark"
S
chmod +x $C/usr/local/bin/first-login

entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\n' "$1" "$2" "$3"; }
entry Look /usr/local/bin/first-login preferences-desktop > $C/etc/xdg/autostart/first-login.desktop
entry Plank plank plank > $C/etc/xdg/autostart/plank.desktop

# "Share" folder pinned in the file manager sidebar
entry LocalSend "localsend_app %F" localsend_app > $C/etc/skel/Share/LocalSend.desktop
entry "Bluetooth Send" "blueman-sendto %F" bluetooth > $C/etc/skel/Share/Bluetooth.desktop
chmod +x $C/etc/skel/Share/*.desktop
cat > config/hooks/normal/0600-pin.hook.chroot <<'H'
#!/bin/sh
# new users get the Share bookmark with their own home path
cat > /etc/xdg/autostart/pin-share.desktop <<'D'
[Desktop Entry]
Type=Application
Name=Pin Share
Exec=sh -c 'f="$HOME/.config/gtk-3.0/bookmarks"; grep -qs "/Share Share" "$f" || echo "file://$HOME/Share Share" >> "$f"'
D
H
chmod +x config/hooks/normal/0600-pin.hook.chroot

# Right-click a file -> send
{
echo '<?xml version="1.0" encoding="UTF-8"?><actions>'
for a in "LocalSend|localsend_app %F" "Bluetooth|blueman-sendto %F"; do
  echo "<action><name>Send with ${a%|*}</name><command>${a#*|}</command><patterns>*</patterns><audio-files/><image-files/><other-files/><text-files/><video-files/></action>"
done
echo '</actions>'
} > $C/etc/skel/.config/Thunar/uca.xml

echo 'vm.swappiness=10' > $C/etc/sysctl.d/99-performance.conf

# Glass look: top panel
cat > $C/etc/skel/.config/gtk-3.0/gtk.css <<'CSS'
.xfce4-panel.background {
  background: linear-gradient(to bottom, rgba(255,255,255,0.22), rgba(20,20,26,0.50));
  border: 1px solid rgba(255,255,255,0.35);
  border-radius: 12px;
  box-shadow: inset 0 1px rgba(255,255,255,0.18);
  color: #f5f5f7;
}
CSS

# Glass look: dock
mkdir -p $C/usr/share/plank/themes/Glass
cat > $C/usr/share/plank/themes/Glass/dock.theme <<'T'
[PlankTheme]
TopRoundness=16
BottomRoundness=16
LineWidth=1
OuterStrokeColor=255;;149;;0;;110
FillStartColor=90;;90;;100;;130
FillEndColor=20;;20;;26;;120
InnerStrokeColor=255;;255;;255;;45

[PlankDockTheme]
HorizPadding=1
TopPadding=1
BottomPadding=1
ItemPadding=2
T
sed -i '/^touch "\$mark"/i gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ theme Glass' $C/usr/local/bin/first-login

# Dark for Qt apps and the login screen
printf '[Settings]\ngtk-application-prefer-dark-theme=1\n' > $C/etc/skel/.config/gtk-3.0/settings.ini
mkdir -p $C/etc/lightdm/lightdm-gtk-greeter.conf.d
printf '[greeter]\ntheme-name=WhiteSur-Dark-orange\nicon-theme-name=WhiteSur-orange-dark\n' > $C/etc/lightdm/lightdm-gtk-greeter.conf.d/90-dark.conf
mkdir -p $C/etc/profile.d
echo 'export QT_STYLE_OVERRIDE=Adwaita-Dark' > $C/etc/profile.d/qt-dark.sh
echo adwaita-qt >> config/package-lists/desktop.list.chroot

# Performance mode on/off (resets to normal after a reboot)
cat > $C/usr/local/bin/perf-root <<'S'
#!/bin/sh
g=/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
if [ "$(cat $g)" = performance ]; then
  new=powersave
  grep -qw schedutil "${g%/*}/scaling_available_governors" && new=schedutil
  msg=OFF
else
  new=performance; msg=ON
fi
for f in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo $new > $f || exit 1; done
echo $msg
S
cat > $C/usr/local/bin/perf-toggle <<'S'
#!/bin/sh
if state=$(pkexec /usr/local/bin/perf-root); then
  notify-send "Performance mode: $state"
else
  notify-send "Performance mode unchanged"
fi
S
chmod +x $C/usr/local/bin/perf-root $C/usr/local/bin/perf-toggle
entry "Performance Mode" /usr/local/bin/perf-toggle utilities-system-monitor > $C/usr/share/applications/perf-toggle.desktop
printf '%s\n' libnotify-bin pkexec >> config/package-lists/desktop.list.chroot

# Wallpaper and widgets from the mockup
mkdir -p $C/usr/share/backgrounds $C/etc/conky
cat > $C/usr/share/backgrounds/dusk.svg <<'W'
<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" viewBox="0 0 1280 720"><rect width="1280" height="720" fill="#15101c"/><path d="M0 520C300 300 520 640 820 430S1150 190 1280 250V720H0z" fill="#7a2e12"/><path d="M0 610C330 450 600 720 900 560S1180 380 1280 420V720H0z" fill="#e8660c"/><path d="M0 690C400 560 700 760 1280 560V720H0z" fill="#ffab40"/></svg>
W
cat > $C/etc/conky/conky.conf <<'K'
conky.config = { alignment = 'top_left', gap_x = 30, gap_y = 80, own_window = true,
  own_window_type = 'desktop', own_window_argb_visual = true, own_window_argb_value = 110,
  own_window_colour = '22222a', double_buffer = true, use_xft = true, font = 'Inter:size=11',
  minimum_width = 190, border_inner_margin = 14, update_interval = 2 }
conky.text = [[
${font Inter:bold:size=34}${time %H:%M}${font}
${time %A, %d %B}

CPU ${cpu}%
${color ff9f0a}${cpubar 5}${color}
RAM ${memperc}%
${color ff9f0a}${membar 5}${color}
SSD ${fs_used_perc /}%
${color ff9f0a}${fs_bar 5 /}${color}
]]
K
entry Widgets "conky -d -p 5" utilities-system-monitor > $C/etc/xdg/autostart/widgets.desktop
printf '%s\n' conky-all librsvg2-common x11-xserver-utils >> config/package-lists/desktop.list.chroot

# Clickable clock bubble (calendar + world times) and Caffeine
cat > $C/usr/local/bin/clock-panel <<'S'
#!/bin/sh
echo "<txt> $(date '+%a %d %b  %I:%M %p') </txt><txtclick>/usr/local/bin/clock-popup</txtclick>"
S
cat > $C/usr/local/bin/clock-popup <<'S'
#!/bin/sh
t() { TZ=$1 date '+%a %I:%M %p'; }
yad --calendar --title=Clock --undecorated --close-on-unfocus --no-buttons --mouse \
  --text="Chicago:  $(t America/Chicago)
California:  $(t America/Los_Angeles)
Bengaluru:  $(t Asia/Kolkata)"
S
chmod +x $C/usr/local/bin/clock-panel $C/usr/local/bin/clock-popup
printf '%s\n' xfce4-genmon-plugin yad caffeine tzdata >> config/package-lists/desktop.list.chroot

# Use your own photo if wallpaper.jpg sits next to build.sh
if [ -f ../wallpaper.jpg ]; then
  cp ../wallpaper.jpg $C/usr/share/backgrounds/wallpaper.jpg
  sed -i 's|backgrounds/dusk.svg|backgrounds/wallpaper.jpg|' $C/usr/local/bin/first-login
fi

# File / Edit / View / Settings buttons for the top bar
cat > $C/usr/local/bin/bar-item <<'S'
#!/bin/sh
echo "<txt> $1 </txt><txtclick>/usr/local/bin/bar-menu $1</txtclick>"
S
cat > $C/usr/local/bin/bar-menu <<'S'
#!/bin/sh
case "$1" in
  File) items="New window|thunar
Home|thunar $HOME
Share folder|thunar $HOME/Share" ;;
  Edit) items="Text editor|mousepad
Clipboard send (LocalSend)|localsend_app" ;;
  View) items="Show desktop|xdotool key super+d
Appearance|xfce4-appearance-settings
Display|xfce4-display-settings" ;;
  Settings) exec xfce4-settings-manager ;;
esac
pick=$(echo "$items" | cut -d'|' -f1 | yad --list --single-click --column="$1" --no-headers --no-buttons \
  --undecorated --close-on-unfocus --mouse --width=230 --height=140 \
  --dclick-action='sh -c "echo %s; kill $YAD_PID"')
cmd=$(echo "$items" | awk -F'|' -v p="${pick%|}" '$1==p{print $2}')
[ -n "$cmd" ] && exec sh -c "$cmd"
S
chmod +x $C/usr/local/bin/bar-item $C/usr/local/bin/bar-menu
printf '%s\n' xdotool mousepad >> config/package-lists/desktop.list.chroot

# Performance indicator for the top bar
cat > $C/usr/local/bin/perf-status <<'S'
#!/bin/sh
s=Off
grep -qx performance /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null && s=On
echo "<txt> ⚡ Performance $s </txt><txtclick>/usr/local/bin/perf-toggle</txtclick>"
S
chmod +x $C/usr/local/bin/perf-status

# Pinned dock apps, in order
D=$C/etc/skel/.config/plank/dock1/launchers
mkdir -p $D
ls_desktop=$(dpkg-deb -c config/packages.chroot/localsend_*.deb | grep -oE '[^/ ]+\.desktop' | head -1)
order=""
for app in thunar.desktop firefox-esr.desktop xfce-settings-manager.desktop xfce4-terminal.desktop "$ls_desktop"; do
  n=${app%.desktop}
  printf '[PlankDockItemPreferences]\nLauncher=file:///usr/share/applications/%s\n' "$app" > "$D/$n.dockitem"
  order="$order'$n.dockitem', "
done
sed -i "/^touch \"\$mark\"/i gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ dock-items \"[${order%, }]\"" $C/usr/local/bin/first-login

lb build
ls -lh *.iso
