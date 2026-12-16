# dmgbuild settings for the Lid on Charger installer window.
# Called from scripts/make-dmg.sh with -D app=<path> -D background=<path>.
import os

app = defines["app"]  # noqa: F821 (provided by dmgbuild)
appname = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}

background = defines["background"]  # noqa: F821
window_rect = ((200, 120), (640, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

arrange_by = None
icon_size = 112
text_size = 13
icon_locations = {
    appname: (160, 200),
    "Applications": (480, 200),
}
