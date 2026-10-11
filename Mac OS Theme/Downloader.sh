#!/bin/bash

# Download (or update) the WhiteSur macOS themes for Ubuntu and export the installer
# Usage: ./Downloader.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME_DIR="$HOME/MacOS-Theme"

# File to store logs
LOG_FILE="$SCRIPT_DIR/logs.txt"

# Remove the existing log file if it exists
rm -f "$LOG_FILE"

# Redirect stdout and stderr to a single log file
exec > >(tee "$LOG_FILE") 2>&1

if [[ "$EUID" -eq 0 ]]; then
    echo "Do not run this script with sudo. Run it as your normal user: ./Downloader.sh"
    exit 1
fi

if ! command -v git &> /dev/null; then
    echo "Installing git..."
    if ! { sudo apt-get update && sudo apt-get install -y git; }; then
        echo "Failed to install git"
        exit 1
    fi
fi

# Download the MacOs themes for Ubuntu. Existing clones are updated instead,
# so re-running this script always gets the latest theme (needed for new GNOME versions).
echo "Downloading the MacOs themes for Ubuntu..."
echo
mkdir -p "$THEME_DIR"
cd "$THEME_DIR" || exit 1

for repo in WhiteSur-gtk-theme WhiteSur-icon-theme WhiteSur-wallpapers WhiteSur-cursors; do
    if [ -d "$repo/.git" ]; then
        echo "Updating $repo..."
        if ! git -C "$repo" pull --ff-only; then
            echo "Failed to update $repo. Delete $THEME_DIR/$repo and run this script again."
            exit 1
        fi
    else
        rm -rf "$repo"
        echo "Downloading $repo..."
        if ! git clone --depth 1 "https://github.com/vinceliuice/$repo.git"; then
            echo "Failed to download $repo"
            exit 1
        fi
    fi
    echo
done
echo "Download Complete"
echo

# Export installer script
echo "Exporting the installer script to $THEME_DIR"
cat << 'INSTALLER_EOF' > "$THEME_DIR/installer.sh"
#!/bin/bash
# Usage: ./installer.sh   (run as your normal user, NOT with sudo)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# File to store logs
LOG_FILE="$SCRIPT_DIR/logs.txt"

# Remove the existing log file if it exists
rm -f "$LOG_FILE"

# Redirect stdout and stderr to a single log file
exec > >(tee "$LOG_FILE") 2>&1
echo "Log file created at $LOG_FILE"

# ---------------------------------------------------------------------------
# Theme options (keep in sync with Instructions.txt)
# ---------------------------------------------------------------------------
ACCENT="blue"          # default|blue|purple|pink|red|orange|yellow|green|grey
OPACITY="normal"       # normal|solid
WALLPAPER_SIZE="4k"    # 1080p|2k|4k

GTK_OPTS=(-o "$OPACITY" -a normal -t "$ACCENT" -s standard -m -N glassy -f -HD --round --shell -i apple -sf)

# Name of the installed theme, e.g. WhiteSur-Dark-blue or WhiteSur-Dark-solid-blue
THEME_NAME="WhiteSur-Dark"
[[ "$OPACITY" == "solid" ]] && THEME_NAME+="-solid"
[[ "$ACCENT" != "default" ]] && THEME_NAME+="-$ACCENT"

# GNOME's own accent colour. GNOME 47+ shell styles some widgets (e.g. the
# quick-settings arrow buttons) with it, so it must match the theme accent or
# Ubuntu's default orange leaks through.
case "$ACCENT" in
    default) GNOME_ACCENT="blue" ;;
    grey)    GNOME_ACCENT="slate" ;;
    *)       GNOME_ACCENT="$ACCENT" ;;
esac

FAILED=()

# Run a command, record it if it fails, and keep going
run() {
    if ! "$@"; then
        echo "FAILED: $*"
        FAILED+=("$*")
    fi
}

ask() {
    local response
    while true; do
        read -rp "$1 [y/n]: " response
        case $response in
            [Yy]* ) return 0 ;;
            [Nn]* ) return 1 ;;
            * ) echo "Please answer with 'y' or 'n'" ;;
        esac
    done
}

if [[ "$EUID" -eq 0 ]]; then
    echo "Do not run this script with sudo. Run it as your normal user: ./installer.sh"
    echo "It will ask for your password when root access is needed."
    exit 1
fi

# Check if required directories exist
for dir in "WhiteSur-gtk-theme" "WhiteSur-icon-theme" "WhiteSur-wallpapers" "WhiteSur-cursors"; do
    if [ ! -d "$SCRIPT_DIR/$dir" ]; then
        echo "Error: Required directory $dir not found in $SCRIPT_DIR"
        echo "Please clone the WhiteSur repositories into $SCRIPT_DIR first"
        exit 1
    fi
done

echo "Installing required packages and extension manager..."
if ! { sudo apt-get update && sudo apt-get install -y gnome-tweaks gnome-shell-extension-manager \
        gnome-shell-extensions sassc libglib2.0-dev-bin libxml2-utils; }; then
    echo "Failed to install required packages"
    exit 1
fi
echo

