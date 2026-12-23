# dmgbuild 配置：ScreenRec DMG 安装包版式
# 使用方式：dmgbuild -s dmg_settings.py "ScreenRec" <输出.dmg>
import os

# dmgbuild 以 exec 方式加载本文件，没有 __file__；路径由 make_dmg.sh 通过 -D 传入
root = defines.get("root", os.getcwd())
here = defines.get("here", os.path.join(root, "dmg"))
app_name = "ScreenRec.app"

# 内容：App + Applications 快捷方式
files = [os.path.join(root, app_name)]
symlinks = {"Applications": "/Applications"}

# 窗口与图标布局（与 dmg/background*.png 中的卡槽、箭头对齐）
window_rect = ((220, 160), (540, 368))
icon_locations = {
    app_name: (140, 185),
    "Applications": (400, 185),
}
icon_size = 96
text_size = 13
label_pos = "bottom"
arrange_by = None

# 背景图（自动合并 background.png + background@2x.png 为 HiDPI TIFF）
background = os.path.join(here, "background.png")

# 卷图标
icon = os.path.join(root, app_name, "Contents", "Resources", "AppIcon.icns")

# 隐藏多余界面元素，界面简洁
# （不要设 hide_extensions：SetFile -a E 会在 App 包上写入 FinderInfo，导致 codesign --verify --strict 失败）
show_toolbar = False
show_status_bar = False
show_tab_view = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

# 输出压缩
format = "UDZO"
filesystem = "HFS+"
