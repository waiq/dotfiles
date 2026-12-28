# Compatibility exports/aliases ported from legacy roles.
export DROPBOX_PATH="${DROPBOX_PATH:-$HOME/Dropbox}"

if command -v flatpak >/dev/null 2>&1; then
  alias bambustudion='flatpak run --env=GLYCIN_DISABLE_SANDBOX=i-know-the-risks com.bambulab.BambuStudio'
  alias discord='flatpak run com.discordapp.Discord'
  alias freecad='flatpak run org.freecad.FreeCAD'
fi