if command -v ubuntu-drivers &> /dev/null; then
    if ask "Would you like to install recommended proprietary drivers (ubuntu-drivers install)?"; then
        run sudo ubuntu-drivers install
    fi
    echo
fi

if ! ask "Would you like to install the macOS theme on your system now?"; then
    echo
    echo "Installation aborted by user."
    exit 0
fi

echo "Proceeding with the installation..."
echo

# ---------------------------------------------------------------------------
# GTK / GNOME Shell theme
# ---------------------------------------------------------------------------
cd "$SCRIPT_DIR/WhiteSur-gtk-theme" || exit 1
echo "Removing previously installed WhiteSur themes so no stale builds are left behind..."
run sudo ./install.sh -r
run ./install.sh -r
echo
echo "Installing the theme system-wide (sudo mode)..."
run sudo ./install.sh "${GTK_OPTS[@]}"
echo
echo "Installing the theme for your user, including the gtk4.0 config for libadwaita..."
run ./install.sh "${GTK_OPTS[@]}" -l
echo
echo "Theme installation complete"
echo

if ask "Would you like to apply the WhiteSur theme to the GDM login screen too?"; then
    run sudo ./tweaks.sh -g
fi
echo

# Ubuntu Dock and Dash to Dock share this schema; let the shell theme style the dock
if [ -d "$HOME/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com" ]; then
    echo "Applying Dash to Dock fix..."
    run ./tweaks.sh -d
fi
gsettings set org.gnome.shell.extensions.dash-to-dock apply-custom-theme true 2> /dev/null
echo

# ---------------------------------------------------------------------------
# Icons
# ---------------------------------------------------------------------------
cd "$SCRIPT_DIR/WhiteSur-icon-theme" || exit 1
echo "Installing the icons system-wide (sudo mode)..."
run sudo ./install.sh -b -t all
echo
echo "Installing the icons for your user..."
run ./install.sh -b -t all
echo
echo "Icon installation complete."
echo

# ---------------------------------------------------------------------------
# Wallpapers (both scripts install into the current user's home)
# ---------------------------------------------------------------------------
cd "$SCRIPT_DIR/WhiteSur-wallpapers" || exit 1
echo "Installing the wallpapers..."
run ./install-wallpapers.sh -s "$WALLPAPER_SIZE"
echo
echo "Registering the wallpapers in GNOME Settings > Appearance..."
# install-gnome-backgrounds.sh never creates this folder; if it is missing the first
# XML gets copied to this path as a plain file and every later run fails
PROPERTIES_DIR="$HOME/.local/share/gnome-background-properties"
[ -f "$PROPERTIES_DIR" ] && rm -f "$PROPERTIES_DIR"
mkdir -p "$PROPERTIES_DIR"
run ./install-gnome-backgrounds.sh -s "$WALLPAPER_SIZE"
# It also leaves the folder placeholder unfilled in the Nord wallpaper list
[ -f "$PROPERTIES_DIR/Mojave-nord.xml" ] && \
    sed -i "s|@BACKGROUNDDIR@|$HOME/.local/share/backgrounds|g" "$PROPERTIES_DIR/Mojave-nord.xml"
echo
echo "Wallpaper installation complete."
echo

# ---------------------------------------------------------------------------
# Cursors
# ---------------------------------------------------------------------------
cd "$SCRIPT_DIR/WhiteSur-cursors" || exit 1
echo "Installing the cursor theme system-wide (sudo mode)..."
run sudo ./install.sh
echo
echo "Installing the cursor theme for your user..."
run ./install.sh
echo

# ---------------------------------------------------------------------------
# Apply everything to the current GNOME session
# ---------------------------------------------------------------------------
echo "Applying theme settings..."
run gnome-extensions enable user-theme@gnome-shell-extensions.gcampax.github.com
# 'Light Style' forces the light shell stylesheet and fights the dark WhiteSur shell theme
gnome-extensions disable light-style@gnome-shell-extensions.gcampax.github.com 2> /dev/null
run gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
run gsettings set org.gnome.desktop.interface accent-color "$GNOME_ACCENT"
run gsettings set org.gnome.desktop.interface gtk-theme "$THEME_NAME"
run gsettings set org.gnome.desktop.interface icon-theme 'WhiteSur-dark'
run gsettings set org.gnome.desktop.interface cursor-theme 'WhiteSur-cursors'
run gsettings set org.gnome.shell.extensions.user-theme name "$THEME_NAME"
run gsettings set org.gnome.desktop.wm.preferences button-layout 'close,minimize,maximize:'
echo

if [ ${#FAILED[@]} -eq 0 ]; then
    echo "Installation completed successfully."
else
    echo "Installation finished with ${#FAILED[@]} failed step(s):"
    printf '  - %s\n' "${FAILED[@]}"
    echo "See $LOG_FILE for details."
fi
echo
echo "Please log out and log back in to apply all the changes."
[ ${#FAILED[@]} -eq 0 ]
INSTALLER_EOF
chmod +x "$THEME_DIR/installer.sh"
echo "Installation script created"
echo

# Create Instructions.txt
cat << 'INSTRUCTIONS_EOF' > "$THEME_DIR/Instructions.txt"
# Mac OS theme installation instructions

# Automatic installation
Open a terminal in the ~/MacOS-Theme folder and run "./installer.sh" (as your normal user, NOT with sudo).
It will ask for your password when root access is needed. Log out and log back in when it finishes.

# Manual installation (what installer.sh does, step by step)
Run every command as your normal user unless it starts with "sudo".

1. Install the required packages:
    "sudo apt-get update && sudo apt-get install -y gnome-tweaks gnome-shell-extension-manager gnome-shell-extensions sassc libglib2.0-dev-bin libxml2-utils"
2. Open terminal from the ~/MacOS-Theme folder.
3. Go to ~/MacOS-Theme/WhiteSur-gtk-theme by "cd WhiteSur-gtk-theme" using terminal.
4. Remove any old WhiteSur builds first: "sudo ./install.sh -r" and then "./install.sh -r".
5. Install the theme system-wide (without -l, libadwaita must not be installed with sudo):
    "sudo ./install.sh -o normal -a normal -t blue -s standard -m -N glassy -f -HD --round --shell -i apple -sf"
6. Install the theme for your user, including the gtk4.0 config for libadwaita:
    "./install.sh -o normal -a normal -t blue -s standard -m -N glassy -f -HD --round --shell -i apple -sf -l"
7. (Optional) Apply the theme to the GDM login screen: "sudo ./tweaks.sh -g"
8. Let the dock use the shell theme: "gsettings set org.gnome.shell.extensions.dash-to-dock apply-custom-theme true"
    If you use the Dash to Dock extension (instead of Ubuntu Dock), also run "./tweaks.sh -d".
9. Go to ~/MacOS-Theme/WhiteSur-icon-theme by "cd ../WhiteSur-icon-theme" using terminal.
10. Install the icons: "sudo ./install.sh -b -t all" and then "./install.sh -b -t all".
11. Go to ~/MacOS-Theme/WhiteSur-wallpapers by "cd ../WhiteSur-wallpapers" using terminal.
12. Install the wallpapers: "./install-wallpapers.sh -s 4k"
13. Register the wallpapers in GNOME Settings > Appearance:
    mkdir -p ~/.local/share/gnome-background-properties   (the script does not create this folder itself)
    ./install-gnome-backgrounds.sh -s 4k
    sed -i "s|@BACKGROUNDDIR@|$HOME/.local/share/backgrounds|g" ~/.local/share/gnome-background-properties/Mojave-nord.xml
14. Go to ~/MacOS-Theme/WhiteSur-cursors by "cd ../WhiteSur-cursors" using terminal.
15. Install the cursor theme: "sudo ./install.sh" and then "./install.sh".
16. Apply the theme settings:
    gnome-extensions enable user-theme@gnome-shell-extensions.gcampax.github.com
    gnome-extensions disable light-style@gnome-shell-extensions.gcampax.github.com
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
    gsettings set org.gnome.desktop.interface accent-color 'blue'
    gsettings set org.gnome.desktop.interface gtk-theme 'WhiteSur-Dark-blue'
    gsettings set org.gnome.desktop.interface icon-theme 'WhiteSur-dark'
    gsettings set org.gnome.desktop.interface cursor-theme 'WhiteSur-cursors'
    gsettings set org.gnome.shell.extensions.user-theme name 'WhiteSur-Dark-blue'
    gsettings set org.gnome.desktop.wm.preferences button-layout 'close,minimize,maximize:'
17. Log out and log back in.

# Notes
- The accent-color in step 16 must match the theme accent (-t). On GNOME 47+ the shell uses it for some
  widgets (e.g. the quick-settings arrow buttons), so Ubuntu's default orange shows through otherwise.
- To use the solid (non-transparent) variant, replace "-o normal" with "-o solid" in steps 5 and 6, and use
  'WhiteSur-Dark-solid-blue' as the theme name in step 16.
- "-i apple" replaces the workspace dashes in the top-left corner of the panel with the Apple logo.

# Preffered extensions
1. Alphabetical App Grid by Stuart Hayhurst
2. Apps Menu by fmuellner
3. Blur my Shell by aunetx
4. Clipboard Indicator by Tudmotu
5. Compiz alike magic lamp effect by hermes83
    For this effect to work go to terminal and type "gsettings set org.gnome.shell.extensions.dash-to-dock click-action 'minimize'"
6. Dash to Dock by michele_g
7. Emoji Copy by FelipeFTN
8. Extension List by grroot
9. Net speed Simplified by Prateek SU
10. Search Light by icedman
11. User Themes by fmuellner
INSTRUCTIONS_EOF
echo "Instructions created at $THEME_DIR/Instructions.txt"
echo

while true; do
    read -rp "Would you like to run the installer now? [y/n]: " response
    case $response in
        [Yy]* ) exec "$THEME_DIR/installer.sh" ;;
        [Nn]* ) break ;;
        * ) echo "Please answer with 'y' or 'n'" ;;
    esac
done

echo
echo "To install later, run: cd ~/MacOS-Theme && ./installer.sh"
