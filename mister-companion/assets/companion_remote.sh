#!/bin/sh

TITLE="MiSTer Companion Remote by Anime0t4ku"
SCRIPT_VERSION="4.8.0"
SCRIPT_PATH="/media/fat/Scripts/companion_remote.sh"

BASE="/media/fat/Scripts/.config/companion_remote"
DAEMON="$BASE/companion_remote_daemon"
CONFIG="$BASE/config.ini"
LOG="$BASE/companion_remote.log"
PID="$BASE/companion_remote.pid"

STARTUP="/media/fat/linux/user-startup.sh"
STARTUP_DIR="/media/fat/linux"

PORT="9191"
HOST="0.0.0.0"
WS_PATH="/remote/v1"

UNATTENDED=0
COMMAND=""

mkdir -p "$BASE"

print_line() {
    printf '%s\n' "$1"
}

has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

dialog_box() {
    clear
    dialog --clear --title "$TITLE" "$@"
    RESULT=$?
    clear
    sleep 0.3
    return $RESULT
}

show_message() {
    dialog_box --msgbox "$1" 14 82
}

log_line() {
    mkdir -p "$BASE" 2>/dev/null
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG"
}

ensure_base() {
    mkdir -p "$BASE" 2>/dev/null
}

write_default_config() {
    ensure_base

    if [ ! -f "$CONFIG" ]; then
        cat > "$CONFIG" <<EOF
[server]
host=$HOST
port=$PORT
path=$WS_PATH

[input]
virtual_keyboard=true
virtual_controller=true
EOF
    fi
}

create_daemon_file() {
    ensure_base

    cat > "$DAEMON" <<'PYEOF'
#!/usr/bin/env python3
import argparse
import collections
import datetime
import platform
import base64
import hashlib
import json
import os
import signal
import shlex
import shutil
import socket
import struct
import subprocess
import sys
import time
import threading
import fcntl
import glob
import select
import termios
import urllib.parse
import re
from html import escape as xml_escape

DAEMON_VERSION = "__COMPANION_REMOTE_VERSION__"

UINPUT_PATH = "/dev/uinput"

UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_SET_ABSBIT = 0x40045567

EV_SYN = 0x00
EV_KEY = 0x01
EV_ABS = 0x03

SYN_REPORT = 0
BUS_USB = 0x03


BTN_SOUTH = 304
BTN_EAST = 305
BTN_WEST = 307
BTN_NORTH = 308
BTN_TL = 310
BTN_TR = 311
BTN_SELECT = 314
BTN_START = 315
BTN_MODE = 316

KEY_CODES = {
    "KEY_ESC": 1,
    "KEY_1": 2,
    "KEY_2": 3,
    "KEY_3": 4,
    "KEY_4": 5,
    "KEY_5": 6,
    "KEY_6": 7,
    "KEY_7": 8,
    "KEY_8": 9,
    "KEY_9": 10,
    "KEY_0": 11,
    "KEY_MINUS": 12,
    "KEY_EQUAL": 13,
    "KEY_BACKSPACE": 14,
    "KEY_TAB": 15,
    "KEY_Q": 16,
    "KEY_W": 17,
    "KEY_E": 18,
    "KEY_R": 19,
    "KEY_T": 20,
    "KEY_Y": 21,
    "KEY_U": 22,
    "KEY_I": 23,
    "KEY_O": 24,
    "KEY_P": 25,
    "KEY_LEFTBRACE": 26,
    "KEY_RIGHTBRACE": 27,
    "KEY_ENTER": 28,
    "KEY_LEFTCTRL": 29,
    "KEY_A": 30,
    "KEY_S": 31,
    "KEY_D": 32,
    "KEY_F": 33,
    "KEY_G": 34,
    "KEY_H": 35,
    "KEY_J": 36,
    "KEY_K": 37,
    "KEY_L": 38,
    "KEY_SEMICOLON": 39,
    "KEY_APOSTROPHE": 40,
    "KEY_GRAVE": 41,
    "KEY_LEFTSHIFT": 42,
    "KEY_BACKSLASH": 43,
    "KEY_Z": 44,
    "KEY_X": 45,
    "KEY_C": 46,
    "KEY_V": 47,
    "KEY_B": 48,
    "KEY_N": 49,
    "KEY_M": 50,
    "KEY_COMMA": 51,
    "KEY_DOT": 52,
    "KEY_SLASH": 53,
    "KEY_RIGHTSHIFT": 54,
    "KEY_KPASTERISK": 55,
    "KEY_LEFTALT": 56,
    "KEY_SPACE": 57,
    "KEY_CAPSLOCK": 58,
    "KEY_F1": 59,
    "KEY_F2": 60,
    "KEY_F3": 61,
    "KEY_F4": 62,
    "KEY_F5": 63,
    "KEY_F6": 64,
    "KEY_F7": 65,
    "KEY_F8": 66,
    "KEY_F9": 67,
    "KEY_F10": 68,
    "KEY_NUMLOCK": 69,
    "KEY_SCROLLLOCK": 70,
    "KEY_KP7": 71,
    "KEY_KP8": 72,
    "KEY_KP9": 73,
    "KEY_KPMINUS": 74,
    "KEY_KP4": 75,
    "KEY_KP5": 76,
    "KEY_KP6": 77,
    "KEY_KPPLUS": 78,
    "KEY_KP1": 79,
    "KEY_KP2": 80,
    "KEY_KP3": 81,
    "KEY_KP0": 82,
    "KEY_KPDOT": 83,
    "KEY_F11": 87,
    "KEY_F12": 88,
    "KEY_RIGHTCTRL": 97,
    "KEY_KPSLASH": 98,
    "KEY_RIGHTALT": 100,
    "KEY_HOME": 102,
    "KEY_UP": 103,
    "KEY_PAGEUP": 104,
    "KEY_LEFT": 105,
    "KEY_RIGHT": 106,
    "KEY_END": 107,
    "KEY_DOWN": 108,
    "KEY_PAGEDOWN": 109,
    "KEY_INSERT": 110,
    "KEY_DELETE": 111,
    "KEY_PAUSE": 119,
    "KEY_LEFTMETA": 125,
    "KEY_RIGHTMETA": 126,
}

CONTROLLER_BUTTONS = {
    "a": BTN_SOUTH,
    "b": BTN_EAST,
    "x": BTN_WEST,
    "y": BTN_NORTH,
    "l": BTN_TL,
    "r": BTN_TR,
    "lb": BTN_TL,
    "rb": BTN_TR,
    "select": BTN_SELECT,
    "start": BTN_START,
    "mode": BTN_MODE,
    "home": BTN_MODE,
}

running = True

LOGO_PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAUAAAABQCAYAAABoMayFAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGYktHRAAAAAAAAPlDu38AAAAJcEhZcwAAFIEAABSBAZWvy6IAAAAHdElNRQfqDB4SBjqByVbDAAAmp0lEQVR42u2dd9xdVZnvvyuFhARIIEhvAQxVAgiC9B5CAoxtxDKWO3ZmcOQOcwUVRBFFRB312pWLytVrGRUIEEInoRmKoUNI6AlJSO953/c3fzxr5ex35+x99jl7nZLc8/t89ue0fdbea+21nvX0B7rooosuuuiiiy662PghCUmFzh3U7pvtoosuumgEkhwwBBgBjAK2xmja68BMoKdWG10C2EUXXXQ0JA0CtgC2AXYC9gD2BHbDiN4a4AVgBvAY8AoFiB+Aa3fnqnQ23Fc4ytyngF7nOq6bUeB3wAFsOD5KvQ+flRyLICbEHp+E+JFuuNbnWt9vcKm8/jrn0vOpkWukr1X3cNTzW5Fn0azn1k74Pm0GbAW8CdgVI3J7AXtjRG97f85i4EngPuB+4ClgvnOut97rdtQIStofOA9jaQdiizu9wIve8wBgFnCpc25RG/oyBvgwsCX1L56wiPsSx0LgaufcPN/+gX6sRqXGKPwvtNHrj57Esc5/9xDwG+dcX04/AA4ExmG78GBMchiEPaNBVJ5T1pHc0NKf05tc1sZXbQyTfe1LvJ8NfMM5t0zSLsCFwLZsSAjT18l6TrWImDK+U8nPfRmvM4GfOOfWsBFC0kBsXWwH7I4RuDH+dTdgB4yzG+z7uwB4ArjXH48Dc5xza8veS6eJwB8CPhmxvXXAM8CPWtUBTzCOBb4DvDVi0zOAqxOf/wfw8ZJtfqEG8RsKnAN8EduJNxbcjD17gLOAT9Nhm31J/B74Ybtvohb8WhiKia47A28G9vXHnpg4u7U/J4klwCPAg8A04FHgJWBlbK63YwigpB2BCZGbHQz8q6QpzrmZLejDIOC9wNcxFj4m7khwfzsAp5Rs7w3glpy+7AFcBHwQ2LxJQ9Ys3OGcWy1pc2AimxbxA7jTOVdIx9UqeHXMMCpc3T7AAf51D0x83RKTANJYhRG4h4GpGOGbCSxxzjWqeiiEjiGAwAnYYMXGfsBnJF3QiI6gKCRtAfwbcAGmx4iJ1fQnVkdRfqwexvQo6X4MxMTdrwKHNmm4molFwF3+/X7A4e2+ociYh3FFbYMndsMxUXU0Ns4HYpzd7pi6YXOyNx5hKp3HgHswovc48Hoz12g1dAQBlDQY+AeMY2sGPgRcB9zZpPvfCbgM45aa0YdngOn+WgOAMzFlcBnc5JxbmerHKEyv+K+YaLIxYgYVwn4Sthg3JTyGcUctQYKz2x5Tg+wPvIX+xG5ogab6MOI9HZiCEb5ngRXtNOZ0BAHEBvO4JrY/Cjhf0kPOuWUxG5Z0EPBtbLE160muF38xceL4ku29DtyW6AMYp/RVTLQe2KR+tAK3eePHcIyT3dRwZ3rjigU/D4ZgRG1PTIQ9yL+OxqyzRYhdwBrMJeUhbL5NA2Z2kvGmUwjgeIydbibGAe8BfhmjMb8zjgOuwnbFZmElptQPOAHbecvgQYyrRNIwjEO+ELPAbcxYTIWw7wsc0u4bioxlVMT70vDSxJbYc98fG6+DMGPFDpiYW8+m3oNxeU8BD2AW2xmYxbajdJYBbSeAkkZgIl2zsRnwWUm3OedeLHnPmwEfBS7FRINm4mlsBw3XnUB1RXLh2wdudM6t8e1dBpxLeZG6EzAD0yUBnIhx/psSnsbcQRqC1+9ug4myYzGu/yBMqtiG+jn/HmA+FRXNA9gzeIUmWGybgbYTQOwhHNyiax0EfErSRY1alySNBD6P6cmGteCeb3POLfDvxwBvL9neq8AdifbOYdMgfgBTnHNLPVd7artvpgm42zm3sOjJnuBtiz3nQ4G3YWtgN4zzq5dCraNC8B7CJIlA8Nqqy2sUbSWAXudwNuZg2yp8FDOI3NfA/e4BXAG8i9boyVYAkxOfTwJ2LNnmNMxBHODkCO11ChYDt/r3Y9j0xN/VwO15J3iRdltMhD0MOJIKwatXnAUjeK9T4fAexDjsjYbDq4V2c4C70fqdenvMIPLhepTJkt6GOTcf1cJ7fRJzCMX7tJ1esr1eTPxd540Esf0u24lHqYiHx2MK+00Js/BzIcDrobfCIigOw+bmIZhIuwX1E7y1wFxM1A4E7wlMali1KRC8NNpNAE/AHl6rMQHjPH9b60S/q54NXEnroyFuTYg8+2CTvAxmA3f79wcQN1Kl3bjJW3+HUN5JvBMxDZjrXcZ2wZ7dccAR2NzYivoJ3hpgDma0mA78DSN4rwGrN0WCl0bbCKCfqGfTHpeLzYF/k3Snc25Ozj0OxULzvkTrFerL6O/8vAyzOA+lfzxttUQA1Q6H+V297M8dhym+y0DYwrwbE0HXYorxZCwy1I75zfo+/Xs6+YH89VZgvmX4sbkO4whDPDkZ7YXP2wPvJm7Ey1rgRey59dI/Vjk9hkXG+c/OOUl6J+Zvugemg3ZYrOz8Au04TKydiRG76ZiUMaeTXFNaibaReEljMf1Ws62ombcAfNE5d3nG/W2DEb5PUZ/vUyzcD4x3zi2O3nEz5EyivDg/C5jgnHu65aMTdzzeA1xLXCf2a4H/wNyY0htCv8sXbG81RkhHUJmPRbMmJTeiHmBRjEQCmwLaKQKfTvuIH9hk+ISkG5xzM5I/SNoLE3nPppzLSRlMaQbx8zgUU46XxQ2YvmijhVdxjCcu8VsB/Mo591oTbnmJP4r2L7xNEscBPm692m89jXhI+OuMoqJ7TGf/Sb8WfQ/Z2YF6sQ3muUY52LYQQO/7N7Ed105hd+A8SZ8JO6KkozBjx9vaeF9L8eKvV3Tvh4mrRcWl8BrErl5sUT7vHVLHU97yHjLtjPFEJH3trPuq9V29EDDXObeiwf/vAhwT4T6SeBwfulhXR4wobYc5JR+OWeizUonVSjNW7+fw3a+B39V53wMwhuZLWIYXalwn66DKZxLf97usb/sh4B2YPrNutIsDPIzW+f7VwnuAv0qaBLwP+BrlIy3KYoY/wLjkazCjRV+B/1bLMTcAc6F4nxftY1jeB2FO1JdQXTeXdV+x4YBrJH25QS7g7ViYV0xMKeKv5wle8NM7HDNojMUyCbUrA8+Bkl5xzk0tcrKkrTBH+v9JexzPH67HNzKNlhNAzyqfRWt9//KwFfBlzDL8PuJncmkEU5xzS/37YzBxtayz8nTn3CpJpxAn646jcxImnAe8IOkn9VguE5xLzHWwlIpBJn29wZh7zhjMihsck3fF/PQ6AbsB35L0fufcrLwTJb0Z2wTfQfMSmeRhBXBjmQbawQHuQud56R9K56R+WoxfQN6TfyLlid8iKotyAu0x6jQTw7BNbBYZxCcDu9Ic8TetU94G+AAWnncAtgZaEUXUKI4AviHpE9X00H7jGAd8gzi65EbxOD5MtFG0gwAeh3mqd1Edj1KJZ92dOFlyHgEe8+nhT2h3B5uEHYArJZ1Th1X6KMydJCZuSxINSftihGIiG1eWnXcCsyRdnLQY+7yXn8HyXrY71djNZcRfaLGF04sAZ9N+B+xOxi2JlF3HE0cfOdlHvbwdS3O0qWIs8HVJNUVzz103TfyVNEDSGcAfaJ+/axkMxHR7J4YvJO2GlZe4jPYTv0X0z5LUEFrt4rEPVi+ji+pYiI9njZT5BcxJNsTInkR7dDWtxMmY1bwWdgWOjnztx7GEpWDGtWuwTMkbM1bDeoPNl2le0t96MZ3KWDeMVnNip7HpBN83A8k09XtTPvML2ER5yr9/nUpUyKaKl7EasbVwNE0Sf30E0T9RnksKESS1okequYyko2AaQVKfuTedpbufVML1aT1aRgAlbUln+P51MiYnHuqJVHyqyuBm59wq//57GEfyrnZ3tIm4A4tlzURC/I0pliatv8GtpVEsw0TNB7CQul6yaz2nfeZCnw4BvkA5g9eUREnZk7DKbp2AOVSkmlJoJQd4MJtW8H1sLMCnO/IcxPgIbc4lkULJObdQ0gWYwSC2+NcJWIVxBrXO2434WX2S3NKJmENzo/gLFqa5rtEGJO2KpbdvFEvwqdh8JqIJdI7kMA14LkZDrdQBTiS+j11TS+a1GElRdV/iVDN7EEuAsB7OudlY9bpn2t3hJuAJ3+daOJr4zu63OueWREhbtg74a0niN5Ty5UAfoULQ96O9kVFJ9AI3xIplbgkHKGl74heoWYKxwRMpt9M1eu0tiCtCTU6IqidTjoMA2xxuqhYd4ZybLulzwC/YtHSyNzvn3sgdlOaJv0Ek24dyks4CYI5fM1kEzOW89mG+hkeU7NNNCW+EU4lj9X0dk0pWUckaFFCEmXFY1ps7CpxbCK0SgY/CuJqYeBjzRdqO1lqW78VSCZ0bsc3XqYi/w4kj/r5KfhnQm4GPY8R2M2wuDKR6vGgaeQsz/KaMtgb4aw3DFumISGO4GLipwHl70Bzrb+CWTqJcMtZRwG8wTjCLKGTFzYbXYZQLS5tPxZ1nS8on4gUjfO/HOMuixp1qEA3G/VZD0wmg33HPIj6XdoNzbrakH2PseSu4wNuAz2I1QWKO3d+oiKoHEied+33A81k/+owfk/yxATKyiDRiQa5moezDxKqbiUcAHyYVgZGBYzAXmJgI4u8wyks6mxE/NrlePEhFHfMW4sTtTwWmdVoarlZwgKOJH30wh0qy0BuwUoGnNbEPAv6KFUIaSvwaxjc751b796dSPlFpHz71faMNJAwJjezSNc+XdBwWEhYLk5xzy3NvxHzZmmn93ZfOCalsFMKYizAfTwNGlmyzDxOpO4r4QWuMICcRX+F8L55j8kkDfoTlBWsGerEUQZ9yzr3i+xOTg5iDF1V9Zo0YutKXgHuaNB6l4SM1ziSeVXEuxWKARxPf+juDikPuSbQ/QqIsXqGijhlJHMbiJSLWM46JpnKA3hoVc6KDEaTrU7vJFEwJfVbkLvQAP8VcEhb5NP5nRO7PA1RM+mOJE1w+FcuO4jBr8i7018lB8ZxsWanq89LcJ/V+A7F5NgTLeDIKE6vKKumTuJdiVu1jict1QkX8HU58Q187cA+VqoEHEyeSZRrFnNNbjmaLwAdgpfliYjap3cQ5t8LrAk/E6p3GwBrMcfgrCdFqDHEXbrDUBmJ+GuVdhXp8m72SRgHfx4hgVi7Beo0cnYZCbhE+Dn08caWexVQ4z/3Y+EtxrsOYix7/eRzl11MPpp7obXfnqqHZBHA88UWCOzGWOo07MCvgP0a4xkqs/u+VCdcUMIvpDhH78iqemHuxMEao0QvYjgu2IA+gEhq1KeIF8q3dAXsRfzNOir8nU87y2oMVUYqlJ1OB30JEScgaPpOKOmYUcarrzaYyHzsOTSOAfkGfEbnZNdhusgE345xb7bnAUymXqHMZcCnw/VQaoGHEcU9J4j4q4kYgVmVxN5XKb6fROYk2m4XbMcJRCycQP5TrFl+KcwvKi7/PYgkU5tN8Trta1vBebH0F48dbsdT8ZXEXplfsSDSTAzyM+MkSn8GIRhamYiURP9xg+4uAi4CfJ8SAgP2JG8oXLGPBUjuOOHU6bnLO9fkd/KSI99uJWA1cV21DTMLrbscTl7AsouL8fADlXUWmAk81UpCoSTid8klb1+LnY7s7k4WmWIG9D9lE4nMfU5xzr2f96InJTyhWIzWN+cDngJ9WIX5gnGXMmgcv4y21krbFRKiyeB4rpwnGUcZ2Pu80PJ7obx5i627BEtc+4d+fQjmpQ5iPXEcQP0nbEWfznEmx59M2NIsD3Jn4qXOWUyz//4PAn7B6vkUxB4uP/UO1SejdU2J4wyeRtIwdSrEcdrVwF6ZXBBv/TV38neScW1DgvJOJX4L1Zufcch8pUXauC/iApEMwXWDI/tKXeC3SRi0CmhR5Q9u9mORwr3MuEKvDiVM3pmZmnnajWQTwGCx/WEzMwLz9c+Gtnz/DXGKKpJN6CXNwvi4ni8hBmItKLPRiCyhwmjHEjTWYuKH/T8TfecD1tU7y7ikTIl87mWT2QMrPjQGYvraZzvx5EPBJ4H4vvZ1O+boxq7E53qYuFUN0Aui97c8iftbYm+ooFP4oVtv0/BrnzQTOdc7dUuO8ccQL2QJT2k/14xVT3AiZUA4hDkfZTATLYy/G9azDdEZrMWK+yh8rMe4/HMv8dxsUH8rAwZg+OiaSmXvGUT5Sot2YQ8VSuyOJNPgl8AzFMvO0Fc3gAPcmfqjYG/jcZEXgjQC/wAq77JFx2pPAp51zd+e15St6xd6Z76HiynMY8cSNOf59M8TfpLtEIFiBaAXr4WoqhGsFRqhW+CMQsBWJ13BOOFb5Ntb4I1yjJ6ma8A7eA4GhXgQd4o/NMU56OLZhbYPNgZGRx+JmX2IUOqc0aBn8jUrc+OHEkd5ud87Na3fHaqEZBPBk4rsbTKeicC4E59yTkn4FXFzl50ew0LYiO9ShxHFPCVjvqOw/xxA3VmGxv4Fghx086JOyuKwkwQpEK3lUI1iBaAXuLBC+0G4gWn1pfaonGCEyZDAW+J8kXiMwDmQYZhHfMrx6PeyWie+2wAjdMH9s7tvZzB+D/XViy2DrsxH78f4hZgSJ4TLSLkx2zq3xG8vplE8sspIIBYtagagE0CeDLJuIsRom+apm9eIazDE6aQ29HyN+fy/YxnjiclOz8K48PufbCXX8N6m0XkuFgD1ERdxYhzlxD6Y/cQvcVZJg9eOyAFXT2SQ4rkFsSLS2wpzDA+e1njh57iwQrOFUJ1pD2ZBwhWu1KmGvfP/DmATOdRkW7bEIk0IWYI7P65PMOueekXQ5FjLZybV+szAH8x0F23xOiNDmk5Ss19sqxOYADyBOJuMkXqXB/P/OuVmSfg58E1tMd2Jib6G6sV4/F8M9JYm7qTiGjsEWzYsYUQoLL+i6lvhjceL9EiwDyVJ/Tjhvpe/zMswKHghXmtsaihGipLgYji29U2+SywrHMLIJV+C2kjkF24k+jKgHXeJKP05L/VgtwirwhdeFiTFeSoXjXUVlk+jNUej/EVP7fKLN/W4ED2D6YzBXob0itHlrrcS0nYLYBDC2rxyYcnZmif9fC7wbm+zn+pTwRVGPO0DgItZR4bKSxGwxxkFcnXAMfRRToof/BA5kLRkLzouRgzEitAXGge0ObOs5yp2xJLFbY4QsELck4UqLiYHbajfhykLgegNBC2O61I9rIGJvUJ2gBbE9jHFPTJ87Lz5egeWlPLjdg1UHhOkzg/g7DpsXZbCMOvT17UY0AujFndjZMEKge5m8dnMlfQpY4Jx7tc6/n+DvYQ7VubJFqSPJoQVr5Uo8UUsvOh9GtQwjREGkDIRrpA8n3AaLp94W21y28eeMxIhf4M6G0BydVzMQOLQgwq+kP3cWRM5wJMc3SdCSm0VbnYi9tPFV4Gri175pFpJZw3ckjvHycWxj3ygQkwM8gLi+cmD6srvLNlKHvm89/I74K+D32OJbTkX535PhMA0VYjYUI0yBoG0laQRGuLaucoykQtCGU+HUOkGkrIU+jPsNhpUgclYjaAuoiJ+Lqc6htZ2gNYjrgV9iTvUbA+6lEov+NuKIv7fU4a7WdsQkgPOwONohVMSp9MKtFoSd/pysdzqbNgVS+wX4mKQBVNwqdvWvI3yyyJFUOLJAxEbQnzML3FlSwd/pCFbjIHIGUT5wuGmiFj4vpr8OLbi0RBU5OxXOuXWSrsIc8ENa+2QtlPRrcp1kva/2uVZeR8jeNIM702rgTwnpagxWmyZ5z3ntbNB97LlvFNbf5E13kYAneDti7i+HY+4Nu2Ei6JZUOLNWWinLIqmbTBO0QLwWpo7F9DcKBCtydB3apgQvBQzFNjtX8KhF8AYU+F8ekVx/e1R8OVcBL4eqgX5DH0F/wgz10Yge4JUyKqtWo0sAPSRthjklvxfTZY6mvEK4GQjiZnCDSbpspAla4NICd7bEnxcsnKupOBq3u19ddNFyRJn1ko7BdAjVdp2qf0l97sv5XVU+p7+v9r6P/sHkQaSb5pxbH6DtQ/eOwmIhx9N6z/7AneWJm2mXjWAQCMQsKW4GJ+QWd6OLLjY+lNYBesX+14gf/tYM3IdFlYR73wH4d+CjlK/EBv0dagN3lrQeL6bClSWJ2WI25M46xsLZRRebKmIYQY4mfrB5MzAd+EzwA5R0EPBtLBFBvXqOuVgs76uY8WcBFaKWdNdIOtSGMLEud9ZFFx2CUgTQi4//SOeHAE3Dwt8e9/d9ElbwqJ4Y3z7Ma/7nWN69OVQq1Ket19UU1QMwa7DzLjYbDCc+LC1NICXtihljyhpdeoCHnHMLU+1vg21i1SzUDnjOOfdcgfZDe0Ow7NnpDDrJPHRPO+delrQXFfVJtfGDbKV+tTHsBf6WF+3jQzYnYIYt5bSVDD18Cpiet3n5NGSnYcaycGIftinenh73jDZ2wEpJpLMpBTXOTCyZxggsSmlr+rtKBR/Le51zzybaBUvrdmSBcax5m8BU59yTqXvfGfOdHUb/uSrg7iIRWL541RmYIbLasxkAPO6ca3/ZV0kHSnpVnY0pksb4+3WS3iXppTrbWC3pez40DklIeoukH0q6TtL1km6QNEnSTZJulnSLv/Ztkm6XdIekOyXdJeluSfdImupfw+cLksRR0iBJZ0l6SNKaSMePZOFuyef4z76P1c5f5+9/u4JzYjtJV0lanHMPSyVN9Of/0I9xX85RLx6SdGDG/SHp05JW1tnm7bLcgnl9/5ik3ir/7ZX0Y1mwQK3x+3SNPn/Dn/deP5bVsErShESbm/tnPKuBsczCvZL2Tt37l3LOnyrb7Gr1fx/lr88+WWBD+yHpoogDGht9kv4iaXd/r4Nkk2B+ne2slHSJjGtA0paSPqO4kyngXxJju4OkK2WEJCbWSvqKzOqNpCGS/lxgLC9Wdc41OR8OlRH+3hrtPeH7t6ukZ5swjpJtPjtUuccTJb3WQHuz5edSRt83k/RfOf9fJ+lyGXec1cbmsk00C8slnSwj4tfmnDcj9F3SHpJ+pvoJfhFcrwpTMELStALn51ZVlPRJ5W8AL0uKkT6uNPHbVtKDTRjUGOiR9GtZbGyYnOdLWlJnOyskXSg/aSWNlU3yNXW2UwSvSTrAX+cIGVfYCPdTBMslvS/Rp7kF/jNX0rEZc2GwpA9Ier7g9X/g//dB2bNqFr6aus891ficXSLpiJz1sL9qS0MrJX1O0sCMNg5V/gb9gIzQvFn5XNJ3fXvHSJrexPGVpCv9tY6Tcfa18H9khtNq/R8qk6jy8DuZmBwFZXRKJxA/9C0G1gI/BM5zzr0uK2d5EfBV6ovRXAVcBlzlg8XHAv8XeAfN8Q98AHhW0puA7wLH0jw/zeHAm/z70yhWL2N74CJZfPJ6yAo6fQ34MbBngXZWATfKuMkJNDcyZr1uWib2X0rj2YqGY0knsnAcprfKw+ZYfspzMn4/jfw62rc455ZghrtdMs5ZCdwk4/AvJG4lw2rYyT/LUylWRP2DwJckVcuBuQ+mD85CL5b3MpqjdUNGEJlCdQyW90tUvMereaOT8xnq9ziv5u8XlNVrgf8HfM85t0KWRPMS4F+oj2itBi4Hvp2oDfwBmpf0sg+f9EHS0VhK+6y+z8aszNXGK+TtG4EtkKwxnQ/c7TeHemo3nwr8M/AtAFkRn8uxhVt0M30ay8m4N+ZBkIXHMGV/ug/J3IT7kV3sfDVwm79PhxXJem/GuSsxL4FRZBvGBpIRKyuTEE6n2BweCVwhaYFzbnKija3Irzu9BJgsMzyekXOtp7DckGNzxkbAc1hlwh76h6GG8R3g7/VgsulEnx/jLSheRH0gth7nS7oqVYHxFPI34xfwlRRjoYwV+D8xTitt7YRsQpdFBCH7gYbvVeU17fTcAyzxhZFGAV/HfPzq6ecaLH/glYkwoR3Jrwr3AvALKlbhLKQdunv9fS8GJvmFeibZGXkXAB/BamFUIzjOt/cRzMUnCw9iGbaPxEL+imIgcJ6kB7FImYspxvUlMcU5t1DSu8nmYvqA7zjnrs4dTOkSshf5M1R8Pk8D/oPqdWqEca9fwAj8H8ge/70kUcUSvBf1cZY7A9+V9CHn3N/8d2PJT6X1dyyT+f7kl/i81Tm3SNIZZPu2voZt6DOwOZO2tjpsbo7HkoFkrZ+QTWYs9XlUDMGksvmSrvaFvIaTvwGAJUZ5sY7r1ERDBNBPgBUxbyQmZG4jVwLvoT4xfx3wHeAbgfh5HEt+jd2/OOcui3Dfo4Hjc065H3PxWJ3TxmDyXR0EXO+5zQnUn7ppV0wVMJL6M2Uvw8SzWlzMMqBP0lvpH9EzACPCgzFR8R9yrnWHc26ezPJ4ORWRP40pwBXOudWSZvtrZxHA0ZgYuyr1/fHUFn/T2Bf4vieCz2KLP+9ZTPZSTR6XFMa3Fjc5Dfh7LVFS0lHkl2u4F9v8P0ox8TeJrTAG5Q3gr1h1vbzNeC0m/kYtsl43AfTibyAqeSx/PVkkyvyexGCsJOfFWHhbPegBvg9c5pxbP8H9Yj2b7Cp3yylQnrEgjiW7iJMwMXl1jTbe7McgCy8Ct6ris9YIGq358hiWKn1f8rmYrTDpIlkjFypSw0AqSV2rYTlwg9czXUL2wnoeuChRvCc4s2fp4XbG1AvJ+TEEix1vRF97BPAdSReSL0K+Adzi+5NH2ML4HokRlGroxUpM1CJ+25BfrbAXmIRtgkXF3zS2A74taQFWxyYvDHUmRnCjohEO8CDgArxTb+L79Ps88dbV+G/R89LtDvP3V28Jy15MDPqycy7N2Y4hnyt7hAj1DzznlmcUeAm4vUBTp5BPoO5yzj0v6SyyS2f2UNHpxsRknwT2FKyOSBYc5Zzrr8fXfiFb77cce97JZ7cM04+OyfjPttiinZv4LjhyV4MwXeRQsgnkOMy4kqdKeAgjbmPJN2qEYu1nks2dv0gxPVqtYmAvYQEBB9c4by35mZP2xNRHtSy7TSmy3ggBfD9mydlU0Ic9gC/6ehppjCOfoEzylrmy2It8rvUuzACSCdUuAr4WuM6/P5Ns8ebPvs/1cNFzMaKSVVJxIXBzwmDQDKwCfoNJAIcB/4tsLvGPmDV6CyrEaSCmZ83ClpjeMlmP+DiyiflSjAP9J7IJ10Bq688meU+E08jmkhZhRpJadWySJVnzcDr5Ko57MCPKx8gWfwX8ANtQJua0Vcuvb33Vw9ioiwBK2qlGRzY2CKsc9/lqREzmuX9mzv/nES8B5AlkE9p12CLordHGgeQr458Gpsocek/MOGcl8DNMx3coxUp2PkXF2p5FAB/CCMcBNCd2/DnMHed3GKf2NfK5zOOBG9nQAJAXrbAZCVcY72qSJ/7OwDJETwd+TSVJaj2Yg6kstiC/5MTD/nrjMTVINfRghCR3HnkimifW9mDi7zDyie3rvv+rsGdyJI3haax2cXTUywGeTJwi3p0AYQWTLnDOLco45xDyRY6BwGclrcTE6NButQzXyd+CYv8JbMHWMgr0Ae/yLjJJ1x+lzhlLvh5lsjcMfJhsXeMTGLFai4nctdxkpgLnYtzCQTnn3egNDXmFs/qwDOCLE2OUHLtqcFgdim86557wROnz5LvYgBGjRghSUlTNE3/Bi/zANEn/jpXOrLdo2L2YRfuoGuN7kx/fiWRzvT3AcbKY3eT4pufRXuSv81nYcx9Ltq4RzNtgpudeP4ttAmOoH7c65+Y38L+aKEwAvQL2XfX8p4MhjPCcX6N830TyLXOjMAtYo/iOc+5aSfuTv5CGYEknymApZhgYiHG1WbrGm0LQvqT/jRlmqok4fZj17nzn3AuSLsW4xmqYi3Exw8jnYl7y/QxVAIumAVuVsNq/l3LPpBZGSxrouag85+eFmIU54M/+3G9SXL/Zh+f8JY0jey7Ow4wku5Kvrx6KbVZlcY9z7jVJH8+5J2FzaQ2Ac+5BSedj6qYijvcBnZFmX9LbJC1oclhNK9An6beqEdwvaZQsqL5ZWC7pZH+tj7Wg35MlDZN0gLJjYRdKentiDIbIQgrTWCsL7t/Wn7e1pPtzrv1fkgZKOtJfIwvXKCNMrOAcHSvpuSaP4wOStpKF//0p57wpSiVPkIVkXq7i4X+zJI2WNNJfNwvXyWLdz6mj7UaxRtI7ZXPp7pzzXpG0X6r/IfFGkZC5gPuUij6KiXq4ubOJX/O31egDfotxLfNqnLsK0z3U4yhcDx7H9DZgOrRXady9JA/CFNYXOudWykTQLK5lOgkFvxddfoA5CIddeyVwFSZyLvffvZVsUShEufT6a2dN5nUU0E9ldtJqWnyFbB3kUuAvWERFSB+VjF4Krzv4/matje0xL4PtqS3+9vMocM6tlWVz2Qn4cIFu3eWcmy3bKLMMJfLj1iNpDqZ326mRMSyAlZhO7xZMHH9Lzrn3karn7ZxD0jXY/PsSxaKzbslRUbUGknaUZZjYmLFQ0hUy/6ai/d7T70DNwKWpa31I8TO/LJP0nzLjFbJde3LO+edVGYMBsqw0kkkA58pnkkmc8+2cNgMXs4XyOYanJO1CA/D3+AXlcz9XKSeIXubfGlK8zctpZ4mkwyR9RNnJKubJwgSzrrWTLGVaHtZIeqc//4qc816Sz44i47DOUXMktedkczQkBsnLBNUj0zNn9X+4LA1arWQfi2TO2E1DUQ5wO8x/aD7Z5fyAUjG+68cn57ta5TTTdUBCcsjZmNvDffUEUvti1+dheovRietW65sr8BqOWZhOKIlrMa7iy5jOr9E0+OF6MzGO6I+JeOYx2K6ddC4O/3kB29nTY9An6acYh/dLrJTieuOETJVwPBsaLcDmxq2eizkcc4BOX3v9eRgX3AiOxyzQYIr+JAZiIVTfynv2CReLeZjOclsqhq3kOA3BDCEn+s/p6w3CLJZP51zrNUmfw555FqF8CrPYj6S/xT4518FicZ8PfZD0e0wv9y3qj86ohmDxvdg5NwPWu1vlOUnPwty2svq/QtLFGLf9jpx2HsX8H5uGQsRJVipyMP0jQLIIXJH43nqgjPfVfssijA2XcZTF547GFkS1RA/VEkBkfTcQm7izgWfS9yTLOXg05SeusEQVzyZ9p2SZZg6lf8H1sJheAx6pJoL65z8Ci7PuS/02HItoCFmAByTuYR3wmM/8HK6drBsdrh3Oa6gGtOeAxqTGOoknnXPPFGxrkH8Go8jehB7HxLhqGaUdZvmcQQ3IyjIcxoa1ggdiBPRWzLo+DjMwhciYtVSK0D/lnHs51W5wqh/NhptSPRiAbQg3JsVQmTFrIhZeGO55/VrDrNZ31gpbk7ljTcDmY7VN8RHn3J0l7r+LLrrooosuuuiiiy666KKLLrow/DfYSgqpO3IZ7QAAACV0RVh0ZGF0ZTpjcmVhdGUAMjAyNi0xMi0zMFQxODowNjo1OCswMDowMI05WB4AAAAldEVYdGRhdGU6bW9kaWZ5ADIwMjYtMTItMzBUMTg6MDY6NTgrMDA6MDD8ZOCiAAAAKHRFWHRkYXRlOnRpbWVzdGFtcAAyMDI2LTEyLTMwVDE4OjA2OjU4KzAwOjAwq3HBfQAAABl0RVh0U29mdHdhcmUAd3d3Lmlua3NjYXBlLm9yZ5vuPBoAAAAASUVORK5CYII=")
HOME_HTML = '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>MiSTer Companion Remote</title><style>\n:root{--bg:#120f1c;--panel:#1b1628;--panel2:#2b2340;--text:#f2ecff;--muted:#b5a9c9;--accent:#8b5cf6;--accent2:#a78bfa;--ok:#39d98a;--danger:#d95768;--border:#3a2f55;--shadow:0 18px 55px rgba(0,0,0,.42)}\n*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#261c3d 0,#120f1c 48%,#0b0911 100%);color:var(--text);font-family:Inter,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}body{min-height:100dvh}.shell{width:min(1220px,100%);margin:0 auto;padding:16px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:12px 16px;background:rgba(27,22,40,.94);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow);position:relative;z-index:20}.brand{display:flex;align-items:center;gap:12px;min-width:0}.brand img{width:74px;height:auto}.brand-copy{min-width:0}.brand h1{font-size:1rem;margin:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.brand p{margin:3px 0 0;color:var(--muted);font-size:.78rem}.status{display:flex;align-items:center;gap:8px;font-weight:800;font-size:.84rem;white-space:nowrap}.dot{width:10px;height:10px;border-radius:50%;background:#81768f;box-shadow:0 0 0 4px rgba(129,118,143,.12)}.status.connected .dot{background:var(--ok);box-shadow:0 0 0 4px rgba(57,217,138,.13)}.status.disconnected .dot{background:var(--danger);box-shadow:0 0 0 4px rgba(217,87,104,.14)}.nav{display:flex;gap:8px;margin:12px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:10px;font-weight:800}.nav a.active,.nav a:hover{background:var(--accent);border-color:var(--accent2)}.card{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:22px;box-shadow:var(--shadow)}button{font:inherit;color:inherit}.btn{border:1px solid #5b4a7a;background:linear-gradient(180deg,#352a4f,#241d35);border-radius:14px;min-height:50px;font-weight:900;box-shadow:inset 0 1px rgba(255,255,255,.06),0 5px 14px rgba(0,0,0,.25);cursor:pointer;user-select:none;touch-action:none;transition:transform .06s,background .1s,border-color .1s}.btn.active,.btn:active{transform:translateY(2px) scale(.98);background:var(--accent);border-color:var(--accent2)}.danger{background:#48232d;border-color:#7a3848}.footer{text-align:center;color:var(--muted);font-size:.75rem;padding:14px}.rotate-tip{display:none;position:fixed;inset:0;background:rgba(11,9,17,.94);z-index:100;align-items:center;justify-content:center;padding:24px}.rotate-card{max-width:390px;text-align:center;background:var(--panel);border:1px solid var(--accent);border-radius:22px;padding:26px;box-shadow:var(--shadow)}.rotate-icon{font-size:3rem;margin-bottom:8px}.rotate-card h2{margin:6px 0}.rotate-card p{color:var(--muted);line-height:1.45}.rotate-card .btn{width:100%;margin-top:12px}.toast{position:fixed;left:50%;bottom:20px;transform:translate(-50%,20px);opacity:0;pointer-events:none;background:#2b2340;border:1px solid #5b4a7a;border-radius:12px;padding:11px 16px;z-index:120;transition:.2s;box-shadow:var(--shadow)}.toast.show{opacity:1;transform:translate(-50%,0)}\n@media(max-width:700px){.map-item{grid-template-columns:minmax(80px,.8fr) minmax(0,1.2fr)}.map-listen{grid-column:2;width:100%}.shell{padding:7px}.topbar{padding:8px 10px;border-radius:14px}.brand img{width:46px}.brand p{display:none}.brand h1{font-size:.82rem}.status{font-size:.7rem}.nav{margin:7px 0;gap:5px}.nav a{padding:7px 4px;font-size:.74rem;border-radius:9px}.footer{display:none}}\n@media(max-width:700px) and (orientation:portrait){.rotate-tip.show{display:flex}}\n\n.home{padding:32px}.hero{text-align:center;max-width:720px;margin:auto}.hero img{width:min(220px,55vw)}.hero h2{font-size:clamp(1.6rem,5vw,2.7rem);margin:8px 0}.hero p{color:var(--muted);line-height:1.55}.choices{display:grid;grid-template-columns:repeat(2,1fr);gap:16px;margin-top:25px}.choice{display:block;text-decoration:none;color:var(--text);padding:24px;border-radius:18px;background:var(--panel2);border:1px solid var(--border);transition:.15s}.choice:hover{transform:translateY(-2px);border-color:var(--accent2)}.choice strong{display:block;font-size:1.18rem;margin-bottom:7px}.choice span{color:var(--muted)}.power{margin-top:20px;padding-top:20px;border-top:1px solid var(--border)}.power h3{margin:0 0 6px}.power p{color:var(--muted);margin:0 0 14px}.power-grid{display:grid;grid-template-columns:1fr 1fr;gap:12px}.power .soft{background:linear-gradient(180deg,#47366b,#302348);border-color:var(--accent)}.modal{display:none;position:fixed;inset:0;background:rgba(11,9,17,.78);z-index:110;align-items:center;justify-content:center;padding:20px}.modal.show{display:flex}.modal-card{width:min(420px,100%);background:var(--panel);border:1px solid var(--accent);border-radius:20px;padding:22px;box-shadow:var(--shadow)}.modal-card h3{margin-top:0}.modal-card p{color:var(--muted);line-height:1.45}.modal-actions{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:18px}@media(max-width:650px){.home{padding:18px 13px}.choices,.power-grid{grid-template-columns:1fr}.choice{padding:18px}}\n</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div class="brand-copy"><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div><div class="status disconnected"><i class="dot"></i><span>Disconnected</span></div></header><nav class="nav"><a href="/" class="active">Home</a><a href="/controller" class="">Controller</a><a href="/keyboard" class="">Keyboard</a><a href="/games" class="">Games</a><a href="/scripts" class="">Scripts</a><a href="/bluebridge">BlueBridge</a></nav><main class="card home"><div class="hero"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion logo"><p>Choose the dedicated controller or keyboard interface. Everything runs locally on your MiSTer.</p></div><div class="choices"><a class="choice" href="/controller"><strong>Virtual Controller</strong><span>Responsive gamepad controls optimized for landscape use.</span></a><a class="choice" href="/keyboard"><strong>Virtual Keyboard</strong><span>A full keyboard that scales to the available screen.</span></a><a class="choice" href="/games"><strong>Game Launcher</strong><span>Browse installed systems and launch games directly from this MiSTer.</span></a><a class="choice" href="/scripts"><strong>Scripts</strong><span>Browse and launch MiSTer scripts with an interactive console.</span></a><div class="choice" style="cursor:default"><strong>Screenshot</strong><span>Ask MiSTer to capture and save the current screen.</span><button class="btn" style="width:100%;margin-top:14px" onclick="captureScreenshot()">Capture screenshot</button></div></div><section class="screenshot-panel" style="display:none;margin-top:20px;padding-top:20px;border-top:1px solid var(--border)"><img class="screenshot-image" alt="MiSTer screenshot" style="display:block;max-width:100%;max-height:60vh;margin:auto;border-radius:14px;border:1px solid var(--border)"></section><section class="power"><h3>Power actions</h3><div class="power-grid"><button class="btn soft" onclick="askPower(\'soft_reboot\',\'Reload Menu\',\'Reload menu.rbf and return to the MiSTer menu?\')">Reload Menu</button><button class="btn danger" onclick="askPower(\'cold_reboot\',\'Reboot\',\'Fully restart the MiSTer? The web remote will disconnect temporarily.\')">Reboot</button></div></section></main><div class="footer">MiSTer Companion Remote by Anime0t4ku</div></div><div class="modal"><div class="modal-card"><h3 class="modal-title"></h3><p class="modal-text"></p><div class="modal-actions"><button class="btn" onclick="closeModal()">Cancel</button><button class="btn danger confirm-power">Confirm</button></div></div></div><div class="toast"></div><script>\nconst state={ws:null,connected:false,held:new Set(),reconnect:null,heartbeat:null,connecting:false};\nfunction wsURL(){const p=location.protocol===\'https:\'?\'wss\':\'ws\';return `${p}://${location.host}/remote/v1`}\nfunction setStatus(ok){state.connected=ok;document.querySelectorAll(\'.status\').forEach(el=>{el.classList.toggle(\'connected\',ok);el.classList.toggle(\'disconnected\',!ok);el.querySelector(\'span\').textContent=ok?\'Connected\':\'Disconnected\'})}\nfunction connect(){clearTimeout(state.reconnect);if(state.connecting||state.ws?.readyState===WebSocket.OPEN||state.ws?.readyState===WebSocket.CONNECTING)return;state.connecting=true;try{state.ws=new WebSocket(wsURL())}catch(e){state.connecting=false;scheduleReconnect();return}state.ws.onopen=()=>{state.connecting=false;setStatus(true);clearInterval(state.heartbeat);state.heartbeat=setInterval(()=>{if(state.ws?.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:"ping"}))},25000)};state.ws.onclose=()=>{state.connecting=false;clearInterval(state.heartbeat);state.heartbeat=null;setStatus(false);releaseVisuals();scheduleReconnect()};state.ws.onerror=()=>setStatus(false)}\nfunction scheduleReconnect(){clearTimeout(state.reconnect);state.reconnect=setTimeout(connect,1500)}\nfunction send(obj){if(state.ws&&state.ws.readyState===WebSocket.OPEN){state.ws.send(JSON.stringify(obj));return true}showToast(\'Remote is disconnected\');return false}\nfunction ctl(name,action){return send({type:\'controller\',control:[\'up\',\'down\',\'left\',\'right\'].includes(name)?\'dpad\':\'button\',name,action})}\nfunction key(name,action){return send({type:\'keyboard\',key:name,action})}\nfunction systemCommand(command){return send({type:\'system\',command})}\nfunction releaseAll(){if(state.ws&&state.ws.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:\'system\',command:\'release_all\'}));releaseVisuals()}\nfunction releaseVisuals(){state.held.clear();document.querySelectorAll(\'.active\').forEach(el=>el.classList.remove(\'active\'))}\nfunction bindHold(selector,callback){document.querySelectorAll(selector).forEach(el=>{const id=el.dataset.name||el.dataset.key;const down=e=>{e.preventDefault();try{el.setPointerCapture(e.pointerId)}catch(_){}if(state.held.has(el))return;state.held.add(el);el.classList.add(\'active\');callback(id,\'down\')};const up=e=>{e.preventDefault();if(!state.held.has(el))return;state.held.delete(el);el.classList.remove(\'active\');callback(id,\'up\')};el.addEventListener(\'pointerdown\',down);[\'pointerup\',\'pointercancel\',\'lostpointercapture\'].forEach(ev=>el.addEventListener(ev,up));el.addEventListener(\'contextmenu\',e=>e.preventDefault())})}\nfunction showToast(message){const t=document.querySelector(\'.toast\');if(!t)return;t.textContent=message;t.classList.add(\'show\');clearTimeout(t._timer);t._timer=setTimeout(()=>t.classList.remove(\'show\'),2400)}\nfunction setupRotateTip(){const tip=document.querySelector(\'.rotate-tip\');if(!tip)return;const update=()=>{const portrait=matchMedia(\'(orientation: portrait)\').matches&&innerWidth<=700;tip.classList.toggle(\'show\',portrait&&!sessionStorage.getItem(\'remotePortraitDismissed\'))};document.querySelector(\'.rotate-dismiss\')?.addEventListener(\'click\',()=>{sessionStorage.setItem(\'remotePortraitDismissed\',\'1\');tip.classList.remove(\'show\')});addEventListener(\'resize\',update);screen.orientation?.addEventListener?.(\'change\',update);update()}\nwindow.addEventListener(\'blur\',releaseAll);document.addEventListener(\'visibilitychange\',()=>{if(document.hidden)releaseAll()});window.addEventListener(\'beforeunload\',releaseAll);document.addEventListener(\'DOMContentLoaded\',()=>{connect();setupRotateTip()});\n\nfunction captureScreenshot(){const panel=document.querySelector(\'.screenshot-panel\'),img=document.querySelector(\'.screenshot-image\');showToast(\'Capturing screenshot…\');fetch(\'/api/screenshot?fresh=1&_t=\'+Date.now()).then(async r=>{if(!r.ok)throw new Error(await r.text()||\'Screenshot failed\');return r.blob()}).then(blob=>{if(img._url)URL.revokeObjectURL(img._url);img._url=URL.createObjectURL(blob);img.src=img._url;panel.style.display=\'block\';showToast(\'Screenshot captured\')}).catch(e=>showToast(e.message||\'Screenshot failed\'))}\nlet pendingPower=\'\';function askPower(command,title,message){pendingPower=command;document.querySelector(\'.modal-title\').textContent=title;document.querySelector(\'.modal-text\').textContent=message;document.querySelector(\'.modal\').classList.add(\'show\')}function closeModal(){document.querySelector(\'.modal\').classList.remove(\'show\');pendingPower=\'\'}document.querySelector(\'.confirm-power\').addEventListener(\'click\',()=>{const cmd=pendingPower;closeModal();if(systemCommand(cmd))showToast(cmd===\'soft_reboot\'?\'Reloading menu…\':\'Reboot requested…\')});document.querySelector(\'.modal\').addEventListener(\'click\',e=>{if(e.target.classList.contains(\'modal\'))closeModal()});\n</script></body></html>'.encode("utf-8")
CONTROLLER_HTML = '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>Controller · MiSTer Companion Remote</title><style>\n:root{--bg:#120f1c;--panel:#1b1628;--panel2:#2b2340;--text:#f2ecff;--muted:#b5a9c9;--accent:#8b5cf6;--accent2:#a78bfa;--ok:#39d98a;--danger:#d95768;--border:#3a2f55;--shadow:0 18px 55px rgba(0,0,0,.42)}\n*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#261c3d 0,#120f1c 48%,#0b0911 100%);color:var(--text);font-family:Inter,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}body{min-height:100dvh}.shell{width:min(1220px,100%);margin:0 auto;padding:16px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:12px 16px;background:rgba(27,22,40,.94);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow);position:relative;z-index:20}.brand{display:flex;align-items:center;gap:12px;min-width:0}.brand img{width:74px;height:auto}.brand-copy{min-width:0}.brand h1{font-size:1rem;margin:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.brand p{margin:3px 0 0;color:var(--muted);font-size:.78rem}.status{display:flex;align-items:center;gap:8px;font-weight:800;font-size:.84rem;white-space:nowrap}.dot{width:10px;height:10px;border-radius:50%;background:#81768f;box-shadow:0 0 0 4px rgba(129,118,143,.12)}.status.connected .dot{background:var(--ok);box-shadow:0 0 0 4px rgba(57,217,138,.13)}.status.disconnected .dot{background:var(--danger);box-shadow:0 0 0 4px rgba(217,87,104,.14)}.nav{display:flex;gap:8px;margin:12px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:10px;font-weight:800}.nav a.active,.nav a:hover{background:var(--accent);border-color:var(--accent2)}.card{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:22px;box-shadow:var(--shadow)}button{font:inherit;color:inherit}.btn{border:1px solid #5b4a7a;background:linear-gradient(180deg,#352a4f,#241d35);border-radius:14px;min-height:50px;font-weight:900;box-shadow:inset 0 1px rgba(255,255,255,.06),0 5px 14px rgba(0,0,0,.25);cursor:pointer;user-select:none;touch-action:none;transition:transform .06s,background .1s,border-color .1s}.btn.active,.btn:active{transform:translateY(2px) scale(.98);background:var(--accent);border-color:var(--accent2)}.danger{background:#48232d;border-color:#7a3848}.footer{text-align:center;color:var(--muted);font-size:.75rem;padding:14px}.rotate-tip{display:none;position:fixed;inset:0;background:rgba(11,9,17,.94);z-index:100;align-items:center;justify-content:center;padding:24px}.rotate-card{max-width:390px;text-align:center;background:var(--panel);border:1px solid var(--accent);border-radius:22px;padding:26px;box-shadow:var(--shadow)}.rotate-icon{font-size:3rem;margin-bottom:8px}.rotate-card h2{margin:6px 0}.rotate-card p{color:var(--muted);line-height:1.45}.rotate-card .btn{width:100%;margin-top:12px}.toast{position:fixed;left:50%;bottom:20px;transform:translate(-50%,20px);opacity:0;pointer-events:none;background:#2b2340;border:1px solid #5b4a7a;border-radius:12px;padding:11px 16px;z-index:120;transition:.2s;box-shadow:var(--shadow)}.toast.show{opacity:1;transform:translate(-50%,0)}\n@media(max-width:700px){.map-item{grid-template-columns:minmax(80px,.8fr) minmax(0,1.2fr)}.map-listen{grid-column:2;width:100%}.shell{padding:7px}.topbar{padding:8px 10px;border-radius:14px}.brand img{width:46px}.brand p{display:none}.brand h1{font-size:.82rem}.status{font-size:.7rem}.nav{margin:7px 0;gap:5px}.nav a{padding:7px 4px;font-size:.74rem;border-radius:9px}.footer{display:none}}\n@media(max-width:700px) and (orientation:portrait){.rotate-tip.show{display:flex}}\n\n.stage{position:relative;width:100%;overflow:hidden}.scale-box{position:absolute;left:50%;top:0;width:1000px;height:560px;transform-origin:top center;transform:translateX(-50%) scale(var(--ui-scale,1))}.controller-card{width:1000px;height:560px;padding:18px}.shoulders{display:grid;grid-template-columns:1fr 1fr;gap:20px}.shoulders .btn{height:58px}.controller-wrap{display:grid;grid-template-columns:330px 1fr 330px;gap:24px;align-items:center;height:390px}.section-label{text-align:center;color:var(--muted);font-weight:800;font-size:.75rem;letter-spacing:.08em;text-transform:uppercase;margin-bottom:10px}.dpad{display:grid;grid-template-columns:repeat(3,88px);grid-template-rows:repeat(3,88px);justify-content:center}.dpad .btn{border-radius:18px;font-size:1.55rem}.up{grid-column:2}.left{grid-column:1;grid-row:2}.right{grid-column:3;grid-row:2}.down{grid-column:2;grid-row:3}.dpad-center{grid-column:2;grid-row:2;background:#100c18;border:1px solid #302442;border-radius:18px}.center-buttons{display:grid;gap:10px}.center-buttons .btn{height:54px}.face{position:relative;width:280px;height:280px;margin:auto}.face .btn{position:absolute;width:88px;height:88px;border-radius:50%;font-size:1.25rem}.face .x{top:0;left:96px}.face .y{top:96px;left:0}.face .a{top:96px;right:0}.face .b{bottom:0;left:96px}.release{width:100%;height:48px}@media(max-width:700px){.stage{margin-top:0}.scale-box{top:0}}\n</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div class="brand-copy"><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div><div class="status disconnected"><i class="dot"></i><span>Disconnected</span></div></header><nav class="nav"><a href="/" class="">Home</a><a href="/controller" class="active">Controller</a><a href="/keyboard" class="">Keyboard</a><a href="/games" class="">Games</a><a href="/scripts" class="">Scripts</a><a href="/bluebridge">BlueBridge</a></nav><div class="stage"><div class="scale-box"><main class="card controller-card"><div class="shoulders"><button class="btn control" data-name="l">L</button><button class="btn control" data-name="r">R</button></div><div class="controller-wrap"><section><div class="section-label">D-Pad</div><div class="dpad"><button class="btn control up" data-name="up">▲</button><button class="btn control left" data-name="left">◀</button><div class="dpad-center"></div><button class="btn control right" data-name="right">▶</button><button class="btn control down" data-name="down">▼</button></div></section><section><div class="section-label">System</div><div class="center-buttons"><button class="btn control" data-name="select">Select</button><button class="btn control" data-name="home">Home</button><button class="btn control" data-name="start">Start</button></div></section><section><div class="section-label">Buttons</div><div class="face"><button class="btn control x" data-name="x">X</button><button class="btn control y" data-name="y">Y</button><button class="btn control a" data-name="a">A</button><button class="btn control b" data-name="b">B</button></div></section></div><button class="btn danger release" onclick="releaseAll()">Release all inputs</button></main></div></div><div class="footer">MiSTer Companion Remote by Anime0t4ku</div></div><div class="rotate-tip"><div class="rotate-card"><div class="rotate-icon">↻</div><h2>Rotate your phone</h2><p>The remote is designed to use the available screen best in landscape orientation.</p><button class="btn rotate-dismiss">Continue in portrait</button></div></div><div class="toast"></div><script>\nconst state={ws:null,connected:false,held:new Set(),reconnect:null,heartbeat:null,connecting:false};\nfunction wsURL(){const p=location.protocol===\'https:\'?\'wss\':\'ws\';return `${p}://${location.host}/remote/v1`}\nfunction setStatus(ok){state.connected=ok;document.querySelectorAll(\'.status\').forEach(el=>{el.classList.toggle(\'connected\',ok);el.classList.toggle(\'disconnected\',!ok);el.querySelector(\'span\').textContent=ok?\'Connected\':\'Disconnected\'})}\nfunction connect(){clearTimeout(state.reconnect);if(state.connecting||state.ws?.readyState===WebSocket.OPEN||state.ws?.readyState===WebSocket.CONNECTING)return;state.connecting=true;try{state.ws=new WebSocket(wsURL())}catch(e){state.connecting=false;scheduleReconnect();return}state.ws.onopen=()=>{state.connecting=false;setStatus(true);clearInterval(state.heartbeat);state.heartbeat=setInterval(()=>{if(state.ws?.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:"ping"}))},25000)};state.ws.onclose=()=>{state.connecting=false;clearInterval(state.heartbeat);state.heartbeat=null;setStatus(false);releaseVisuals();scheduleReconnect()};state.ws.onerror=()=>setStatus(false)}\nfunction scheduleReconnect(){clearTimeout(state.reconnect);state.reconnect=setTimeout(connect,1500)}\nfunction send(obj){if(state.ws&&state.ws.readyState===WebSocket.OPEN){state.ws.send(JSON.stringify(obj));return true}showToast(\'Remote is disconnected\');return false}\nfunction ctl(name,action){return send({type:\'controller\',control:[\'up\',\'down\',\'left\',\'right\'].includes(name)?\'dpad\':\'button\',name,action})}\nfunction key(name,action){return send({type:\'keyboard\',key:name,action})}\nfunction systemCommand(command){return send({type:\'system\',command})}\nfunction releaseAll(){if(state.ws&&state.ws.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:\'system\',command:\'release_all\'}));releaseVisuals()}\nfunction releaseVisuals(){state.held.clear();document.querySelectorAll(\'.active\').forEach(el=>el.classList.remove(\'active\'))}\nfunction bindHold(selector,callback){document.querySelectorAll(selector).forEach(el=>{const id=el.dataset.name||el.dataset.key;const down=e=>{e.preventDefault();try{el.setPointerCapture(e.pointerId)}catch(_){}if(state.held.has(el))return;state.held.add(el);el.classList.add(\'active\');callback(id,\'down\')};const up=e=>{e.preventDefault();if(!state.held.has(el))return;state.held.delete(el);el.classList.remove(\'active\');callback(id,\'up\')};el.addEventListener(\'pointerdown\',down);[\'pointerup\',\'pointercancel\',\'lostpointercapture\'].forEach(ev=>el.addEventListener(ev,up));el.addEventListener(\'contextmenu\',e=>e.preventDefault())})}\nfunction showToast(message){const t=document.querySelector(\'.toast\');if(!t)return;t.textContent=message;t.classList.add(\'show\');clearTimeout(t._timer);t._timer=setTimeout(()=>t.classList.remove(\'show\'),2400)}\nfunction setupRotateTip(){const tip=document.querySelector(\'.rotate-tip\');if(!tip)return;const update=()=>{const portrait=matchMedia(\'(orientation: portrait)\').matches&&innerWidth<=700;tip.classList.toggle(\'show\',portrait&&!sessionStorage.getItem(\'remotePortraitDismissed\'))};document.querySelector(\'.rotate-dismiss\')?.addEventListener(\'click\',()=>{sessionStorage.setItem(\'remotePortraitDismissed\',\'1\');tip.classList.remove(\'show\')});addEventListener(\'resize\',update);screen.orientation?.addEventListener?.(\'change\',update);update()}\nwindow.addEventListener(\'blur\',releaseAll);document.addEventListener(\'visibilitychange\',()=>{if(document.hidden)releaseAll()});window.addEventListener(\'beforeunload\',releaseAll);document.addEventListener(\'DOMContentLoaded\',()=>{connect();setupRotateTip()});\n\nfunction fitUI(){const stage=document.querySelector(\'.stage\');if(!stage)return;const vv=window.visualViewport;const vh=vv?vv.height:innerHeight;const top=stage.getBoundingClientRect().top-(vv?vv.offsetTop:0);const aw=Math.max(240,stage.clientWidth);const ah=Math.max(180,vh-top-6);const scale=Math.min(aw/1000,ah/560,1.18);document.documentElement.style.setProperty(\'--ui-scale\',scale);stage.style.height=(560*scale)+\'px\'}document.addEventListener(\'DOMContentLoaded\',()=>{bindHold(\'.control\',ctl);fitUI()});addEventListener(\'resize\',fitUI);visualViewport?.addEventListener(\'resize\',fitUI);screen.orientation?.addEventListener?.(\'change\',()=>setTimeout(fitUI,80));\n</script></body></html>'.encode("utf-8")
KEYBOARD_HTML = '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>Keyboard · MiSTer Companion Remote</title><style>\n:root{--bg:#120f1c;--panel:#1b1628;--panel2:#2b2340;--text:#f2ecff;--muted:#b5a9c9;--accent:#8b5cf6;--accent2:#a78bfa;--ok:#39d98a;--danger:#d95768;--border:#3a2f55;--shadow:0 18px 55px rgba(0,0,0,.42)}\n*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#261c3d 0,#120f1c 48%,#0b0911 100%);color:var(--text);font-family:Inter,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}body{min-height:100dvh}.shell{width:min(1220px,100%);margin:0 auto;padding:16px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:12px 16px;background:rgba(27,22,40,.94);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow);position:relative;z-index:20}.brand{display:flex;align-items:center;gap:12px;min-width:0}.brand img{width:74px;height:auto}.brand-copy{min-width:0}.brand h1{font-size:1rem;margin:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.brand p{margin:3px 0 0;color:var(--muted);font-size:.78rem}.status{display:flex;align-items:center;gap:8px;font-weight:800;font-size:.84rem;white-space:nowrap}.dot{width:10px;height:10px;border-radius:50%;background:#81768f;box-shadow:0 0 0 4px rgba(129,118,143,.12)}.status.connected .dot{background:var(--ok);box-shadow:0 0 0 4px rgba(57,217,138,.13)}.status.disconnected .dot{background:var(--danger);box-shadow:0 0 0 4px rgba(217,87,104,.14)}.nav{display:flex;gap:8px;margin:12px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:10px;font-weight:800}.nav a.active,.nav a:hover{background:var(--accent);border-color:var(--accent2)}.card{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:22px;box-shadow:var(--shadow)}button{font:inherit;color:inherit}.btn{border:1px solid #5b4a7a;background:linear-gradient(180deg,#352a4f,#241d35);border-radius:14px;min-height:50px;font-weight:900;box-shadow:inset 0 1px rgba(255,255,255,.06),0 5px 14px rgba(0,0,0,.25);cursor:pointer;user-select:none;touch-action:none;transition:transform .06s,background .1s,border-color .1s}.btn.active,.btn:active{transform:translateY(2px) scale(.98);background:var(--accent);border-color:var(--accent2)}.danger{background:#48232d;border-color:#7a3848}.footer{text-align:center;color:var(--muted);font-size:.75rem;padding:14px}.rotate-tip{display:none;position:fixed;inset:0;background:rgba(11,9,17,.94);z-index:100;align-items:center;justify-content:center;padding:24px}.rotate-card{max-width:390px;text-align:center;background:var(--panel);border:1px solid var(--accent);border-radius:22px;padding:26px;box-shadow:var(--shadow)}.rotate-icon{font-size:3rem;margin-bottom:8px}.rotate-card h2{margin:6px 0}.rotate-card p{color:var(--muted);line-height:1.45}.rotate-card .btn{width:100%;margin-top:12px}.toast{position:fixed;left:50%;bottom:20px;transform:translate(-50%,20px);opacity:0;pointer-events:none;background:#2b2340;border:1px solid #5b4a7a;border-radius:12px;padding:11px 16px;z-index:120;transition:.2s;box-shadow:var(--shadow)}.toast.show{opacity:1;transform:translate(-50%,0)}\n@media(max-width:700px){.map-item{grid-template-columns:minmax(80px,.8fr) minmax(0,1.2fr)}.map-listen{grid-column:2;width:100%}.shell{padding:7px}.topbar{padding:8px 10px;border-radius:14px}.brand img{width:46px}.brand p{display:none}.brand h1{font-size:.82rem}.status{font-size:.7rem}.nav{margin:7px 0;gap:5px}.nav a{padding:7px 4px;font-size:.74rem;border-radius:9px}.footer{display:none}}\n@media(max-width:700px) and (orientation:portrait){.rotate-tip.show{display:flex}}\n\n.stage{position:relative;width:100%;overflow:hidden}.scale-box{position:absolute;left:50%;top:0;width:1180px;height:520px;transform-origin:top center;transform:translateX(-50%) scale(var(--ui-scale,1))}.keyboard-card{width:1180px;height:520px;padding:14px}.keyboard-tools{display:flex;align-items:center;justify-content:space-between;margin-bottom:10px}.keyboard-tools h2{margin:0;font-size:1.05rem}.keyboard-tools .btn{min-height:38px;padding:0 14px}.key-row{display:flex;gap:5px;margin-bottom:5px}.key{flex:var(--w,1);min-width:0;height:53px;border-radius:9px;font-size:.78rem;padding:0 3px}.bottom{display:grid;grid-template-columns:1fr 230px;gap:10px}.nav-cluster{display:grid;grid-template-columns:repeat(6,1fr);gap:5px}.nav-cluster .key{height:44px}.arrows{display:grid;grid-template-columns:repeat(3,1fr);grid-template-rows:repeat(2,44px);gap:5px}.arrows .key{height:44px}.au{grid-column:2}.al{grid-column:1;grid-row:2}.ad{grid-column:2;grid-row:2}.ar{grid-column:3;grid-row:2}\n</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div class="brand-copy"><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div><div class="status disconnected"><i class="dot"></i><span>Disconnected</span></div></header><nav class="nav"><a href="/" class="">Home</a><a href="/controller" class="">Controller</a><a href="/keyboard" class="active">Keyboard</a><a href="/games" class="">Games</a><a href="/scripts" class="">Scripts</a><a href="/bluebridge">BlueBridge</a></nav><div class="stage"><div class="scale-box"><main class="card keyboard-card"><div class="keyboard-tools"><h2>Virtual Keyboard</h2><button class="btn danger" onclick="releaseAll()">Release all inputs</button></div><div class="key-row"><button class="btn key" style="--w:1" data-key="KEY_ESC">Esc</button><button class="btn key" style="--w:1" data-key="KEY_F1">F1</button><button class="btn key" style="--w:1" data-key="KEY_F2">F2</button><button class="btn key" style="--w:1" data-key="KEY_F3">F3</button><button class="btn key" style="--w:1" data-key="KEY_F4">F4</button><button class="btn key" style="--w:1" data-key="KEY_F5">F5</button><button class="btn key" style="--w:1" data-key="KEY_F6">F6</button><button class="btn key" style="--w:1" data-key="KEY_F7">F7</button><button class="btn key" style="--w:1" data-key="KEY_F8">F8</button><button class="btn key" style="--w:1" data-key="KEY_F9">F9</button><button class="btn key" style="--w:1" data-key="KEY_F10">F10</button><button class="btn key" style="--w:1" data-key="KEY_F11">F11</button><button class="btn key" style="--w:1" data-key="KEY_F12">F12</button></div><div class="key-row"><button class="btn key" style="--w:1" data-key="KEY_GRAVE">`</button><button class="btn key" style="--w:1" data-key="KEY_1">1</button><button class="btn key" style="--w:1" data-key="KEY_2">2</button><button class="btn key" style="--w:1" data-key="KEY_3">3</button><button class="btn key" style="--w:1" data-key="KEY_4">4</button><button class="btn key" style="--w:1" data-key="KEY_5">5</button><button class="btn key" style="--w:1" data-key="KEY_6">6</button><button class="btn key" style="--w:1" data-key="KEY_7">7</button><button class="btn key" style="--w:1" data-key="KEY_8">8</button><button class="btn key" style="--w:1" data-key="KEY_9">9</button><button class="btn key" style="--w:1" data-key="KEY_0">0</button><button class="btn key" style="--w:1" data-key="KEY_MINUS">-</button><button class="btn key" style="--w:1" data-key="KEY_EQUAL">=</button><button class="btn key" style="--w:2" data-key="KEY_BACKSPACE">Backspace</button></div><div class="key-row"><button class="btn key" style="--w:1.5" data-key="KEY_TAB">Tab</button><button class="btn key" style="--w:1" data-key="KEY_Q">Q</button><button class="btn key" style="--w:1" data-key="KEY_W">W</button><button class="btn key" style="--w:1" data-key="KEY_E">E</button><button class="btn key" style="--w:1" data-key="KEY_R">R</button><button class="btn key" style="--w:1" data-key="KEY_T">T</button><button class="btn key" style="--w:1" data-key="KEY_Y">Y</button><button class="btn key" style="--w:1" data-key="KEY_U">U</button><button class="btn key" style="--w:1" data-key="KEY_I">I</button><button class="btn key" style="--w:1" data-key="KEY_O">O</button><button class="btn key" style="--w:1" data-key="KEY_P">P</button><button class="btn key" style="--w:1" data-key="KEY_LEFTBRACE">[</button><button class="btn key" style="--w:1" data-key="KEY_RIGHTBRACE">]</button><button class="btn key" style="--w:1.5" data-key="KEY_BACKSLASH">\\</button></div><div class="key-row"><button class="btn key" style="--w:1.7" data-key="KEY_CAPSLOCK">Caps</button><button class="btn key" style="--w:1" data-key="KEY_A">A</button><button class="btn key" style="--w:1" data-key="KEY_S">S</button><button class="btn key" style="--w:1" data-key="KEY_D">D</button><button class="btn key" style="--w:1" data-key="KEY_F">F</button><button class="btn key" style="--w:1" data-key="KEY_G">G</button><button class="btn key" style="--w:1" data-key="KEY_H">H</button><button class="btn key" style="--w:1" data-key="KEY_J">J</button><button class="btn key" style="--w:1" data-key="KEY_K">K</button><button class="btn key" style="--w:1" data-key="KEY_L">L</button><button class="btn key" style="--w:1" data-key="KEY_SEMICOLON">;</button><button class="btn key" style="--w:1" data-key="KEY_APOSTROPHE">\'</button><button class="btn key" style="--w:2.3" data-key="KEY_ENTER">Enter</button></div><div class="key-row"><button class="btn key" style="--w:2.2" data-key="KEY_LEFTSHIFT">Shift</button><button class="btn key" style="--w:1" data-key="KEY_Z">Z</button><button class="btn key" style="--w:1" data-key="KEY_X">X</button><button class="btn key" style="--w:1" data-key="KEY_C">C</button><button class="btn key" style="--w:1" data-key="KEY_V">V</button><button class="btn key" style="--w:1" data-key="KEY_B">B</button><button class="btn key" style="--w:1" data-key="KEY_N">N</button><button class="btn key" style="--w:1" data-key="KEY_M">M</button><button class="btn key" style="--w:1" data-key="KEY_COMMA">,</button><button class="btn key" style="--w:1" data-key="KEY_DOT">.</button><button class="btn key" style="--w:1" data-key="KEY_SLASH">/</button><button class="btn key" style="--w:2.6" data-key="KEY_RIGHTSHIFT">Shift</button></div><div class="key-row"><button class="btn key" style="--w:1.5" data-key="KEY_LEFTCTRL">Ctrl</button><button class="btn key" style="--w:1.5" data-key="KEY_LEFTALT">Alt</button><button class="btn key" style="--w:7" data-key="KEY_SPACE">Space</button><button class="btn key" style="--w:1.5" data-key="KEY_RIGHTALT">Alt</button><button class="btn key" style="--w:1.5" data-key="KEY_RIGHTCTRL">Ctrl</button></div><div class="bottom"><div class="nav-cluster"><button class="btn key" data-key="KEY_INSERT">Ins</button><button class="btn key" data-key="KEY_DELETE">Del</button><button class="btn key" data-key="KEY_HOME">Home</button><button class="btn key" data-key="KEY_END">End</button><button class="btn key" data-key="KEY_PAGEUP">PgUp</button><button class="btn key" data-key="KEY_PAGEDOWN">PgDn</button></div><div class="arrows"><button class="btn key au" data-key="KEY_UP">▲</button><button class="btn key al" data-key="KEY_LEFT">◀</button><button class="btn key ad" data-key="KEY_DOWN">▼</button><button class="btn key ar" data-key="KEY_RIGHT">▶</button></div></div></main></div></div><div class="footer">MiSTer Companion Remote by Anime0t4ku</div></div><div class="rotate-tip"><div class="rotate-card"><div class="rotate-icon">↻</div><h2>Rotate your phone</h2><p>The remote is designed to use the available screen best in landscape orientation.</p><button class="btn rotate-dismiss">Continue in portrait</button></div></div><div class="toast"></div><script>\nconst state={ws:null,connected:false,held:new Set(),reconnect:null,heartbeat:null,connecting:false};\nfunction wsURL(){const p=location.protocol===\'https:\'?\'wss\':\'ws\';return `${p}://${location.host}/remote/v1`}\nfunction setStatus(ok){state.connected=ok;document.querySelectorAll(\'.status\').forEach(el=>{el.classList.toggle(\'connected\',ok);el.classList.toggle(\'disconnected\',!ok);el.querySelector(\'span\').textContent=ok?\'Connected\':\'Disconnected\'})}\nfunction connect(){clearTimeout(state.reconnect);if(state.connecting||state.ws?.readyState===WebSocket.OPEN||state.ws?.readyState===WebSocket.CONNECTING)return;state.connecting=true;try{state.ws=new WebSocket(wsURL())}catch(e){state.connecting=false;scheduleReconnect();return}state.ws.onopen=()=>{state.connecting=false;setStatus(true);clearInterval(state.heartbeat);state.heartbeat=setInterval(()=>{if(state.ws?.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:"ping"}))},25000)};state.ws.onclose=()=>{state.connecting=false;clearInterval(state.heartbeat);state.heartbeat=null;setStatus(false);releaseVisuals();scheduleReconnect()};state.ws.onerror=()=>setStatus(false)}\nfunction scheduleReconnect(){clearTimeout(state.reconnect);state.reconnect=setTimeout(connect,1500)}\nfunction send(obj){if(state.ws&&state.ws.readyState===WebSocket.OPEN){state.ws.send(JSON.stringify(obj));return true}showToast(\'Remote is disconnected\');return false}\nfunction ctl(name,action){return send({type:\'controller\',control:[\'up\',\'down\',\'left\',\'right\'].includes(name)?\'dpad\':\'button\',name,action})}\nfunction key(name,action){return send({type:\'keyboard\',key:name,action})}\nfunction systemCommand(command){return send({type:\'system\',command})}\nfunction releaseAll(){if(state.ws&&state.ws.readyState===WebSocket.OPEN)state.ws.send(JSON.stringify({type:\'system\',command:\'release_all\'}));releaseVisuals()}\nfunction releaseVisuals(){state.held.clear();document.querySelectorAll(\'.active\').forEach(el=>el.classList.remove(\'active\'))}\nfunction bindHold(selector,callback){document.querySelectorAll(selector).forEach(el=>{const id=el.dataset.name||el.dataset.key;const down=e=>{e.preventDefault();try{el.setPointerCapture(e.pointerId)}catch(_){}if(state.held.has(el))return;state.held.add(el);el.classList.add(\'active\');callback(id,\'down\')};const up=e=>{e.preventDefault();if(!state.held.has(el))return;state.held.delete(el);el.classList.remove(\'active\');callback(id,\'up\')};el.addEventListener(\'pointerdown\',down);[\'pointerup\',\'pointercancel\',\'lostpointercapture\'].forEach(ev=>el.addEventListener(ev,up));el.addEventListener(\'contextmenu\',e=>e.preventDefault())})}\nfunction showToast(message){const t=document.querySelector(\'.toast\');if(!t)return;t.textContent=message;t.classList.add(\'show\');clearTimeout(t._timer);t._timer=setTimeout(()=>t.classList.remove(\'show\'),2400)}\nfunction setupRotateTip(){const tip=document.querySelector(\'.rotate-tip\');if(!tip)return;const update=()=>{const portrait=matchMedia(\'(orientation: portrait)\').matches&&innerWidth<=700;tip.classList.toggle(\'show\',portrait&&!sessionStorage.getItem(\'remotePortraitDismissed\'))};document.querySelector(\'.rotate-dismiss\')?.addEventListener(\'click\',()=>{sessionStorage.setItem(\'remotePortraitDismissed\',\'1\');tip.classList.remove(\'show\')});addEventListener(\'resize\',update);screen.orientation?.addEventListener?.(\'change\',update);update()}\nwindow.addEventListener(\'blur\',releaseAll);document.addEventListener(\'visibilitychange\',()=>{if(document.hidden)releaseAll()});window.addEventListener(\'beforeunload\',releaseAll);document.addEventListener(\'DOMContentLoaded\',()=>{connect();setupRotateTip()});\n\nconst browserMap={Escape:\'KEY_ESC\',Backspace:\'KEY_BACKSPACE\',Tab:\'KEY_TAB\',Enter:\'KEY_ENTER\',ShiftLeft:\'KEY_LEFTSHIFT\',ShiftRight:\'KEY_RIGHTSHIFT\',ControlLeft:\'KEY_LEFTCTRL\',ControlRight:\'KEY_RIGHTCTRL\',AltLeft:\'KEY_LEFTALT\',AltRight:\'KEY_RIGHTALT\',Space:\'KEY_SPACE\',CapsLock:\'KEY_CAPSLOCK\',ArrowUp:\'KEY_UP\',ArrowDown:\'KEY_DOWN\',ArrowLeft:\'KEY_LEFT\',ArrowRight:\'KEY_RIGHT\',Home:\'KEY_HOME\',End:\'KEY_END\',PageUp:\'KEY_PAGEUP\',PageDown:\'KEY_PAGEDOWN\',Insert:\'KEY_INSERT\',Delete:\'KEY_DELETE\'};for(let i=1;i<=12;i++)browserMap[\'F\'+i]=\'KEY_F\'+i;for(let i=0;i<=9;i++)browserMap[\'Digit\'+i]=\'KEY_\'+i;for(const c of \'ABCDEFGHIJKLMNOPQRSTUVWXYZ\')browserMap[\'Key\'+c]=\'KEY_\'+c;Object.assign(browserMap,{Minus:\'KEY_MINUS\',Equal:\'KEY_EQUAL\',BracketLeft:\'KEY_LEFTBRACE\',BracketRight:\'KEY_RIGHTBRACE\',Backslash:\'KEY_BACKSLASH\',Semicolon:\'KEY_SEMICOLON\',Quote:\'KEY_APOSTROPHE\',Backquote:\'KEY_GRAVE\',Comma:\'KEY_COMMA\',Period:\'KEY_DOT\',Slash:\'KEY_SLASH\'});const physicalHeld=new Set();function fitUI(){const stage=document.querySelector(\'.stage\');if(!stage)return;const vv=window.visualViewport;const vh=vv?vv.height:innerHeight;const top=stage.getBoundingClientRect().top-(vv?vv.offsetTop:0);const aw=Math.max(260,stage.clientWidth);const ah=Math.max(180,vh-top-6);const scale=Math.min(aw/1180,ah/520,1);document.documentElement.style.setProperty(\'--ui-scale\',scale);stage.style.height=(520*scale)+\'px\'}document.addEventListener(\'DOMContentLoaded\',()=>{bindHold(\'.key\',key);fitUI()});addEventListener(\'resize\',fitUI);visualViewport?.addEventListener(\'resize\',fitUI);screen.orientation?.addEventListener?.(\'change\',()=>setTimeout(fitUI,80));window.addEventListener(\'keydown\',e=>{const k=browserMap[e.code];if(!k||physicalHeld.has(k))return;e.preventDefault();physicalHeld.add(k);key(k,\'down\')});window.addEventListener(\'keyup\',e=>{const k=browserMap[e.code];if(!k)return;e.preventDefault();physicalHeld.delete(k);key(k,\'up\')});window.addEventListener(\'blur\',()=>physicalHeld.clear());\n</script></body></html>'.encode("utf-8")



# ---------------------------------------------------------------------------
# v3.0.1 - screenshots, game launching and optional MiSTer Monitor artwork
# ---------------------------------------------------------------------------

MEDIA_ROOTS = [
    "/media/usb0/games", "/media/usb1/games", "/media/usb2/games", "/media/usb3/games",
    "/media/usb4/games", "/media/usb5/games", "/media/usb6/games", "/media/usb7/games",
    "/media/fat/cifs/games", "/media/fat/games",
]
ARTWORK_ROOTS = ["/media/fat"] + ["/media/usb%d" % i for i in range(8)]
SCREENSHOT_ROOT = "/media/fat/screenshots"
TEMP_MGL = "/media/fat/Scripts/.config/companion_remote/companion_launch.mgl"
SCRIPTS_ROOT = "/media/fat/Scripts"
SCRIPT_LAUNCHER = "/tmp/companion_remote_script"

# MGL values are MiSTer core interface parameters, not application-specific
# behaviour. Keep this table small and explicit so unsupported systems fail
# safely instead of guessing a mount slot.
GAME_PROFILES = {
    "Atari2600": {"cores": ["Atari2600"], "media": {".a26": (1, "f", 1), ".bin": (1, "f", 1)}},
    "ATARI5200": {"cores": ["Atari5200"], "media": {".a52": (1, "f", 1), ".bin": (1, "f", 1)}},
    "ATARI7800": {"cores": ["Atari7800"], "media": {".a78": (1, "f", 1), ".bin": (1, "f", 1)}},
    "AtariLynx": {"cores": ["AtariLynx", "Lynx"], "media": {".lnx": (1, "f", 1)}},
    "Coleco": {"cores": ["ColecoVision", "Coleco"], "media": {".col": (1, "f", 1), ".rom": (1, "f", 1), ".bin": (1, "f", 1)}},
    "GAMEBOY": {"cores": ["Gameboy", "GameBoy"], "media": {".gb": (1, "f", 1)}},
    "GBC": {"cores": ["Gameboy", "GameBoy"], "media": {".gbc": (1, "f", 1)}},
    "GBA": {"cores": ["GBA"], "media": {".gba": (1, "f", 0)}},
    "GameGear": {"cores": ["SMS"], "media": {".gg": (1, "f", 2)}},
    "Genesis": {"cores": ["Genesis"], "media": {".bin": (1, "f", 0), ".gen": (1, "f", 0), ".md": (1, "f", 0), ".smd": (1, "f", 0)}},
    "MegaDrive": {"cores": ["MegaDrive"], "media": {".bin": (1, "f", 1), ".gen": (1, "f", 1), ".md": (1, "f", 1), ".smd": (1, "f", 1)}},
    "MegaCD": {"cores": ["MegaCD"], "media": {".cue": (1, "s", 0), ".chd": (1, "s", 0)}},
    "N64": {"cores": ["N64"], "media": {".n64": (1, "f", 1), ".z64": (1, "f", 1), ".v64": (1, "f", 1)}},
    "NEOGEO": {"cores": ["NeoGeo"], "media": {".neo": (1, "f", 1)}},
    "NeoGeo-CD": {"cores": ["NeoGeo"], "media": {".cue": (1, "s", 1), ".chd": (1, "s", 1)}},
    "NES": {"cores": ["NES"], "media": {".nes": (1, "f", 0), ".fds": (1, "f", 0), ".nsf": (1, "f", 0)}},
    "FDS": {"cores": ["NES"], "media": {".fds": (1, "f", 0)}},
    "PSX": {"cores": ["PSX"], "media": {".cue": (1, "s", 1), ".chd": (1, "s", 1)}},
    "S32X": {"cores": ["S32X"], "media": {".32x": (1, "f", 0)}},
    "Saturn": {"cores": ["Saturn"], "media": {".cue": (1, "s", 0), ".chd": (1, "s", 0)}},
    "SG1000": {"cores": ["ColecoVision", "Coleco"], "media": {".sg": (1, "f", 2)}},
    "SGB": {"cores": ["SGB"], "media": {".gb": (1, "f", 1), ".gbc": (1, "f", 1)}},
    "SMS": {"cores": ["SMS"], "media": {".sms": (1, "f", 1), ".sg": (1, "f", 1)}},
    "SNES": {"cores": ["SNES"], "media": {".sfc": (2, "f", 0), ".smc": (2, "f", 0), ".bs": (2, "f", 0)}},
    "TGFX16": {"cores": ["TurboGrafx16"], "media": {".pce": (1, "f", 0), ".bin": (1, "f", 0), ".sgx": (1, "f", 1)}},
    "TGFX16-CD": {"cores": ["TurboGrafx16"], "media": {".cue": (1, "s", 0), ".chd": (1, "s", 0)}},
    "VECTREX": {"cores": ["Vectrex"], "media": {".vec": (1, "f", 1), ".bin": (1, "f", 1), ".rom": (1, "f", 1)}},
    "WonderSwan": {"cores": ["WonderSwan"], "media": {".ws": (1, "f", 1)}},
    "WonderSwanColor": {"cores": ["WonderSwan"], "media": {".wsc": (1, "f", 1)}},
    "3DO": {"cores": ["3DO"], "media": {".cue": (1, "s", 0), ".chd": (1, "s", 0), ".iso": (1, "s", 0)}},
    "CD-i": {"cores": ["CD-i", "CDi"], "media": {".cue": (1, "s", 0), ".chd": (1, "s", 0)}},
}

_artwork_indexes = {}
_game_list_cache = {}
_systems_cache = None
_game_cache_lock = threading.RLock()
_screenshot_lock = threading.RLock()
_script_lock = threading.RLock()
_script_proc = None
_script_path = ""
_script_started = 0.0


def safe_media_path(path):
    try:
        real = os.path.realpath(path)
    except Exception:
        return ""
    allowed = ["/media/fat/", "/media/usb", "/media/fat/cifs/"]
    if not any(real.startswith(prefix) for prefix in allowed):
        return ""
    return real if os.path.isfile(real) else ""


def system_folder(system):
    for root in MEDIA_ROOTS:
        candidate = os.path.join(root, system)
        if os.path.isdir(candidate):
            return candidate
        if os.path.isdir(root):
            try:
                for name in os.listdir(root):
                    if name.lower() == system.lower() and os.path.isdir(os.path.join(root, name)):
                        return os.path.join(root, name)
            except Exception:
                pass
    return ""


def find_core(profile):
    candidates = []
    roots = ["/media/fat/_Console", "/media/fat/_Computer", "/media/fat"]
    aliases = [x.lower() for x in profile.get("cores", [])]
    for root in roots:
        if not os.path.isdir(root):
            continue
        try:
            for name in os.listdir(root):
                if not name.lower().endswith(".rbf"):
                    continue
                stem = name[:-4]
                low = stem.lower()
                score = 0
                for alias in aliases:
                    if low == alias:
                        score = max(score, 100)
                    elif low.startswith(alias + "_") or low.startswith(alias + "-"):
                        score = max(score, 90)
                    elif alias in low:
                        score = max(score, 60)
                if score:
                    candidates.append((score, stem, os.path.join(root, name)))
        except Exception:
            pass
    if not candidates:
        return ""
    candidates.sort(key=lambda x: (x[0], x[1]), reverse=True)
    chosen = candidates[0][2]
    rel = os.path.relpath(chosen, "/media/fat")
    return rel[:-4].replace(os.sep, "/")


def list_systems(refresh=False):
    global _systems_cache
    with _game_cache_lock:
        if _systems_cache is not None and not refresh:
            return list(_systems_cache)

    systems = []
    for name, profile in GAME_PROFILES.items():
        folder = system_folder(name)
        if not folder:
            continue
        core = find_core(profile)
        systems.append({"id": name, "name": name, "path": folder, "core": core, "launchable": bool(core)})

    arcade_roots = ["/media/fat/_Arcade"] + ["/media/usb%d/_Arcade" % i for i in range(8)]
    if any(os.path.isdir(p) for p in arcade_roots):
        systems.insert(0, {"id": "Arcade", "name": "Arcade", "path": next((p for p in arcade_roots if os.path.isdir(p)), ""), "core": "MRA", "launchable": True})

    with _game_cache_lock:
        _systems_cache = list(systems)
    return systems


def clean_game_name(path):
    name = os.path.basename(path)
    stem = os.path.splitext(name)[0]
    return stem.replace("_", " ").strip()


def _scan_games(system):
    if system == "Arcade":
        roots = [p for p in (["/media/fat/_Arcade"] + ["/media/usb%d/_Arcade" % i for i in range(8)]) if os.path.isdir(p)]
        exts = {".mra"}
    else:
        profile = GAME_PROFILES.get(system)
        if not profile:
            return []
        folder = system_folder(system)
        roots = [folder] if folder else []
        exts = set(profile.get("media", {}).keys()) | {".mgl"}

    results = []
    for root in roots:
        for current, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if not d.startswith(".")]
            for filename in files:
                if os.path.splitext(filename)[1].lower() not in exts:
                    continue
                path = os.path.join(current, filename)
                results.append({
                    "system": system,
                    "name": clean_game_name(path),
                    "path": path,
                    "artwork": "/api/artwork?system=%s&path=%s" % (
                        urllib.parse.quote(system, safe=""), urllib.parse.quote(path, safe="")
                    ),
                })
    results.sort(key=lambda x: x["name"].lower())
    return results


def list_games(system, search="", limit=4000, refresh=False):
    query = (search or "").lower().strip()

    if system == "All":
        combined = []
        for item in list_systems():
            if not item.get("launchable"):
                continue
            remaining = max(0, limit - len(combined))
            if remaining <= 0:
                break
            combined.extend(list_games(item["id"], search, limit=remaining, refresh=refresh))
        combined.sort(key=lambda x: (x["system"].lower(), x["name"].lower()))
        return combined[:limit]

    with _game_cache_lock:
        cached = _game_list_cache.get(system)
    if cached is None or refresh:
        cached = _scan_games(system)
        with _game_cache_lock:
            _game_list_cache[system] = cached

    if not query:
        return list(cached[:limit])

    results = []
    for game in cached:
        if query in game["name"].lower() or query in game["path"].lower():
            results.append(game)
            if len(results) >= limit:
                break
    return results


def list_games_page(system, search="", offset=0, limit=200, refresh=False):
    try:
        offset = max(0, int(offset))
    except Exception:
        offset = 0
    try:
        limit = int(limit)
    except Exception:
        limit = 200
    limit = max(1, min(limit, 500))

    # Keep the cached per-system scan as the source of truth, but only send a
    # small page to the browser. This avoids giant JSON responses for large
    # libraries and makes the explicit All view practical.
    all_games = list_games(system, search, limit=100000, refresh=refresh)
    total = len(all_games)
    page = all_games[offset:offset + limit]
    return page, total, (offset + len(page) < total)


def artwork_dir(system):
    aliases = [system]
    if system == "Arcade":
        aliases = ["Arcade"]
    for root in ARTWORK_ROOTS:
        for alias in aliases:
            path = os.path.join(root, "docs", alias, "Artwork")
            if os.path.isdir(path):
                return path
    return ""


def artwork_index(directory):
    path = os.path.join(directory, "index.tsv")
    try:
        stamp = os.path.getmtime(path)
    except Exception:
        return {}
    cached = _artwork_indexes.get(path)
    if cached and cached[0] == stamp:
        return cached[1]
    data = {}
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if not line or line.startswith("#"):
                    continue
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 4:
                    data[parts[0].lower()] = parts[3]
    except Exception:
        return {}
    _artwork_indexes[path] = (stamp, data)
    return data


def artwork_for_game(system, game_path):
    directory = artwork_dir(system)
    if not directory:
        return ""
    key = os.path.splitext(os.path.basename(game_path))[0]
    direct = os.path.join(directory, key + ".jpg")
    if os.path.isfile(direct):
        return direct
    index = artwork_index(directory)
    mapped = index.get(key.lower(), "")
    if mapped:
        candidate = os.path.join(directory, mapped + ".jpg")
        if os.path.isfile(candidate):
            return candidate
    tail = re.search(r"\(([^()]*)\)\s*$", key)
    if tail:
        candidate = os.path.join(directory, tail.group(1) + ".jpg")
        if os.path.isfile(candidate):
            return candidate
    return ""


def make_mgl(system, game_path):
    profile = GAME_PROFILES.get(system)
    if not profile:
        raise ValueError("Unsupported system: %s" % system)
    ext = os.path.splitext(game_path)[1].lower()
    media = profile.get("media", {}).get(ext)
    if not media:
        raise ValueError("Unsupported %s file for %s" % (ext or "media", system))
    rbf = find_core(profile)
    if not rbf:
        raise ValueError("No compatible installed core found for %s" % system)
    base = system_folder(system)
    if not base:
        raise ValueError("Game folder not found for %s" % system)
    try:
        rel = os.path.relpath(game_path, base).replace(os.sep, "/")
    except Exception:
        rel = os.path.basename(game_path)
    if rel.startswith("../"):
        raise ValueError("Game is outside the configured %s games folder" % system)
    delay, kind, index = media
    xml = (
        "<mistergamedescription>\n"
        "  <rbf>%s</rbf>\n"
        "  <file delay=\"%d\" type=\"%s\" index=\"%d\" path=\"%s\"/>\n"
        "</mistergamedescription>\n"
    ) % (xml_escape(rbf), delay, kind, index, xml_escape(rel, quote=True))
    with open(TEMP_MGL, "w", encoding="utf-8") as f:
        f.write(xml)
    return TEMP_MGL


def launch_game(system, path):
    path = safe_media_path(path)
    if not path:
        raise ValueError("Game path does not exist or is outside MiSTer storage")
    ext = os.path.splitext(path)[1].lower()
    if ext in (".mra", ".mgl", ".rbf"):
        target = path
    else:
        target = make_mgl(system, path)
    state.release_all()
    command = "load_core %s" % target
    try:
        with open("/dev/MiSTer_cmd", "w") as f:
            f.write(command + "\n")
    except Exception as e:
        raise RuntimeError("Unable to send launch command: %s" % e)
    return target


def _screenshot_snapshot():
    files = {}
    if not os.path.isdir(SCREENSHOT_ROOT):
        return files
    try:
        for current, dirs, names in os.walk(SCREENSHOT_ROOT):
            dirs[:] = [d for d in dirs if not d.startswith(".")]
            for name in names:
                if not name.lower().endswith(".png"):
                    continue
                path = os.path.join(current, name)
                try:
                    st = os.stat(path)
                    files[path] = (getattr(st, "st_mtime_ns", int(st.st_mtime * 1000000000)), st.st_size)
                except OSError:
                    pass
    except OSError:
        pass
    return files


def latest_screenshot_path():
    files = _screenshot_snapshot()
    if not files:
        return ""
    return max(files, key=lambda p: (files[p][0], files[p][1], p))


def _png_is_complete(data):
    # A PNG can already have a valid signature while MiSTer is still writing
    # the image. Only serve it after the final IEND chunk is present.
    return (
        data.startswith(b"\x89PNG\r\n\x1a\n")
        and data.endswith(b"\x00\x00\x00\x00IEND\xaeB`\x82")
    )


def _read_png(path, require_complete=True):
    if not path or not os.path.isfile(path):
        raise RuntimeError("No MiSTer screenshot is available")
    with open(path, "rb") as f:
        data = f.read()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise RuntimeError("MiSTer screenshot is not a valid PNG")
    if require_complete and not _png_is_complete(data):
        raise RuntimeError("MiSTer screenshot is still being written")
    return data


def _trigger_mister_screenshot():
    # MiSTer accepts Alt+ScrollLock as an alternate screenshot shortcut.
    # Drive it through the daemon's own uinput keyboard so MiSTer performs
    # the capture and writes the PNG itself.
    state.release_all()
    alt = KEY_CODES["KEY_LEFTALT"]
    scroll = KEY_CODES["KEY_SCROLLLOCK"]
    state.keyboard_key(alt, True)
    try:
        state.keyboard_key(scroll, True)
        time.sleep(0.060)
        state.keyboard_key(scroll, False)
    finally:
        state.keyboard_key(alt, False)


def capture_screenshot(timeout=6.0):
    with _screenshot_lock:
        before = _screenshot_snapshot()
        _trigger_mister_screenshot()
        deadline = time.time() + timeout
        last_sizes = {}
        stable_counts = {}
        while time.time() < deadline:
            time.sleep(0.10)
            after = _screenshot_snapshot()
            changed = []
            for path, meta in after.items():
                if before.get(path) != meta and meta[1] > 8:
                    changed.append(path)
            if not changed:
                continue

            newest = max(changed, key=lambda p: (after[p][0], after[p][1], p))
            size = after[newest][1]
            if last_sizes.get(newest) == size:
                stable_counts[newest] = stable_counts.get(newest, 0) + 1
            else:
                last_sizes[newest] = size
                stable_counts[newest] = 0

            # Require both a complete PNG IEND marker and at least one stable
            # size observation. This prevents serving a file while MiSTer is
            # still appending scanlines/chunks to it.
            if stable_counts.get(newest, 0) >= 1:
                try:
                    return _read_png(newest, require_complete=True)
                except RuntimeError:
                    pass

        raise RuntimeError("MiSTer did not finish creating the screenshot in time")


def safe_script_path(path):
    value = str(path or "").strip()
    if not value:
        raise ValueError("Script path is required")
    if "\x00" in value or "\n" in value or "\r" in value:
        raise ValueError("Invalid script path")
    if not os.path.isabs(value):
        value = os.path.join(SCRIPTS_ROOT, value)
    real = os.path.realpath(value)
    root = os.path.realpath(SCRIPTS_ROOT)
    if real == root or not real.startswith(root + os.sep):
        raise ValueError("Script must be inside /media/fat/Scripts")
    if not real.lower().endswith(".sh"):
        raise ValueError("Only .sh scripts can be launched")
    if not os.path.isfile(real):
        raise ValueError("Script not found")
    return real


def list_scripts():
    results = []
    root_real = os.path.realpath(SCRIPTS_ROOT)
    if not os.path.isdir(root_real):
        return results
    for base, dirs, files in os.walk(root_real):
        dirs[:] = sorted([d for d in dirs if not d.startswith(".") and d != ".config"], key=str.lower)
        for filename in sorted(files, key=str.lower):
            if filename.startswith(".") or not filename.lower().endswith(".sh"):
                continue
            path = os.path.join(base, filename)
            try:
                real = os.path.realpath(path)
                if not real.startswith(root_real + os.sep) or not os.path.isfile(real):
                    continue
                rel = os.path.relpath(real, root_real).replace(os.sep, "/")
                name = os.path.splitext(os.path.basename(real))[0].replace("_", " ")
                results.append({"name": name, "path": real, "relative": rel})
            except Exception:
                continue
    results.sort(key=lambda item: (item["relative"].count("/"), item["relative"].lower()))
    return results


def _switch_tty(number):
    command = shutil_which("chvt") or "/bin/chvt"
    try:
        return subprocess.call([command, str(int(number))], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) == 0
    except Exception:
        return False


def script_status():
    global _script_proc, _script_path, _script_started
    with _script_lock:
        running_now = bool(_script_proc is not None and _script_proc.poll() is None)
        if not running_now and _script_proc is not None:
            _script_proc = None
            _script_path = ""
            _script_started = 0.0
        return {
            "running": running_now,
            "path": _script_path if running_now else "",
            "name": os.path.basename(_script_path) if running_now else "",
            "started": _script_started if running_now else 0,
        }


def _watch_script(proc):
    global _script_proc, _script_path, _script_started
    try:
        proc.wait()
    except Exception:
        pass
    with _script_lock:
        if _script_proc is proc:
            _script_proc = None
            _script_path = ""
            _script_started = 0.0
    time.sleep(0.15)
    _switch_tty(1)


def launch_script(path):
    global _script_proc, _script_path, _script_started
    script = safe_script_path(path)
    with _script_lock:
        if _script_proc is not None and _script_proc.poll() is None:
            raise RuntimeError("Another script is already running")

        script_dir = os.path.dirname(script)
        quoted_script = shlex.quote(script)
        quoted_dir = shlex.quote(script_dir)
        launcher = "\n".join([
            "#!/bin/bash",
            "export LC_ALL=en_US.UTF-8",
            "export HOME=/root",
            "export LESSKEY=/media/fat/linux/lesskey",
            "cd -- %s" % quoted_dir,
            "if [ -x %s ]; then exec %s; else exec /bin/bash %s; fi" % (quoted_script, quoted_script, quoted_script),
            "",
        ])
        with open(SCRIPT_LAUNCHER, "w") as handle:
            handle.write(launcher)
        os.chmod(SCRIPT_LAUNCHER, 0o700)

        agetty = shutil_which("agetty") or "/sbin/agetty"
        if not os.path.exists(agetty):
            raise RuntimeError("agetty is not available")

        _switch_tty(2)
        proc = subprocess.Popen(
            [agetty, "-a", "root", "-l", SCRIPT_LAUNCHER, "--nohostname", "-L", "tty2", "linux"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            preexec_fn=os.setsid,
            close_fds=True,
        )
        _script_proc = proc
        _script_path = script
        _script_started = time.time()
        threading.Thread(target=_watch_script, args=(proc,), daemon=True).start()
        return script_status()


def stop_script():
    global _script_proc, _script_path, _script_started
    with _script_lock:
        proc = _script_proc
        if proc is None or proc.poll() is not None:
            _script_proc = None
            _script_path = ""
            _script_started = 0.0
            _switch_tty(1)
            return False
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
        except Exception:
            try:
                proc.terminate()
            except Exception:
                pass
    try:
        proc.wait(timeout=2.0)
    except Exception:
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
    with _script_lock:
        if _script_proc is proc:
            _script_proc = None
            _script_path = ""
            _script_started = 0.0
    _switch_tty(1)
    return True


def open_script_console():
    status = script_status()
    if not status["running"]:
        raise RuntimeError("No script is currently running")
    if not _switch_tty(2):
        raise RuntimeError("Unable to switch to the script console")
    return status


def close_script_console():
    if not _switch_tty(1):
        raise RuntimeError("Unable to return to the MiSTer console")
    return script_status()


def shutil_which(command):
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        path = os.path.join(directory, command)
        if os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return ""


GAMES_HTML = r'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>Games · MiSTer Companion Remote</title><style>
:root{--bg:#120f1c;--panel:#1b1628;--panel2:#2b2340;--text:#f2ecff;--muted:#b5a9c9;--accent:#8b5cf6;--accent2:#a78bfa;--ok:#39d98a;--danger:#d95768;--border:#3a2f55;--shadow:0 18px 55px rgba(0,0,0,.42)}*{box-sizing:border-box}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#261c3d 0,#120f1c 48%,#0b0911 100%);color:var(--text);font-family:Inter,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}.shell{width:min(1220px,100%);margin:auto;padding:16px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:12px 16px;background:rgba(27,22,40,.94);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow)}.brand{display:flex;align-items:center;gap:12px}.brand img{width:74px}.brand h1{font-size:1rem;margin:0}.brand p{margin:3px 0 0;color:var(--muted);font-size:.78rem}.nav{display:flex;gap:8px;margin:12px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:10px;font-weight:800}.nav a.active,.nav a:hover{background:var(--accent);border-color:var(--accent2)}.card{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:22px;box-shadow:var(--shadow)}.tools{display:grid;grid-template-columns:minmax(180px,280px) minmax(150px,190px) 1fr;gap:10px;padding:14px;border-bottom:1px solid var(--border)}.tools select,.tools input{width:100%;min-height:46px;border-radius:12px;border:1px solid var(--border);background:var(--panel2);color:var(--text);padding:0 12px;font:inherit}.summary{color:var(--muted);font-size:.76rem;padding:10px 14px 0}.games{display:grid;grid-template-columns:repeat(auto-fill,minmax(190px,1fr));gap:12px;padding:14px}.game{overflow:hidden;background:var(--panel2);border:1px solid var(--border);border-radius:16px;cursor:pointer;transition:.12s}.game:hover{transform:translateY(-2px);border-color:var(--accent2)}.art{height:180px;background:#100c18;display:flex;align-items:center;justify-content:center;color:var(--muted);overflow:hidden}.art img{width:100%;height:100%;object-fit:contain}.game h3{font-size:.9rem;margin:10px 11px 4px;line-height:1.25}.game p{color:var(--muted);font-size:.72rem;margin:0 11px 12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.system-tag{display:inline-block;color:var(--accent2);font-size:.68rem;font-weight:800;margin:8px 11px 0}.games.list-view{display:block}.games.list-view .game{display:grid;grid-template-columns:minmax(0,1fr) auto;grid-template-areas:'title system' 'path system';align-items:center;gap:2px 12px;padding:10px 12px;margin-bottom:7px;border-radius:12px}.games.list-view .game h3{grid-area:title;margin:0;font-size:.9rem}.games.list-view .game p{grid-area:path;margin:2px 0 0;font-size:.72rem}.games.list-view .system-tag{grid-area:system;margin:0;white-space:nowrap}.empty{padding:40px;text-align:center;color:var(--muted)}.load-more-wrap{text-align:center;padding:0 14px 18px}.load-more{border:1px solid #5b4a7a;background:linear-gradient(180deg,#352a4f,#241d35);color:var(--text);border-radius:12px;min-height:44px;padding:0 24px;font-weight:800;cursor:pointer}.load-more[hidden]{display:none}.toast{position:fixed;left:50%;bottom:20px;transform:translate(-50%,20px);opacity:0;background:#2b2340;border:1px solid #5b4a7a;border-radius:12px;padding:11px 16px;z-index:120;transition:.2s}.toast.show{opacity:1;transform:translate(-50%,0)}@media(max-width:700px){.map-item{grid-template-columns:minmax(80px,.8fr) minmax(0,1.2fr)}.map-listen{grid-column:2;width:100%}.shell{padding:7px}.brand img{width:46px}.brand p{display:none}.nav{gap:5px}.nav a{padding:7px 3px;font-size:.72rem}.tools{grid-template-columns:1fr;padding:8px}.games{grid-template-columns:repeat(2,minmax(0,1fr));padding:8px;gap:8px}.art{height:145px}}
</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div></header><nav class="nav"><a href="/">Home</a><a href="/controller">Controller</a><a href="/keyboard">Keyboard</a><a href="/games" class="active">Games</a><a href="/scripts">Scripts</a><a href="/bluebridge">BlueBridge</a></nav><main class="card"><div class="tools"><select id="system"><option>Loading systems…</option></select><select id="view" aria-label="Game view"><option value="artwork">Artwork view</option><option value="list">List view</option></select><input id="search" type="search" placeholder="Search games"></div><div class="summary" id="summary"></div><div class="games" id="games"><div class="empty">Loading systems…</div></div><div class="load-more-wrap"><button class="load-more" id="more" hidden>Load more</button></div></main></div><div class="toast"></div><script>
const systemSelect=document.querySelector('#system'),viewSelect=document.querySelector('#view'),search=document.querySelector('#search'),games=document.querySelector('#games'),summary=document.querySelector('#summary'),more=document.querySelector('#more'),toast=document.querySelector('.toast');
let systems=[],offset=0,activeController=null,requestSerial=0,loadingMore=false,loadedGames=[];const PAGE=200;
let viewMode=localStorage.getItem('companionGamesView')||'artwork';if(!['artwork','list'].includes(viewMode))viewMode='artwork';viewSelect.value=viewMode;
function note(s){toast.textContent=s;toast.classList.add('show');clearTimeout(toast._t);toast._t=setTimeout(()=>toast.classList.remove('show'),2400)}
async function json(url,options={}){const r=await fetch(url,options);let j;try{j=await r.json()}catch(_){throw new Error('Invalid response from Companion Remote')};if(!r.ok||j.ok===false)throw new Error(j.message||('Request failed ('+r.status+')'));return j}
function current(){return systemSelect.value||'All'}
function updatePlaceholder(){const id=current(),s=systems.find(x=>x.id===id);search.placeholder=id==='All'?'Search all games':'Search '+(s?s.name:id)}
async function loadSystems(){try{const j=await json('/api/games/systems');systems=(j.systems||[]).filter(s=>s.launchable);systemSelect.innerHTML='';const all=document.createElement('option');all.value='All';all.textContent='All systems';systemSelect.appendChild(all);for(const s of systems){const o=document.createElement('option');o.value=s.id;o.textContent=s.name;systemSelect.appendChild(o)}if(systems.length)systemSelect.value=systems[0].id;else systemSelect.value='All';updatePlaceholder();await loadGames(true)}catch(e){games.innerHTML='<div class="empty">'+e.message+'</div>';summary.textContent='';more.hidden=true}}
function attachLaunch(el,g){el.addEventListener('click',async()=>{if(!confirm('Launch '+g.name+'?'))return;try{await json('/api/games/launch',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({system:g.system,path:g.path})});note('Launching '+g.name+'…')}catch(e){note(e.message)}})}
function renderGame(g,viewSystem){const el=document.createElement('article');el.className='game';if(viewMode==='list'){el.innerHTML='<h3></h3><p></p>'+(viewSystem==='All'?'<span class="system-tag"></span>':'');if(viewSystem==='All')el.querySelector('.system-tag').textContent=g.system}else{el.innerHTML='<div class="art"><img loading="lazy" alt=""></div>'+(viewSystem==='All'?'<span class="system-tag"></span>':'')+'<h3></h3><p></p>';const img=el.querySelector('img');img.src=g.artwork;img.onerror=()=>{const box=img.parentElement;box.textContent='No artwork'};if(viewSystem==='All')el.querySelector('.system-tag').textContent=g.system}el.querySelector('h3').textContent=g.name;el.querySelector('p').textContent=g.path;attachLaunch(el,g);games.appendChild(el)}
function renderLoaded(viewSystem){games.classList.toggle('list-view',viewMode==='list');games.innerHTML='';for(const g of loadedGames)renderGame(g,viewSystem);if(!loadedGames.length)games.innerHTML='<div class="empty">No matching games found.</div>'}
async function loadGames(reset){
  if(!reset&&loadingMore)return;
  const viewSystem=current(),query=search.value;
  if(reset){
    if(activeController)activeController.abort();
    activeController=new AbortController();
    requestSerial++;
    offset=0;loadingMore=false;loadedGames=[];
    games.classList.toggle('list-view',viewMode==='list');
    games.innerHTML='<div class="empty">Loading '+(viewSystem==='All'?'all systems':viewSystem)+'…</div>';
    summary.textContent='';more.hidden=true;
  }else{
    if(!activeController)activeController=new AbortController();
    loadingMore=true;
  }
  const serial=requestSerial,controller=activeController,startOffset=offset;
  try{
    const url='/api/games/list?system='+encodeURIComponent(viewSystem)+'&q='+encodeURIComponent(query)+'&offset='+startOffset+'&limit='+PAGE;
    const j=await json(url,{signal:controller.signal});
    if(serial!==requestSerial||controller.signal.aborted||viewSystem!==current()||query!==search.value)return;
    loadedGames.push(...(j.games||[]));
    renderLoaded(viewSystem);
    offset=startOffset+(j.games||[]).length;
    const total=Number(j.total||0);
    summary.textContent=total+' game'+(total===1?'':'s')+(viewSystem==='All'?' across all systems':' in '+viewSystem);
    more.hidden=!j.has_more;
  }catch(e){
    if(e.name==='AbortError')return;
    if(serial!==requestSerial)return;
    if(reset)games.innerHTML='<div class="empty">'+e.message+'</div>';else note(e.message);
    more.hidden=true;
  }finally{
    if(serial===requestSerial)loadingMore=false;
  }
}
systemSelect.addEventListener('change',()=>{updatePlaceholder();loadGames(true)});
viewSelect.addEventListener('change',()=>{viewMode=viewSelect.value;localStorage.setItem('companionGamesView',viewMode);renderLoaded(current())});
let timer;search.addEventListener('input',()=>{clearTimeout(timer);timer=setTimeout(()=>loadGames(true),250)});
more.addEventListener('click',()=>loadGames(false));
loadSystems();
</script></body></html>'''.encode("utf-8")


SCRIPTS_HTML = r'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>Scripts - MiSTer Companion Remote</title><style>
:root{--bg:#120f1c;--panel:#1b1628;--panel2:#2b2340;--text:#f2ecff;--muted:#b5a9c9;--accent:#8b5cf6;--accent2:#a78bfa;--danger:#d95768;--border:#3a2f55;--shadow:0 18px 55px rgba(0,0,0,.42)}*{box-sizing:border-box}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#261c3d 0,#120f1c 48%,#0b0911 100%);color:var(--text);font-family:Inter,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}.shell{width:min(1220px,100%);margin:auto;padding:16px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:12px 16px;background:rgba(27,22,40,.94);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow)}.brand{display:flex;align-items:center;gap:12px}.brand img{width:74px}.brand h1{font-size:1rem;margin:0}.brand p{margin:3px 0 0;color:var(--muted);font-size:.78rem}.nav{display:flex;gap:8px;margin:12px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:10px;font-weight:800}.nav a.active,.nav a:hover{background:var(--accent);border-color:var(--accent2)}.card{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:22px;box-shadow:var(--shadow)}.tools{display:grid;grid-template-columns:1fr auto auto;gap:10px;padding:14px;border-bottom:1px solid var(--border)}input{min-height:46px;border-radius:12px;border:1px solid var(--border);background:var(--panel2);color:var(--text);padding:0 12px;font:inherit}.btn{border:1px solid #5b4a7a;background:linear-gradient(180deg,#352a4f,#241d35);color:var(--text);border-radius:12px;min-height:46px;padding:0 16px;font-weight:800;cursor:pointer}.btn.danger{background:#48232d;border-color:#7a3848}.btn:disabled{opacity:.45;cursor:not-allowed}.statusline{padding:12px 14px;color:var(--muted);border-bottom:1px solid var(--border)}.statusline strong{color:var(--text)}.scripts{padding:12px}.script{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:12px;align-items:center;padding:12px 14px;margin-bottom:8px;background:var(--panel2);border:1px solid var(--border);border-radius:14px}.script h3{margin:0 0 4px;font-size:.92rem}.script p{margin:0;color:var(--muted);font-size:.72rem;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.empty{padding:40px;text-align:center;color:var(--muted)}.toast{position:fixed;left:50%;bottom:20px;transform:translate(-50%,20px);opacity:0;background:#2b2340;border:1px solid #5b4a7a;border-radius:12px;padding:11px 16px;z-index:120;transition:.2s}.toast.show{opacity:1;transform:translate(-50%,0)}@media(max-width:700px){.map-item{grid-template-columns:minmax(80px,.8fr) minmax(0,1.2fr)}.map-listen{grid-column:2;width:100%}.shell{padding:7px}.brand img{width:46px}.brand p{display:none}.nav{gap:5px}.nav a{padding:7px 3px;font-size:.68rem}.tools{grid-template-columns:1fr 1fr}.tools input{grid-column:1/-1}.script{grid-template-columns:1fr}.script .btn{width:100%}}
</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div></header><nav class="nav"><a href="/">Home</a><a href="/controller">Controller</a><a href="/keyboard">Keyboard</a><a href="/games">Games</a><a href="/scripts" class="active">Scripts</a><a href="/bluebridge">BlueBridge</a></nav><main class="card"><div class="tools"><input id="search" type="search" placeholder="Search scripts"><button class="btn" id="console">Open console</button><button class="btn danger" id="stop">Stop script</button></div><div class="statusline" id="status">Checking script status...</div><div class="scripts" id="scripts"><div class="empty">Loading scripts...</div></div></main></div><div class="toast"></div><script>
const scriptsEl=document.querySelector('#scripts'),search=document.querySelector('#search'),statusEl=document.querySelector('#status'),consoleBtn=document.querySelector('#console'),stopBtn=document.querySelector('#stop'),toast=document.querySelector('.toast');let scripts=[];
function note(s){toast.textContent=s;toast.classList.add('show');clearTimeout(toast._t);toast._t=setTimeout(()=>toast.classList.remove('show'),2400)}
async function json(url,options={}){const r=await fetch(url,options);let j;try{j=await r.json()}catch(_){throw new Error('Invalid response from Companion Remote')};if(!r.ok||j.ok===false)throw new Error(j.message||('Request failed ('+r.status+')'));return j}
function render(){const q=search.value.trim().toLowerCase(),items=scripts.filter(s=>!q||s.name.toLowerCase().includes(q)||s.relative.toLowerCase().includes(q));scriptsEl.innerHTML='';if(!items.length){scriptsEl.innerHTML='<div class="empty">No matching scripts found.</div>';return}for(const s of items){const row=document.createElement('article');row.className='script';const info=document.createElement('div');const h=document.createElement('h3');h.textContent=s.name;const p=document.createElement('p');p.textContent=s.relative;info.append(h,p);const b=document.createElement('button');b.className='btn';b.textContent='Launch';b.onclick=()=>launch(s);row.append(info,b);scriptsEl.appendChild(row)}}
function showStatus(st){if(st&&st.running){statusEl.innerHTML='<strong>Running:</strong> '+(st.name||st.path);consoleBtn.disabled=false;stopBtn.disabled=false}else{statusEl.textContent='No script is currently running.';consoleBtn.disabled=true;stopBtn.disabled=true}}
async function load(){try{const j=await json('/api/scripts/list');scripts=j.scripts||[];render();showStatus(j.status)}catch(e){scriptsEl.innerHTML='<div class="empty">'+e.message+'</div>'}}
async function refreshStatus(){try{const j=await json('/api/scripts/status');showStatus(j.status)}catch(_){}}
async function launch(s){if(!confirm('Launch '+s.name+'?'))return;try{const j=await json('/api/scripts/launch',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({path:s.path})});showStatus(j.status);note('Launching '+s.name+'...')}catch(e){note(e.message)}}
consoleBtn.onclick=async()=>{try{const j=await json('/api/scripts/console',{method:'POST'});showStatus(j.status);note('Script console opened on MiSTer')}catch(e){note(e.message)}};
stopBtn.onclick=async()=>{if(!confirm('Stop the active script?'))return;try{const j=await json('/api/scripts/stop',{method:'POST'});showStatus(j.status);note(j.message)}catch(e){note(e.message)}};
search.addEventListener('input',render);load();setInterval(refreshStatus,2000);
</script></body></html>'''.encode("utf-8")



BLUEBRIDGE_HTML = r'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#120f1c"><title>MC BlueBridge</title><style>
:root{--panel:#1b1628;--panel2:#241d35;--panel3:#2d2442;--text:#f4efff;--muted:#b7acca;--accent:#8b5cf6;--accent2:#a78bfa;--ok:#39d98a;--danger:#e16978;--border:#3b3055;--shadow:0 18px 50px rgba(0,0,0,.35)}*{box-sizing:border-box}html,body{margin:0;min-height:100%;background:radial-gradient(circle at top,#281d40,#120f1c 50%,#0b0911);color:var(--text);font-family:Inter,system-ui,-apple-system,"Segoe UI",sans-serif}button,input,select{font:inherit}.shell{width:min(1180px,100%);margin:auto;padding:14px}.topbar{display:flex;align-items:center;justify-content:space-between;gap:12px;background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:18px;padding:11px 15px;box-shadow:var(--shadow)}.brand{display:flex;align-items:center;gap:11px}.brand img{width:58px}.brand h1{margin:0;font-size:1rem}.brand p{margin:3px 0 0;color:var(--muted);font-size:.76rem}.pill{display:inline-flex;align-items:center;gap:7px;padding:7px 10px;border:1px solid var(--border);border-radius:999px;background:var(--panel2);font-size:.78rem;font-weight:800}.dot{width:9px;height:9px;border-radius:50%;background:var(--danger)}.pill.ok .dot{background:var(--ok)}.nav{display:flex;gap:7px;margin:10px 0}.nav a{flex:1;text-align:center;text-decoration:none;color:var(--text);background:var(--panel);border:1px solid var(--border);border-radius:11px;padding:9px 5px;font-size:.8rem;font-weight:800}.nav a.active{background:var(--accent);border-color:var(--accent2)}.panel{background:rgba(27,22,40,.96);border:1px solid var(--border);border-radius:18px;box-shadow:var(--shadow);padding:15px;margin-bottom:12px}.btn{border:1px solid #5b4a7a;background:linear-gradient(180deg,#382c52,#251d37);color:var(--text);border-radius:10px;padding:9px 12px;font-weight:800;cursor:pointer;min-height:38px}.btn.primary{background:var(--accent);border-color:var(--accent2)}.btn.danger{background:#4a242e;border-color:#7c3b49}.btn.small{min-height:32px;padding:6px 9px;font-size:.74rem}.btn:disabled{opacity:.4;cursor:default}.subtle{color:var(--muted);font-size:.76rem;line-height:1.45}.controller-head{display:flex;justify-content:space-between;align-items:flex-start;gap:12px}.controller-head h2{margin:3px 0 4px;font-size:1.3rem}.status-grid{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:7px;margin-top:13px}.stat{background:#171222;border:1px solid var(--border);border-radius:10px;padding:9px}.stat span{display:block;color:var(--muted);font-size:.68rem}.stat strong{display:block;font-size:.8rem;margin-top:3px;word-break:break-word}.stat.action{cursor:pointer;transition:border-color .15s,background .15s}.stat.action:hover{border-color:var(--accent2);background:var(--panel2)}.under-card{display:flex;gap:8px;margin:-2px 0 12px}.under-card .btn{flex:1}.toolbar{display:flex;justify-content:space-between;gap:10px;align-items:center;flex-wrap:wrap}.toolbar h2,.toolbar h3{margin:0}.profile-pills{display:flex;gap:7px;overflow:auto;padding:4px 0 9px}.profile-pill{border:1px solid var(--border);background:var(--panel2);color:var(--text);border-radius:999px;padding:8px 12px;white-space:nowrap;cursor:pointer}.profile-pill.active{background:var(--accent);border-color:var(--accent2)}.editor-head{display:flex;justify-content:space-between;align-items:flex-start;gap:12px;margin:10px 0}.editor-head h2{margin:0}.actions{display:flex;gap:7px;flex-wrap:wrap}.tabs{display:flex;gap:6px;border-bottom:1px solid var(--border);padding-bottom:9px;margin-bottom:13px;overflow:auto}.tab{border:0;background:transparent;color:var(--muted);padding:8px 11px;border-radius:9px;font-weight:800;cursor:pointer;white-space:nowrap}.tab.active{background:var(--panel3);color:var(--text)}.tabpage{display:none}.tabpage.active{display:block}.surface{background:var(--panel2);border:1px solid var(--border);border-radius:14px;padding:14px;margin-bottom:10px}.surface h3{margin:0 0 5px}.notice{padding:11px 12px;background:#171222;border:1px solid var(--border);border-radius:11px;color:var(--muted);font-size:.76rem;line-height:1.45;margin-bottom:10px}.map-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}.map-item{display:grid;grid-template-columns:minmax(95px,.8fr) minmax(130px,1.2fr) auto;align-items:center;gap:8px;padding:9px;background:#171222;border-radius:10px;border:1px solid transparent}.map-item.hit{border-color:var(--accent2)}select,input[type=text],input[type=number]{width:100%;background:#100d18;color:var(--text);border:1px solid var(--border);border-radius:10px;padding:9px}.form-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}.form-group label{display:block;font-size:.76rem;font-weight:800;margin-bottom:5px}.switch-row{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:11px 12px;background:#171222;border-radius:10px;margin-bottom:10px}.switch{position:relative;width:46px;height:26px;flex:none}.switch input{opacity:0;width:0;height:0}.slider{position:absolute;inset:0;background:#4b405c;border-radius:999px}.slider:before{content:"";position:absolute;width:20px;height:20px;left:3px;top:3px;border-radius:50%;background:#fff;transition:.15s}.switch input:checked+.slider{background:var(--accent)}.switch input:checked+.slider:before{transform:translateX(20px)}.button-checks{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:7px}.check{display:flex;gap:6px;align-items:center;background:#171222;border-radius:9px;padding:8px;font-size:.75rem}.macro-card{background:#171222;border:1px solid var(--border);border-radius:12px;padding:12px;margin-bottom:9px}.macro-head{display:flex;justify-content:space-between;gap:10px;align-items:center}.macro-grid{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:10px}.macro-output{margin-top:10px}.capture-select{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:7px}.paired-list{display:grid;gap:8px;margin-top:12px}.paired-row{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:12px;align-items:center;background:var(--panel2);border:1px solid var(--border);border-radius:13px;padding:12px}.paired-row.connected{border-color:var(--accent2)}.paired-row h3{margin:0 0 4px;font-size:.92rem}.firmware-update{display:grid;grid-template-columns:minmax(0,1.4fr) minmax(220px,1fr) auto;gap:9px;align-items:end;margin-top:12px}.firmware-update input[type=file]{width:100%;background:#100d18;color:var(--text);border:1px solid var(--border);border-radius:10px;padding:8px}.firmware-status{margin-top:9px}.firmware-status.busy{color:var(--accent2)}.firmware-status.error{color:var(--danger)}.firmware-status.warning{color:#e7bd63}.maintenance-actions{display:flex;gap:8px;flex-wrap:wrap;margin-top:12px}.maintenance-actions .btn{flex:1;min-width:180px}.search{margin-top:10px}.tester-buttons{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:7px}.test-key{padding:10px;background:#171222;border:1px solid var(--border);border-radius:10px;text-align:center;font-size:.75rem}.test-key.on{background:var(--accent);border-color:var(--accent2)}.analog-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px;margin-top:10px}.analog{background:#171222;border-radius:10px;padding:10px}.analog strong{display:block}.tester-banner{background:#2b2045;border:1px solid var(--accent2);border-radius:11px;padding:10px;margin-bottom:10px}.page{display:none}.page.active{display:block}.modal{display:none;position:fixed;inset:0;background:rgba(8,6,13,.82);z-index:100;align-items:center;justify-content:center;padding:20px}.modal.show{display:flex}.modal-card{width:min(430px,100%);background:var(--panel);border:1px solid var(--accent2);border-radius:18px;padding:20px;box-shadow:var(--shadow);text-align:center}.modal-card h3{margin-top:0}.footer{text-align:center;color:var(--muted);font-size:.72rem;padding:8px}.hidden{display:none!important}@media(max-width:800px){.status-grid{grid-template-columns:repeat(2,minmax(0,1fr))}.map-grid,.form-grid,.macro-grid{grid-template-columns:1fr}.button-checks,.tester-buttons{grid-template-columns:repeat(2,minmax(0,1fr))}.analog-grid{grid-template-columns:1fr}.map-item{grid-template-columns:90px minmax(0,1fr)}.map-item .listen{grid-column:2}.controller-head,.editor-head{align-items:stretch;flex-direction:column}.controller-head .btn{width:100%}.nav a{font-size:.7rem;padding:8px 2px}.brand img{width:45px}.brand p{display:none}}
.btn.back{background:#493268;border-color:#c4a7ff;color:#fff;flex-shrink:0}.btn.back:hover{background:#5a3e80}.btn.back:focus-visible{outline:2px solid #fff;outline-offset:3px}.adapter-name{margin-top:15px;padding-top:15px;border-top:1px solid var(--border)}.diagnostics-panel summary{cursor:pointer;font-weight:700;padding:4px 0}.diagnostics-panel .diagnostics-controls{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}.diagnostics-panel pre{max-height:220px;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere;font-size:.78rem}.diagnostics-panel .btn{min-height:36px;padding:7px 12px}.diagnostics-panel .diagnostics-details{margin-top:12px}.connection-summary{display:flex;flex-direction:column;align-items:flex-end;gap:4px}.adapter-identity{font-size:.82rem;font-weight:700;color:var(--text);padding:0 10px}.topbar{flex-wrap:wrap}@media(max-width:800px){.under-card,.tabs{flex-wrap:wrap}.under-card .btn{flex:1 1 145px;min-width:0}}</style></head><body><div class="shell"><header class="topbar"><div class="brand"><img src="/assets/logo.png?logo=4385225a50" alt="MiSTer Companion"><div><h1>MiSTer Companion Remote</h1><p>Browser remote v4.8.0</p></div></div><div class="connection-summary"><div id="connection" class="pill"><i class="dot"></i><span>Not detected</span></div><div id="adapterIdentity" class="adapter-identity hidden" role="status" aria-live="polite"></div></div></header><nav class="nav"><a href="/">Home</a><a href="/controller">Controller</a><a href="/keyboard">Keyboard</a><a href="/games">Games</a><a href="/scripts">Scripts</a><a href="/bluebridge" class="active">BlueBridge</a></nav>
<section id="adapterSelection" class="panel hidden"><label for="adapterSelector">Adapter to manage</label><select id="adapterSelector" onchange="selectAdapter(this.value)"></select></section><main id="overviewPage" class="page active"><section id="controllerModePanel" class="panel hidden"><label for="controllerMode">Controller mode</label><select id="controllerMode" onchange="controllerModeChanged()"><option value="0">Single controller</option><option value="1">Multi-controller (MiSTer only)</option></select><p class="subtle">Multi mode supports up to two controllers with profiles, mappings and rumble. Turbo and macros are disabled. May increase input latency. Changing mode restarts the adapter.</p><div id="multiControllerSelection" class="hidden"><label for="liveController">Connected controllers</label><select id="liveController" onchange="selectLiveController(this.value)"></select></div></section><section id="controllerCard" class="panel"><div class="controller-head"><div><div class="subtle">Current controller</div><h2 id="currentController">No controller connected</h2><div id="currentState" class="subtle">Turn on a paired controller normally, or start pairing to add one.</div></div><button id="disconnectBtn" class="btn hidden" onclick="disconnectController()">Disconnect</button></div><div class="status-grid"><div class="stat action" onclick="openFirmware()" role="button" tabindex="0"><span>Firmware</span><strong id="firmware">-</strong></div><div class="stat"><span>Bluetooth</span><strong id="bluetooth">-</strong></div><div class="stat"><span>USB output</span><strong id="usbReady">-</strong></div><div class="stat"><span>Battery</span><strong id="battery">-</strong></div><div class="stat"><span>Output</span><strong id="fixedOutput" class="hidden">MiSTer</strong><select id="outputMode" onchange="outputChanged()"><optgroup label="MiSTer"><option value="1">MiSTer</option></optgroup><optgroup label="Computer"><option value="2">X-Input (BlueBridge)</option><option value="7" disabled>X-Input (X360) (requires firmware v2.0.0+)</option><option value="3">Generic HID</option><option value="6" disabled>DualSense (requires firmware v1.1.0+)</option></optgroup><optgroup label="Console"><option value="4">Nintendo Switch</option><option value="5">Xbox 360</option></optgroup></select></div><div class="stat"><span>Active profile</span><strong id="activeProfile">-</strong></div></div></section><div class="under-card"><button id="pairBtn" class="btn" onclick="pair(true)">Start Pairing</button><button class="btn" onclick="openPaired()">Paired Controllers</button><button class="btn" onclick="openBlocked()">Blocked Devices</button><button id="testerBtn" class="btn hidden" onclick="openTester()">Controller Tester</button><button class="btn" onclick="openFirmware()">Firmware</button></div>
<section id="controllerManagement" class="panel"><div class="toolbar"><div><h2 id="manageTitle">Profiles</h2><div id="manageState" class="subtle">Select a paired controller to manage its profiles.</div></div><button id="closeControllerBtn" class="btn small hidden" onclick="closeManagedController()">Close Controller</button></div><div id="controllerModelPanel" class="surface hidden"><h3>Controller Model</h3><p class="subtle">Automatic keeps the default mapping. Select a preset to use a different controller layout. Saving a changed preset disconnects this controller. Turn it back on to apply the change.</p><div class="capture-select"><select id="controllerModel"><option value="0">Automatic</option><option value="1">Brawler64 NSO Edition</option></select><button id="controllerModelSave" class="btn" onclick="saveControllerModel()">Save model</button></div></div><div id="outputOverridePanel" class="surface hidden"><h3>Controller USB output override</h3><p class="subtle">Apply this output when this controller connects. Default uses the adapter output. Only MiSTer supports multiple controllers; other overrides use this controller alone. Saving applies on the next connection.</p><label for="controllerOutputOverride">USB output</label><div class="capture-select"><select id="controllerOutputOverride"></select><button id="controllerOutputSave" class="btn" onclick="saveControllerOutput()">Save override</button></div></div><div id="profilePills" class="profile-pills"></div><div id="newProfileRow" class="capture-select"><input id="newProfile" type="text" maxlength="23" placeholder="New profile name"><button class="btn" onclick="createProfile()">Create</button></div><div id="editor" class="hidden"><div id="profileEditorHeader" class="editor-head"><div><div id="crumb" class="subtle"></div><h2 id="profileTitle"></h2></div><div class="actions"><button id="activateBtn" class="btn small" onclick="activateCurrent()">Activate</button><button class="btn small" onclick="duplicateCurrent()">Duplicate</button><button id="deleteBtn" class="btn small danger" onclick="deleteCurrent()">Delete</button><button class="btn primary" onclick="saveProfile()">Save</button></div></div><div id="controllerTabs" class="tabs"><button class="tab active" data-tab="mapping">Mapping</button><button class="tab" data-tab="analog">Analog</button><button class="tab" data-tab="turbo">Turbo</button><button class="tab" data-tab="macros">Macros</button><button id="touchMouseTab" class="tab hidden" data-tab="touchMousePanel">Touchpad &amp; Gyro</button><button id="lightbarTab" class="tab hidden" data-tab="lightbarPanel">Lightbar</button><button class="tab" data-tab="advanced">Advanced</button></div>
<div id="mapping" class="tabpage active"><div class="surface"><div class="toolbar"><div><h3>Controller mapping</h3><div class="subtle">Choose mappings from the list, or use the controller while it is connected.</div></div><button class="btn small" onclick="resetMapping()">Reset mapping</button><button id="sourceListen" class="btn small" onclick="captureMappingSource()">Press controller button</button></div><div id="mapGrid" class="map-grid"></div></div></div>
<div id="analog" class="tabpage"><div class="surface"><h3>Analog controls</h3><div class="form-grid"><div class="form-group"><label>Left stick deadzone (%)</label><input id="dzL" type="number" min="0" max="50"></div><div class="form-group"><label>Right stick deadzone (%)</label><input id="dzR" type="number" min="0" max="50"></div><div class="form-group"><label>Trigger deadzone (%)</label><input id="dzT" type="number" min="0" max="50"></div></div><div id="invertRows"></div></div></div>
<div id="turbo" class="tabpage"><div class="surface"><div class="switch-row"><div><strong>Turbo</strong><div class="subtle">Turn Turbo on or off without losing its configuration.</div></div><label class="switch"><input id="turboEnabled" type="checkbox"><span class="slider"></span></label></div><div class="form-group"><label>How Turbo is controlled</label><select id="turboMode" onchange="renderTurboHelp()"><option value="0">Button shortcut (modifier + target)</option><option value="1">Dedicated button - press to toggle</option><option value="2">Dedicated button - hold while using Turbo</option></select></div><div id="turboShortcut"><div class="form-group"><label>Shortcut modifier</label><div class="capture-select"><select id="turboModifier"></select><button class="btn small live-only" onclick="captureSelect('turboModifier','Choose Turbo modifier')">Press button</button></div></div><div id="shortcutHelp" class="notice"></div></div><div id="turboDedicated" class="hidden"><div class="form-group"><label>Dedicated Turbo control</label><div class="capture-select"><select id="turboControl"></select><button class="btn small live-only" onclick="captureSelect('turboControl','Choose Turbo control')">Press button</button></div></div></div><div class="form-group"><label>Turbo rate (Hz)</label><input id="turboRate" type="number" min="1" max="30"></div><div class="form-group"><label>Buttons that use Turbo</label><div id="turboButtons" class="button-checks"></div></div></div></div>
<div id="macros" class="tabpage"><div class="surface"><h3>Macros</h3><p class="subtle">Name the macro, choose what it sends, and assign the physical controller button that activates it. Disabling a macro preserves everything.</p><div id="macroList"></div></div></div>
<div id="touchMousePanel" class="tabpage hidden"><div class="surface">
<h2>DualShock 4 Touchpad and Gyro</h2>
<label><input id="touchMouseEnabled" type="checkbox" onchange="touchMouseDirty=true"> Use DS4 touchpad as a USB mouse</label>
<p class="subtle">Slide and press the DS4 touchpad. Requires single-controller MiSTer output. Other gamepad controls remain available.</p>
<div id="ds4RightClickSection" class="hidden">
<label><input id="ds4RightClickEnabled" type="checkbox" onchange="ds4RightClickDirty=true"> Enable right-click on the right half of the DS4 touchpad</label>
<p class="subtle">Off: the whole pad clicks the left mouse button. On: left half = left-click; right half = right-click. A held click keeps its button until release. Mouse output must also be enabled.</p>
<button id="ds4RightClickSave" class="btn" onclick="saveDS4RightClick()" disabled>Save right-click option</button>
<p id="ds4RightClickStatus" class="subtle" role="status"></p>
</div><fieldset id="ds4GyroPanel" class="hidden" disabled style="border:1px solid var(--border);border-radius:12px;padding:16px;margin:16px 0">
<legend>DS4 gyro mouse (experimental)</legend>
<label><input id="ds4GyroEnabled" type="checkbox"> Enable DS4 gyro mouse</label>
<div class="form-group"><label for="ds4GyroSensitivity">Sensitivity (%)</label><input id="ds4GyroSensitivity" type="number" min="1" max="200" value="100"></div>
<div class="form-group"><label for="ds4GyroActivation">Move the pointer</label><select id="ds4GyroActivation"><option value="1">While touching the touchpad</option><option value="2">While holding L2</option><option value="0">Whenever gyro is enabled</option></select></div>
<label><input id="ds4GyroInvertX" type="checkbox"> Invert horizontal movement</label>
<label><input id="ds4GyroInvertY" type="checkbox"> Invert vertical movement</label>
<label><input id="ds4GyroFire" type="checkbox"> Use R2 for mouse left-click / fire</label>
<div class="form-group"><label for="ds4GyroPause">Hold to pause and reposition</label><select id="ds4GyroPause"></select></div>
<p class="subtle">Mouse output above must also be enabled. Touchpad movement remains available. To zero resting drift, hold the pause button with the controller still for at least half a second. The pause button is reserved while gyro is enabled; optional R2 fire replaces gamepad R2. Settings apply after restart.</p>
</fieldset><p id="touchMouseStatus" class="subtle" role="status"></p>
<button id="touchMouseSave" class="btn primary" onclick="saveTouchMouse()" disabled>Save mouse setting and restart</button>
<p class="subtle">This adapter-wide setting applies to supported controllers and is off by default. Leave Controller Tester before checking movement in a mouse-capable core. The tester captures input and suppresses USB output.</p></div></div>
<div id="lightbarPanel" class="tabpage hidden"><div class="surface">
<h2>DualShock 4 Light Bar</h2>
<p class="subtle">The default palette applies to the adapter. Controller colours apply to the selected DualShock 4.</p>
<fieldset id="lightbarDefaults" disabled style="border:0;padding:0;margin:0">
<div class="form-group"><label for="lightbarTheme">Colour theme</label><select id="lightbarTheme" onchange="lightbarThemeChanged()"><option value="2">Nintendo — P1 red, P2 green</option><option value="1">Sega — P1 blue, P2 yellow/orange</option><option value="0">Custom</option></select></div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:12px">
<label>P1 colour <input id="lightbarP1" type="color" value="#400000" oninput="lightbarColourChanged(0)"></label>
<label>P2 colour <input id="lightbarP2" type="color" value="#004000" oninput="lightbarColourChanged(1)"></label>
<label>P3 colour <input id="lightbarP3" type="color" value="#004000" oninput="lightbarColourChanged(2)"></label>
<label>P4 colour <input id="lightbarP4" type="color" value="#200020" oninput="lightbarColourChanged(3)"></label></div>
<p id="lightbarSlotsHelp" class="subtle">Themes set P1/P2 and retain your P3/P4 choices. Auto follows BlueBridge connection slots, not MiSTer player assignment. Each adapter currently supports two connected controllers.</p>
<button id="lightbarSavePalette" class="btn primary" onclick="saveLightbarPalette()">Save theme and colours</button>
</fieldset>
<fieldset id="lightbarController" class="hidden" disabled style="border:1px solid var(--border);border-radius:12px;padding:16px;margin:16px 0">
<legend id="lightbarControllerName">Controller colour</legend>
<div class="form-group"><label for="lightbarPlayer">Preset</label><select id="lightbarPlayer" onchange="lightbarControllerDirty=true"><option value="0">Auto — BlueBridge slot</option><option value="1">P1 colour</option><option value="2">P2 colour</option><option value="3">P3 colour</option><option value="4">P4 colour</option></select></div>
<label><input id="lightbarCustom" type="checkbox" onchange="lightbarControllerDirty=true;renderLightbar()"> Override with a custom colour</label>
<label>Custom colour <input id="lightbarCustomColour" type="color" value="#400000" oninput="lightbarControllerDirty=true"></label>
<p id="lightbarControllerStatus" class="subtle"></p>
<button id="lightbarSaveController" class="btn" onclick="saveLightbarController()">Save controller colour</button>
</fieldset>
<p id="lightbarStatus" class="subtle" role="status">Connect an adapter to read colours.</p>
<p class="subtle">Connected DS4 light bars update without a restart. Other controllers are unaffected. Rumble retains the selected colour.</p></div></div>
<div id="advanced" class="tabpage"><div class="surface"><h3>Profile</h3><div class="form-group"><label>Profile name</label><input id="profileName" type="text" maxlength="23"></div><div id="profileFeaturesHelp" class="notice">Profiles are output-independent. Mapping, analog, Turbo and macros stay with the profile when the global output changes.</div></div><div id="misterSettings" class="surface"><h3>MiSTer mapping</h3><p id="misterMappingHelp" class="subtle">This identity is only used in MiSTer mode and remains saved when another output is selected.</p><div class="form-group"><label>Mapping identity</label><select id="misterMapping"></select></div><div id="advancedGrid" class="status-grid"></div></div></div>
</div></section></main>
<main id="firmwarePage" class="page"><section class="panel"><div class="toolbar"><div><h2>Adapter</h2><div class="subtle">Firmware, adapter name and saved configuration.</div></div><button class="btn back" onclick="showPage('overview')">Back</button></div><div class="status-grid"><div class="stat"><span>Installed firmware</span><strong id="firmwareInstalled">-</strong></div><div class="stat"><span>Configuration schema</span><strong id="firmwareSchema">-</strong></div></div><div class="adapter-name"><div class="toolbar"><div><h3>Adapter name</h3><strong id="adapterName">MC BlueBridge adapter</strong><p id="adapterNameHelp" class="subtle"></p></div><div class="actions"><button id="adapterRenameBtn" class="btn" onclick="renameAdapter()">Rename</button><button id="adapterResetNameBtn" class="btn" onclick="renameAdapter(true)">Reset name</button></div></div></div></section><section class="panel"><h2>Online Update</h2><p id="githubVersion" class="subtle">Check GitHub for an available firmware update.</p><div class="actions"><button id="githubCheck" class="btn" onclick="checkFirmwareRelease()">Check for Updates</button><button id="githubDownload" class="btn primary" onclick="downloadFirmware()" disabled>Download &amp; Update</button></div></section><section class="panel"><div class="toolbar"><div><h2>Manual Update</h2><div class="subtle">Install MC BlueBridge firmware from a local UF2 file.</div></div></div><div class="firmware-update"><label for="firmwareFile">Choose UF2 File</label><input id="firmwareFile" type="file" accept=".uf2,application/octet-stream"><p id="manualFirmwarePreview" class="subtle">Choose a local UF2 file to inspect its version.</p><button id="firmwareUpdateBtn" class="btn primary" onclick="updateFirmware()">Install Selected Firmware</button></div></section><section class="panel"><h2>Update Options &amp; Status</h2><div class="form-group"><label for="firmwareConfig">Configuration after either update</label><select id="firmwareConfig"><option value="preserve">Preserve Configuration (recommended)</option><option value="reset">Reset Configuration</option></select></div><div id="firmwareUpdateStatus" class="subtle firmware-status">Preserve Configuration keeps BlueBridge controller records, profiles, mappings, macros and settings. Reset Configuration starts BlueBridge with default settings and clears paired controllers.</div></section><section class="panel"><div class="toolbar"><div><h2>Configuration</h2><div class="subtle">Back up, restore or reset the complete BlueBridge configuration.</div></div></div><div class="maintenance-actions"><button class="btn" onclick="exportConfig()">Export Configuration</button><button class="btn" onclick="document.getElementById('importFile').click()">Import Configuration</button><button class="btn danger" onclick="resetConfiguration()">Reset Configuration</button><input id="importFile" type="file" accept=".bbconfig,application/json" hidden></div></section><section class="panel diagnostics-panel"><details id="diagnosticsPanel" ontoggle="diagnosticsToggled()"><summary>Diagnostics <span id="diagnosticsBadge" class="subtle"></span></summary><p class="subtle">Capture connection history for troubleshooting. Extra polling runs only during capture. History stays in memory until a new capture or daemon restart.</p><div class="diagnostics-controls"><button id="diagnosticsStart" class="btn" onclick="setDiagnosticsCapture(true)">Start capture</button><button id="diagnosticsStop" class="btn" onclick="setDiagnosticsCapture(false)" disabled>Stop capture</button><button id="diagnosticsDownload" class="btn" onclick="downloadDiagnostics()">Download diagnostics</button></div><div id="diagnosticsState" class="subtle" role="status">Capture stopped</div><details class="diagnostics-details"><summary>Connection details</summary><pre id="diagnosticsDetails">No capture yet.</pre></details></details></section></main>
<main id="pairedPage" class="page"><section class="panel"><div class="toolbar"><div><h2>Paired Controllers</h2><div class="subtle">Manage paired controllers and their stored profiles, even while they are offline.</div></div><button class="btn back" onclick="showPage('overview')">Back</button></div><input id="controllerSearch" class="search" type="text" placeholder="Search paired controllers" oninput="renderPaired()"><div id="pairedCount" class="subtle" style="margin-top:9px"></div><div id="pairedList" class="paired-list"></div></section></main><main id="blockedPage" class="page"><section class="panel"><div class="toolbar"><div><h2>Blocked Devices</h2><div class="subtle">Blocked Bluetooth devices are rejected before they can pair, reconnect, or use a controller slot.</div></div><button class="btn back" onclick="showPage('overview')">Back</button></div><div id="blockedCount" class="subtle" style="margin-top:9px"></div><div id="blockedList" class="paired-list"></div></section></main>
<main id="testerPage" class="page"><section class="panel"><div class="toolbar"><div><h2>Controller Tester</h2><div id="testerName" class="subtle"></div><label for="testerView">View</label><select id="testerView" onchange="changeTesterView()"><option value="raw">Raw input</option><option value="output">Remapped output</option></select></div><button class="btn" onclick="closeTester()">Done</button></div><div class="tester-banner"><strong>Testing mode is active.</strong><div class="subtle">Controller input is captured by BlueBridge and is not sent to the current USB output.</div></div><div class="status-grid"><div class="stat"><span>Battery</span><strong id="testBattery">-</strong></div><div class="stat"><span>D-Pad</span><strong id="testDpad">Neutral</strong></div><div class="stat"><span>Left trigger</span><strong id="testLT">0</strong></div><div class="stat"><span>Right trigger</span><strong id="testRT">0</strong></div></div><div class="surface" style="margin-top:10px"><h3>Buttons</h3><div id="testerButtons" class="tester-buttons"></div></div><div class="analog-grid"><div class="analog"><span class="subtle">Left stick</span><strong id="testLeft">X 0 / Y 0</strong></div><div class="analog"><span class="subtle">Right stick</span><strong id="testRight">X 0 / Y 0</strong></div><div class="analog"><span class="subtle">Rumble</span><div style="display:flex;gap:7px;margin-top:6px"><select id="rumbleStrength"><option value="64">25%</option><option value="128" selected>50%</option><option value="192">75%</option><option value="255">100%</option></select><button id="rumbleBtn" class="btn small" onclick="testRumble()">Test Rumble</button></div><div id="rumbleStatus" class="subtle" style="margin-top:5px"></div></div></div></section></main>
<div id="captureModal" class="modal"><div class="modal-card"><h3 id="captureTitle">Waiting for controller input</h3><p class="subtle">Press the controller button you want to use. The captured press and release will not be sent to the USB output.</p><button class="btn" onclick="cancelCapture()">Cancel</button></div></div><div class="footer">MC BlueBridge is managed locally through Companion Remote.</div></div><script>
'use strict';
// Identity is independent of firmware version: Full and Lite share a base version.
const BlueBridgeAdapter = (() => {
  const liteExcluded = new Set(['multi_controller_mode', 'multi_controller_diagnostics',
    'controller_output_override', 'native_xinput_modes', 'turbo', 'macros', 'profile_tuning', 'output_selection']);
  function identity(device = {}) {
    const fields = String(device.firmware_id || '').split('|');
    if (Number(device.protocol) !== 2 || !fields[1]) return null;
    if (device.hardware === 'Pico W' && fields[0] === 'MCBLUEBRIDGE_LITE' && fields[2] === 'PICOW' &&
        (!device.edition || device.edition === 'lite'))
      return {edition:'lite', hardware:'Pico W', product:'MC BlueBridge Lite', label:'Pico W (Lite)'};
    if (device.hardware === 'Pico 2 W' && fields[0] === 'MCBLUEBRIDGE' && fields[2] === 'PICO2W' &&
        (!device.edition || device.edition === 'full'))
      return {edition:'full', hardware:'Pico 2 W', product:'MC BlueBridge', label:'Pico 2 W (Full)'};
    return null;
  }
  function isLite(device) { return identity(device)?.edition === 'lite'; }
  function supports(device = {}, feature) {
    if (isLite(device) && liteExcluded.has(feature)) return false;
    const caps = device.capabilities || {};
    if (Object.prototype.hasOwnProperty.call(caps, feature)) return caps[feature] === true;
    // Older Full firmware predates capability flags for these existing features.
    if (['turbo', 'macros', 'profile_tuning', 'output_selection'].includes(feature))
      return identity(device)?.edition === 'full';
    return false;
  }
  return Object.freeze({identity, isLite, supports});
})();

function isLiteAdapter(){return BlueBridgeAdapter.isLite(statusData)}
function adapterFeature(name){return BlueBridgeAdapter.supports(statusData,name)}
function renderAdapterIdentity(){
  const identity=statusData.detected&&BlueBridgeAdapter.identity(statusData),badge=$('adapterIdentity');
  badge.classList.toggle('hidden',!identity);
  badge.textContent=identity?identity.label:'';
  badge.title=identity?identity.product+' — '+identity.hardware:'';
}
function renderAdapterPresentation(){
  renderAdapterIdentity();
  const lite=isLiteAdapter();
  $('githubCheck').disabled=!statusData.detected||releaseCheckBusy||firmwareUpdating;
  $('githubDownload').disabled=!statusData.detected||!firmwareRelease?.update_available||releaseCheckBusy||firmwareUpdating;
  $('outputMode').classList.toggle('hidden',lite);
  $('fixedOutput').classList.toggle('hidden',!lite);
  $('profileFeaturesHelp').textContent=lite
    ? 'Profiles store button remappings for this controller.'
    : 'Profiles are output-independent. Mapping, analog, Turbo and macros stay with the profile when the global output changes.';
  $('misterMappingHelp').textContent=lite
    ? 'Choose whether this profile uses its own MiSTer mapping or shares one with another profile.'
    : 'This identity is only used in MiSTer mode and remains saved when another output is selected.';
  $('lightbarSlotsHelp').textContent=lite
    ? 'Themes set P1/P2 and retain your P3/P4 choices. Auto uses the first BlueBridge slot. Lite supports one connected controller.'
    : 'Themes set P1/P2 and retain your P3/P4 choices. Auto follows BlueBridge connection slots, not MiSTer player assignment. Each adapter currently supports two connected controllers.';
}

function renderAdapterName() {
  const supported=!!statusData.capabilities?.adapter_rename;
  $('adapterName').textContent=statusData.adapter_name||'MC BlueBridge adapter';
  $('adapterRenameBtn').disabled=!statusData.detected||!supported;
  $('adapterResetNameBtn').disabled=!statusData.detected||!supported||!statusData.adapter_custom_name;
  $('adapterNameHelp').textContent=supported?'The name is saved on this adapter. Changing it reconnects USB.':'Adapter naming requires newer BlueBridge firmware.';
}
async function renameAdapter(reset=false) {
  if(!statusData.capabilities?.adapter_rename)return;
  const name=reset?'':prompt('Adapter name (clear to restore MC BlueBridge adapter)',statusData.adapter_custom_name||'');
  if(name===null)return;
  const clean=name.trim();
  if(new TextEncoder().encode(clean).length>31||/[|\r\n]/.test(clean)){toast('Adapter name must be 31 bytes or fewer and contain no line breaks or |',true);return;}
  try{await post('/api/bluebridge/adapter/rename',{name:clean});await refresh();if(typeof discoverAdapters==='function')await discoverAdapters();renderAdapterName();toast(reset?'Adapter name reset':'Adapter name saved');}catch(e){toast(e.message,true);}
}
let selectedAdapterId='',adapterGeneration=0,adapterBusy=0,adapterActions=0,adapterSwitching=false,adapterDiscovery=null;
const adapterFetch=window.fetch.bind(window);
window.fetch=async(input,options={})=>{
  const url=new URL(typeof input==='string'?input:input.url,location.href);
  if(url.origin!==location.origin||!url.pathname.startsWith('/api/bluebridge/')||url.pathname==='/api/bluebridge/adapters')return adapterFetch(input,options);
  if(!selectedAdapterId)throw new Error('Select an MC BlueBridge adapter');
  const id=selectedAdapterId,generation=adapterGeneration;
  const headers=new Headers(options.headers||(typeof input!=='string'?input.headers:undefined));headers.set('X-BlueBridge-Adapter',id);
  adapterBusy++;if($('adapterSelector'))$('adapterSelector').disabled=true;
  try{const result=await adapterFetch(input,{...options,headers});if(generation!==adapterGeneration)throw new Error('Selected adapter changed');return result;}
  finally{adapterBusy--;$('adapterSelector').disabled=adapterBusy>0||adapterActions>0||adapterSwitching||firmwareUpdating;}
};
async function discoverAdapters() {
  if(adapterDiscovery)return adapterDiscovery;
  adapterDiscovery=(async()=>{
    const response=await adapterFetch('/api/bluebridge/adapters'),data=await response.json();
    if(!response.ok||data.ok===false)throw new Error(data.message||'Unable to discover adapters');
    const adapters=data.adapters||[],selector=$('adapterSelector');
    $('adapterSelection').classList.toggle('hidden',adapters.length<=1&&(!selectedAdapterId||!adapters.length||adapters.some(a=>a.id===selectedAdapterId)));
    if(!selectedAdapterId&&adapters.length)selectedAdapterId=adapters[0].id;
    const seen=new Map();for(const a of adapters)seen.set(a.name,(seen.get(a.name)||0)+1);
    selector.replaceChildren();
    if(selectedAdapterId&&!adapters.some(a=>a.id===selectedAdapterId))selector.append(new Option('Selected adapter disconnected',selectedAdapterId));
    for(const a of adapters){const duplicate=(seen.get(a.name)||0)>1;selector.append(new Option((a.name||'MC BlueBridge adapter')+(duplicate?' · '+a.id.slice(-6):''),a.id));}
    selector.value=selectedAdapterId;selector.disabled=adapterBusy>0||adapterActions>0||adapterSwitching||firmwareUpdating;
    return adapters;
  })();
  try{return await adapterDiscovery;}finally{adapterDiscovery=null;}
}
async function selectAdapter(id) {
  resetFirmwareRelease();
  if(adapterBusy||adapterActions||adapterSwitching||firmwareUpdating){$('adapterSelector').value=selectedAdapterId;return;}
  if(!id||id===selectedAdapterId)return;
  adapterSwitching=true;$('adapterSelector').disabled=true;
  try {
    captureRun++;if(testerTimer){clearInterval(testerTimer);testerTimer=null;}
    $('captureModal').classList.remove('show');
    if(selectedAdapterId){try{await post('/api/bluebridge/capture/stop');}catch(_) {}}
    selectedAdapterId=id;adapterGeneration++;
    statusData={};controllersData={controllers:[]};profilesData=null;profileData=null;currentController=-1;currentProfile=-1;offlineManagement=false;editorDirty=false;
    $('controllerManagement').classList.add('hidden');$('testerBtn').classList.add('hidden');$('disconnectBtn').classList.add('hidden');$('currentController').textContent='No controller connected';
    showPage('overview');setConnection(false);await refresh();
  }finally{adapterSwitching=false;$('adapterSelector').disabled=adapterBusy>0||adapterActions>0||firmwareUpdating;}
}

function resetMapping(){if(!profileData)return;profileData.map=Array.from({length:26},(_,i)=>i<16?i:22);renderMapping();renderMacros();toast('Default mapping restored. Save to apply.')}async function renameController(index,reset=false){if(!statusData.capabilities?.controller_rename)return;const c=controllerByIndex(index);if(!c)return;const name=reset?'':prompt('Controller name (clear to restore detected name)',c.custom_name||c.name);if(name===null)return;if(new TextEncoder().encode(name.trim()).length>31){toast('Controller name must be 31 bytes or fewer',true);return}try{await post('/api/bluebridge/controllers/rename',{index,name:name.trim()});await refresh();renderPaired();toast(reset?'Controller name reset':'Controller name saved')}catch(e){toast(e.message,true)}}function changeTesterView(){buildTesterButtons();applyTesterCapabilities();updateTester()}function testerOutput(){return $('testerView')?.value==='output'}
const $=id=>document.getElementById(id);let statusData={},controllersData={controllers:[]},blockedDevicesData={blocked_devices:[]},profilesData=null,profileData=null,currentController=-1,currentProfile=-1,captureRun=0,testerTimer=null,firmwareUpdating=false,offlineManagement=false,editorDirty=false,profileSaving=false;const sleep=ms=>new Promise(r=>setTimeout(r,ms));async function api(path,opt){const r=await fetch(path,opt);let j;try{j=await r.json()}catch(_){throw new Error(await r.text()||'Invalid response')};if(!r.ok||j.ok===false)throw new Error(j.message||'Request failed');return j}async function post(path,data={}){return api(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)})}function toast(t,bad=false){let e=document.querySelector('.toast');if(!e){e=document.createElement('div');e.className='notice toast';e.style.cssText='position:fixed;right:18px;bottom:18px;z-index:200;max-width:340px';document.body.append(e)}e.textContent=t;e.style.borderColor=bad?'var(--danger)':'var(--accent2)';clearTimeout(e._t);e._t=setTimeout(()=>e.remove(),2600)}function showPage(name){for(const p of document.querySelectorAll('.page'))p.classList.remove('active');$(name+'Page').classList.add('active')}function controllerByIndex(i){return (controllersData.controllers||[]).find(c=>Number(c.index)===Number(i))}function selectedController(){return controllerByIndex(currentController)}function isSelectedLive(){const c=selectedController();return !!(c&&c.connected)}function labels(){return profilesData&&profilesData.labels?profilesData.labels:Array.from({length:26},(_,i)=>'Button '+(i+1))}function label(i){return labels()[i]||('Button '+(i+1))}function outputLabels(){return labels().slice(0,16)}function capabilities(){return profilesData&&profilesData.capabilities?profilesData.capabilities:{buttons:67108863,dpad:true,left_stick:true,right_stick:true,left_trigger:true,right_trigger:true}}function sourceButtonMask(){let m=Number(capabilities().buttons??67108863);if(isSelectedLive()&&Number(statusData.button_capabilities||0))m&=Number(statusData.button_capabilities);return m}function physicalButtons(){const m=sourceButtonMask();return labels().map((n,i)=>({n,i})).filter(x=>!!(m&(1<<x.i)))}function batteryText(st=statusData){if(!st.battery_supported)return 'Unavailable';const pct=Number(st.battery_percent||0)+'%';if(Number(st.battery_state)===2)return pct+' • Charging';if(Number(st.battery_state)===3)return '100% • Full';return pct}function setConnection(ok){if(!ok){statusData.detected=false;syncPs3Option($('outputMode'),false);syncPs3Option($('controllerOutputOverride'),false);setDS4TabVisible('touchMouse',false);setDS4TabVisible('lightbar',false);} $('connection').classList.toggle('ok',ok);$('connection').querySelector('span').textContent=ok?'BlueBridge connected':'Not detected';renderAdapterIdentity();$('githubCheck').disabled=!ok||firmwareUpdating;$('githubDownload').disabled=!ok||!firmwareRelease?.update_available||firmwareUpdating}
async function refresh(){try{await discoverAdapters();if(!selectedAdapterId){statusData={};setConnection(false);renderAdapterName();return;}statusData=(await api('/api/bluebridge/status')).status||{};setConnection(!!statusData.detected);renderAdapterName();if(!statusData.detected)return;controllersData=(await api('/api/bluebridge/controllers')).controllers||{controllers:[]};try{blockedDevicesData=(await api('/api/bluebridge/blocked-devices')).blocked_devices||{blocked_devices:[]}}catch(_){blockedDevicesData={blocked_devices:[]}};if(currentController<0||!controllerByIndex(currentController))currentController=Number(controllersData.active??controllersData.connected_index??0);await loadProfiles(false);renderAll()}catch(e){if(e.message==='Selected adapter changed')return;setConnection(false);toast(e.message,true)}}
async function loadProfiles(force=true){try{profilesData=(await api('/api/bluebridge/profiles')).profiles||null;if(profilesData){currentController=Number(profilesData.controller_index);if(currentProfile<0||!(profilesData.profiles||[]).some(p=>Number(p.index)===currentProfile))currentProfile=Number(profilesData.active||0);if(force||!profileData||Number(profileData.index)!==currentProfile)profileData=(await api('/api/bluebridge/profile?index='+currentProfile)).profile||null}}catch(e){profilesData=null;profileData=null}}
function renderControllerMode(){
  const supported=adapterFeature('multi_controller_mode')&&typeof statusData.multi_controller==='boolean',multi=!!statusData.multi_controller;
  $('controllerModePanel').classList.toggle('hidden',!supported);
  $('controllerMode').value=(statusData.multi_controller_enabled??multi)?'1':'0';
  $('multiControllerSelection').classList.toggle('hidden',!supported||!multi);
  const sel=$('liveController');sel.innerHTML='';
  for(const c of controllersData.controllers||[])if(c.connected)sel.append(new Option(c.name,c.index));
  sel.value=String(currentController);sel.disabled=!sel.options.length;
  $('outputMode').disabled=!isLiteAdapter()&&multi&&!statusData.capabilities?.controller_output_override;
  $('misterSettings').classList.toggle('hidden',multi||Number(statusData.output_mode)!==1);
  $('pairBtn').classList.remove('hidden');
  $('pairBtn').disabled=!statusData.pairing&&(controllersData.controllers||[]).filter(c=>c.connected).length>=Number(statusData.max_connected||1);
  $('pairBtn').textContent=statusData.pairing?'Stop Pairing':'Start Pairing';
}
async function controllerModeChanged(){const enabled=$('controllerMode').value==='1';if(!confirm('Change controller mode? The adapter will restart and connected controllers will disconnect. Saved profiles are preserved.')){$('controllerMode').value=(statusData.multi_controller_enabled??statusData.multi_controller)?'1':'0';return;}try{await post('/api/bluebridge/mode',{multi_controller:enabled});profileData=null;currentProfile=-1;editorDirty=false;toast('Adapter restarting');setTimeout(refresh,2000);}catch(e){$('controllerMode').value=(statusData.multi_controller_enabled??statusData.multi_controller)?'1':'0';toast(e.message,true);}}
async function selectLiveController(value){if(profileSaving)return;try{await post('/api/bluebridge/controllers/select',{index:Number(value)});currentController=Number(value);currentProfile=-1;profileData=null;editorDirty=false;offlineManagement=false;await refresh();}catch(e){toast(e.message,true);}}
function renderAll(){renderDualSenseAvailability();renderOutputOverride();renderControllerModel();renderDS4RightClick();renderDS4Settings();renderControllerCard();renderFirmware();renderProfiles();renderPaired();renderBlocked();if(profileData&&!editorDirty&&!profileSaving)renderEditor();renderControllerMode();renderControllerTabs();renderAdapterPresentation()}
function openFirmware(){showPage('firmware');renderFirmware()}function renderFirmware(){if($('firmwareInstalled'))$('firmwareInstalled').textContent=statusData.firmware?'v'+statusData.firmware:'-';if($('firmwareSchema'))$('firmwareSchema').textContent=statusData.config_schema??'-'}
const outputNames={1:'MiSTer',2:'X-Input (BlueBridge)',3:'Generic HID',4:'Nintendo Switch',5:'Xbox 360',6:'DualSense',7:'X-Input (X360)',8:'PS3 (DualShock 3)'};
const ps3ManagementWarning='PS3 (DualShock 3) output disables USB management and uses a single controller. Configure and pair the adapter before switching. Hold BOOTSEL for 5 seconds to disconnect all controllers and return to MiSTer mode. Saved output overrides are preserved and apply again when the controller reconnects. Continue?';
const managementWarning='On some devices, this mode may lose the USB serial connection, so BlueBridge management will be unavailable. Hold BOOTSEL for 5 seconds to disconnect all controllers and return to MiSTer mode. Saved output overrides are preserved and apply again when the controller reconnects. Continue?';
let controllerModelTarget='',controllerModelSaved=0,controllerModelSaving=false;
function renderControllerModel(){
  const c=selectedController(),available=adapterFeature('controller_model_override')&&c?.model_override_available===true;
  $('controllerModelPanel').classList.toggle('hidden',!available);
  if(!available){controllerModelTarget='';return;}
  const target=JSON.stringify([selectedAdapterId,c.index,c.id]),saved=Number(c.model_override||0),select=$('controllerModel');
  select.options[0].textContent='Automatic ('+(Number(c.automatic_kind)===32?'Xbox Controller':'Generic Gamepad')+')';
  if(target!==controllerModelTarget||Number(select.value)===controllerModelSaved)select.value=String(saved);
  controllerModelTarget=target;controllerModelSaved=saved;
  select.disabled=controllerModelSaving;$('controllerModelSave').disabled=controllerModelSaving;
}
async function saveControllerModel(){
  const c=selectedController();if(!c||controllerModelSaving||c.model_override_available!==true||!adapterFeature('controller_model_override'))return;
  const target=JSON.stringify([selectedAdapterId,c.index,c.id]);if(target!==controllerModelTarget)return;
  const model=Number($('controllerModel').value);
  controllerModelSaving=true;renderControllerModel();
  try{const result=await post('/api/bluebridge/controllers/model',{index:c.index,id:c.id,model});
    if(target!==controllerModelTarget)return;c.model_override=model;controllerModelSaved=model;
    toast(result.settings?.disconnect_requested?'Controller model saved. Disconnecting controller; turn it back on to apply the layout.':'Controller model saved. It will apply on the next controller connection.');
  }catch(e){toast(e.message,true);}finally{controllerModelSaving=false;renderControllerModel();}
}
let outputOverrideTarget='',outputOverrideSaved=0,outputOverrideSaving=false;
function renderOutputOverride(){
  const c=selectedController(),supported=adapterFeature('controller_output_override');
  $('outputOverridePanel').classList.toggle('hidden',!supported||!c);
  if(!supported||!c){outputOverrideTarget='';syncPs3Option($('controllerOutputOverride'),false);return;}
  const target=JSON.stringify([selectedAdapterId,c.index,c.id]),saved=Number(c.output_override||0),select=$('controllerOutputOverride');
  if(!select.options.length){select.append(new Option('Default (adapter output)',0));for(const group of $('outputMode').querySelectorAll('optgroup'))select.append(group.cloneNode(true));}
  syncPs3Option(select,ps3OutputAvailable());
  if(target!==outputOverrideTarget||Number(select.value)===outputOverrideSaved)select.value=String(saved);
  outputOverrideTarget=target;outputOverrideSaved=saved;
  for(const option of select.options){const mode=Number(option.value);if(!mode)continue;const source=$('outputMode').querySelector('option[value="'+mode+'"]');if(source){option.disabled=source.disabled;option.textContent=source.textContent;}}
  select.disabled=outputOverrideSaving;$('controllerOutputSave').disabled=outputOverrideSaving;
}
async function saveControllerOutput(){
  const c=selectedController();if(!c||outputOverrideSaving||!statusData.capabilities?.controller_output_override)return;
  const target=JSON.stringify([selectedAdapterId,c.index,c.id]);if(target!==outputOverrideTarget)return;
  const value=$('controllerOutputOverride').value;if(value==='')return;
  const mode=Number(value);
  if(mode===8&&!ps3OutputAvailable())return;
  if([5,7,8].includes(mode)&&!confirm('This override applies on the next controller connection. '+(mode===8?ps3ManagementWarning:managementWarning)))return;
  outputOverrideSaving=true;renderOutputOverride();
  try{await post('/api/bluebridge/controllers/output',{index:c.index,id:c.id,mode});
    if(target!==outputOverrideTarget)return;c.output_override=mode;outputOverrideSaved=mode;
    toast('Output override saved. It applies when the controller reconnects.');
  }catch(e){toast(e.message,true);}finally{outputOverrideSaving=false;renderOutputOverride();}
}
function supportsDualSense(firmware) {
  const version = /^v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.exec(String(firmware ?? '').trim());
  if (!version) return false;
  const [, major, minor, patch, prerelease] = version;
  return Number(major) > 1 || (Number(major) === 1 &&
    (Number(minor) > 1 || (Number(minor) === 1 && (Number(patch) > 0 || !prerelease))));
}
function ps3OutputAvailable() {
  if(!statusData.detected||isLiteAdapter()||!adapterFeature('output_selection'))return false;
  const text=String(statusData.firmware??'').trim().replace(/\s+(alpha|beta|rc)[.-]?(\d+)$/i,'-$1.$2');
  const version=/^v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.exec(text);
  if(!version)return false;
  const [,major,minor,patch,prerelease]=version;
  return Number(major)>2||(Number(major)===2&&(Number(minor)>3||
    (Number(minor)===3&&(Number(patch)>0||!prerelease))));
}
function syncPs3Option(select,available) {
  const option=select.querySelector('option[value="8"]');
  if(available&&!option){
    const group=select.querySelector('optgroup[label="Console"]');
    if(group)group.append(new Option(outputNames[8],8));
  }else if(!available&&option){
    const selected=select.value==='8';option.remove();if(selected)select.value='';
  }
}
function selectedOutputValue(){
  const value=String(Number(statusData.output_mode)||1);
  return $('outputMode').querySelector('option[value="'+value+'"]')?value:'1';
}
function renderDualSenseAvailability() {
  const lite=isLiteAdapter(),select=$('outputMode');
  syncPs3Option(select,ps3OutputAvailable());
  select.classList.toggle('hidden',lite);
  $('fixedOutput').classList.toggle('hidden',!lite);
  for(const option of select.options){
    option.hidden=lite&&Number(option.value)!==1;
    if(lite)option.disabled=false;
  }
  for(const group of select.querySelectorAll('optgroup'))
    group.hidden=lite&&![...group.children].some(option=>!option.hidden);
  if(lite){select.value='1';select.disabled=false;return;}
  const option = select.querySelector('option[value="6"]');
  option.disabled = !supportsDualSense(statusData.firmware);
  option.textContent = 'DualSense' + (option.disabled ? ' (requires firmware v1.1.0+)' : '');
  const native=select.querySelector('option[value="7"]');
  native.disabled=!statusData.capabilities?.native_xinput_modes;
  native.textContent=outputNames[7]+(native.disabled?' (requires firmware v2.0.0+)':'');
}
function renderControllerCard(){renderDualSenseAvailability();const connected=controllerByIndex(controllersData.connected_index),managed=offlineManagement?selectedController():null;$('controllerCard').classList.remove('hidden');$('controllerManagement').classList.toggle('hidden',!(connected||managed));$('currentController').textContent=connected?connected.name:'No controller connected';$('currentState').textContent=connected?'Connected and ready for profile management':'Turn on a paired controller normally, or start pairing to add one.';$('disconnectBtn').classList.toggle('hidden',!connected);$('testerBtn').classList.toggle('hidden',!connected);$('pairBtn').classList.toggle('hidden',!!connected);$('firmware').textContent=statusData.firmware||'-';$('bluetooth').textContent=statusData.pairing?'Pairing':(statusData.bt_ready?(connected?'Connected':'Ready'):'Not ready');$('usbReady').textContent=statusData.usb_ready?'Ready':'Not ready';$('battery').textContent=connected?batteryText():'-';$('outputMode').value=selectedOutputValue();$('activeProfile').textContent=connected?statusData.profile||'-':'-';$('pairBtn').textContent=statusData.pairing?'Stop Pairing':'Start Pairing';$('pairBtn').disabled=!statusData.pairing&&controllersData.controllers.filter(c=>c.connected).length>=Number(statusData.max_connected||1);$('pairBtn').onclick=()=>pair(!statusData.pairing)}
function renderProfiles(){const c=selectedController();$('closeControllerBtn').classList.toggle('hidden',!(offlineManagement&&c&&!c.connected));$('manageTitle').textContent=c?c.name+' Profiles':'Profiles';$('manageState').textContent=c?(c.connected?'Connected controller':'Paired • Offline — stored settings remain editable'):'Select a paired controller to manage its profiles.';$('profilePills').innerHTML='';for(const p of (profilesData&&profilesData.profiles)||[]){const b=document.createElement('button');b.className='profile-pill'+(Number(p.index)===currentProfile?' active':'');b.textContent=p.name;b.onclick=async()=>{if(profileSaving)return;editorDirty=false;currentProfile=Number(p.index);profileData=(await api('/api/bluebridge/profile?index='+currentProfile)).profile;renderAll()};$('profilePills').append(b)}$('newProfileRow').classList.toggle('hidden',!c);$('editor').classList.toggle('hidden',!profileData)}
function targetOptions(sel,value){
  sel.innerHTML='';
  const group=document.createElement('optgroup');group.label='Controller buttons';
  outputLabels().forEach((n,i)=>group.append(new Option(n,i)));sel.append(group);
  if(adapterFeature('macros')&&!statusData.multi_controller){
    const mg=document.createElement('optgroup');mg.label='Macros';
    for(let i=0;i<4;i++){const m=profileData.macros?.[i]||{};mg.append(new Option((m.name||'Unnamed macro')+(m.enabled?'':' (disabled)'),16+i));}
    sel.append(mg);
  }
  const sg=document.createElement('optgroup');sg.label='Special';
  if(adapterFeature('turbo')&&!statusData.multi_controller)
    sg.append(new Option('Turbo control',Number(profileData.turbo_control_mode)===2?21:20));
  sg.append(new Option('Disabled',22));sel.append(sg);
  if(statusData.multi_controller&&!isLiteAdapter()&&Number(value)>=16&&Number(value)<=21)
    sg.append(new Option('Saved special mapping (inactive in multi mode)',value));
  sel.value=String(value);
  if(!sel.value)sel.value='22';
}function buttonSelect(sel,value,allowNone=false){sel.innerHTML='';if(allowNone)sel.append(new Option('Not assigned',255));physicalButtons().forEach(({n,i})=>sel.append(new Option(n,i)));sel.value=String(value)}
function renderEditor(){$('crumb').textContent=(selectedController()?.name||'Controller')+' > '+profileData.name;$('profileTitle').textContent=profileData.name;$('activateBtn').classList.toggle('hidden',!isSelectedLive());$('deleteBtn').disabled=currentProfile===0;for(const e of document.querySelectorAll('.live-only'))e.classList.toggle('hidden',!isSelectedLive());renderMapping();renderAnalog();renderTurbo();renderMacros();renderAdvanced()}
function renderMapping(){const g=$('mapGrid');g.innerHTML='';physicalButtons().forEach(({n,i})=>{const row=document.createElement('div');row.className='map-item';row.dataset.input=i;const l=document.createElement('strong');l.textContent=n;const sel=document.createElement('select');sel.dataset.input=i;targetOptions(sel,profileData.map[i]);sel.onchange=()=>{profileData.map[i]=Number(sel.value);renderMacros()};const listen=document.createElement('button');listen.className='btn small listen live-only';listen.textContent='Press button';listen.onclick=()=>captureMappingDestination(i);if(!isSelectedLive())listen.classList.add('hidden');row.append(l,sel,listen);g.append(row)});$('sourceListen').classList.toggle('hidden',!isSelectedLive())}
function renderAnalog(){if(!adapterFeature('profile_tuning'))return;$('dzL').value=profileData.deadzone_left;$('dzR').value=profileData.deadzone_right;$('dzT').value=profileData.trigger_deadzone;const caps=capabilities();const inv=$('invertRows');inv.innerHTML='';[['Invert left stick X','invert_x','left_stick'],['Invert left stick Y','invert_y','left_stick'],['Invert right stick X','invert_rx','right_stick'],['Invert right stick Y','invert_ry','right_stick']].filter(x=>caps[x[2]]).forEach(([name,key])=>{const r=document.createElement('div');r.className='switch-row';r.innerHTML='<div><strong>'+name+'</strong></div><label class="switch"><input type="checkbox" '+(profileData[key]?'checked':'')+'><span class="slider"></span></label>';r.querySelector('input').onchange=e=>profileData[key]=e.target.checked;inv.append(r)})}
function makeChecks(root,mask,onchange){root.innerHTML='';physicalButtons().forEach(({n,i})=>{const l=document.createElement('label');l.className='check';const cb=document.createElement('input');cb.type='checkbox';cb.checked=!!(mask&(1<<i));cb.onchange=()=>onchange(i,cb.checked);l.append(cb,document.createTextNode(n));root.append(l)})}function makeOutputChecks(root,mask,onchange){root.innerHTML='';outputLabels().forEach((n,i)=>{const l=document.createElement('label');l.className='check';const cb=document.createElement('input');cb.type='checkbox';cb.checked=!!(mask&(1<<i));cb.onchange=()=>onchange(i,cb.checked);l.append(cb,document.createTextNode(n));root.append(l)})}
function renderTurbo(){if(!adapterFeature('turbo'))return;$('turboEnabled').checked=!!profileData.turbo_enabled;$('turboMode').value=String(profileData.turbo_control_mode||0);buttonSelect($('turboModifier'),profileData.turbo_modifier??8);buttonSelect($('turboControl'),profileData.turbo_control_button??13);$('turboRate').value=profileData.turbo_rate_hz||12;makeOutputChecks($('turboButtons'),Number(profileData.turbo_mask||0),(i,on)=>{if(on)profileData.turbo_mask|=(1<<i);else profileData.turbo_mask&=~(1<<i)});renderTurboHelp()}function renderTurboHelp(){const mode=Number($('turboMode').value);$('turboShortcut').classList.toggle('hidden',mode!==0);$('turboDedicated').classList.toggle('hidden',mode===0);if(mode===0){const mod=label(Number($('turboModifier').value));$('shortcutHelp').textContent=mod+' + a controller button toggles Turbo for that button. The shortcut itself is consumed and is not sent to the output.'}}
function macroAssignment(m){const target=16+m;for(let i=0;i<(profileData.map||[]).length;i++)if(Number(profileData.map[i])===target)return i;return 255}function renderMacros(){const root=$('macroList');root.innerHTML='';if(!adapterFeature('macros'))return;for(let m=0;m<4;m++){const data=profileData.macros[m]||{enabled:false,name:'',output_mask:0};const card=document.createElement('div');card.className='macro-card';card.innerHTML='<div class="macro-head"><input class="macro-name" type="text" maxlength="15" placeholder="Macro name"><label class="switch"><input class="macro-enable" type="checkbox"><span class="slider"></span></label></div><div class="macro-grid"><div class="form-group"><label>Assigned controller button</label><div class="capture-select"><select class="macro-assign"></select><button class="btn small macro-listen live-only">Press button</button></div></div><div class="form-group"><label>Status</label><div class="notice macro-status" style="margin:0"></div></div></div><div class="macro-output"><label class="subtle">Buttons sent by this macro</label><div class="button-checks macro-checks"></div></div>';const name=card.querySelector('.macro-name'),en=card.querySelector('.macro-enable'),assign=card.querySelector('.macro-assign'),listen=card.querySelector('.macro-listen');name.value=data.name||'';en.checked=!!data.enabled;buttonSelect(assign,macroAssignment(m),true);if(!isSelectedLive())listen.classList.add('hidden');name.oninput=()=>data.name=name.value;en.onchange=()=>{data.enabled=en.checked;renderMapping()};assign.onchange=()=>setMacroAssignment(m,Number(assign.value));listen.onclick=()=>captureButton('Assign '+(name.value||'macro'),i=>setMacroAssignment(m,i));card.querySelector('.macro-status').textContent=macroAssignment(m)===255?'Not assigned':('Activated by '+label(macroAssignment(m)));makeOutputChecks(card.querySelector('.macro-checks'),Number(data.output_mask||0),(i,on)=>{if(on)data.output_mask|=(1<<i);else data.output_mask&=~(1<<i)});root.append(card)}}function setMacroAssignment(m,input){for(let i=0;i<profileData.map.length;i++)if(Number(profileData.map[i])===16+m)profileData.map[i]=i<16?i:22;if(input!==255)profileData.map[input]=16+m;renderMapping();renderMacros()}
function renderAdvanced(){$('profileName').value=profileData.name||'';$('outputMode').value=selectedOutputValue();const misterMode=Number($('outputMode').value)===1;$('misterSettings').classList.toggle('hidden',!misterMode);const sel=$('misterMapping');sel.innerHTML='';sel.append(new Option('Separate MiSTer mapping','separate'));for(const p of profilesData.profiles||[])if(Number(p.index)!==currentProfile)sel.append(new Option('Share MiSTer mapping with '+p.name,'share:'+p.index));sel.value=profileData.mapping_mode==='shared'?'share:'+profileData.shared_with:'separate';const items=[['Controller',selectedController()?.name||'-'],['Native VID','0x'+Number(selectedController()?.native_vid||0).toString(16).padStart(4,'0').toUpperCase()],['Native PID','0x'+Number(selectedController()?.native_pid||0).toString(16).padStart(4,'0').toUpperCase()]];if(misterMode)items.push(['MiSTer virtual PID','0x'+Number(profileData.mister_identity||0).toString(16).padStart(4,'0').toUpperCase()]);const g=$('advancedGrid');g.innerHTML='';items.forEach(([a,b])=>{const d=document.createElement('div');d.className='stat';d.innerHTML='<span>'+a+'</span><strong>'+b+'</strong>';g.append(d)})}async function outputChanged(){const mode=Number($('outputMode').value);const previous=Number(statusData.output_mode)||1;if(mode===previous)return;if(mode===6&&!supportsDualSense(statusData.firmware)){$('outputMode').value=String(previous);toast('DualSense requires BlueBridge firmware v1.1.0 or later.',true);return}if(mode===6&&!confirm('DualSense presents your paired controller as a wired DualSense for compatible computer games and apps. PS5 console support is unavailable. Continue?')){$('outputMode').value=String(previous);return}if(mode===8&&!ps3OutputAvailable()){$('outputMode').value=selectedOutputValue();toast('PS3 (DualShock 3) requires BlueBridge Full firmware v2.3.0 or later.',true);return}if([5,7,8].includes(mode)&&!confirm(mode===8?ps3ManagementWarning:managementWarning)){$('outputMode').value=String(previous);return}try{await post('/api/bluebridge/output',{mode});statusData.output_mode=mode;statusData.output=outputNames[mode];if(profileData)renderAdvanced();toast(mode===8?'PS3 output selected. USB management is unavailable; hold BOOTSEL for 5 seconds to return to MiSTer.':[5,7].includes(mode)?'Output changed. USB management may disconnect; hold BOOTSEL for 5 seconds to recover.':'Output changed')}catch(e){$('outputMode').value=selectedOutputValue();toast(e.message,true)}}
function collectProfileDraft(){
  const draft=JSON.parse(JSON.stringify(profileData));
  draft.name=$('profileName').value.trim()||draft.name;
  for(const sel of $('mapGrid').querySelectorAll('select[data-input]'))draft.map[Number(sel.dataset.input)]=Number(sel.value);
  if(adapterFeature('profile_tuning'))
    for(const [id,key] of [['dzL','deadzone_left'],['dzR','deadzone_right'],['dzT','trigger_deadzone']])draft[key]=Number($(id).value);
  if(adapterFeature('turbo')){
    for(const [id,key] of [['turboRate','turbo_rate_hz'],['turboMode','turbo_control_mode'],['turboControl','turbo_control_button'],['turboModifier','turbo_modifier']])draft[key]=Number($(id).value);
    draft.turbo_enabled=$('turboEnabled').checked;
  }
  return draft;
}
$('editor').addEventListener('input',()=>{editorDirty=true});$('editor').addEventListener('change',()=>{editorDirty=true});
async function saveProfile(){if(profileSaving)return;const idx=currentProfile;const draft=collectProfileDraft();const mv=$('misterMapping').value;const oldName=profileData.name;profileSaving=true;const controls=Array.from($('editor').querySelectorAll('input,select,button')).map(e=>[e,e.disabled]);for(const [e] of controls)e.disabled=true;try{const newName=draft.name;if(newName&&newName!==oldName){await post('/api/bluebridge/profiles/rename',{index:idx,name:newName});draft.name=newName}for(let i=0;i<draft.map.length;i++)await post('/api/bluebridge/profile/map',{profile:idx,input:i,output:Number(draft.map[i])});if(adapterFeature('profile_tuning'))await post('/api/bluebridge/profile/tuning',{profile:idx,invert_x:!!draft.invert_x,invert_y:!!draft.invert_y,invert_rx:!!draft.invert_rx,invert_ry:!!draft.invert_ry,deadzone_left:draft.deadzone_left,deadzone_right:draft.deadzone_right,trigger_deadzone:draft.trigger_deadzone,turbo_enabled:draft.turbo_enabled,turbo_control_mode:draft.turbo_control_mode,turbo_control_button:draft.turbo_control_button,turbo_rate_hz:draft.turbo_rate_hz,turbo_mask:Number(draft.turbo_mask||0),turbo_modifier:draft.turbo_modifier});if(adapterFeature('macros')&&!statusData.multi_controller)for(let m=0;m<4;m++){const d=draft.macros[m];await post('/api/bluebridge/profile/macro',{profile:idx,macro:m,enabled:!!d.enabled,name:d.name||'',output_mask:Number(d.output_mask||0)})}if(!statusData.multi_controller&&mv==='separate')await post('/api/bluebridge/profile/mister-mapping',{profile:idx,mode:'separate'});else if(!statusData.multi_controller)await post('/api/bluebridge/profile/mister-mapping',{profile:idx,mode:'share',target:Number(mv.split(':')[1])});profileData=(await api('/api/bluebridge/profile?index='+idx)).profile;editorDirty=false;toast('Profile saved')}catch(e){editorDirty=true;toast(e.message,true)}finally{profileSaving=false;for(const [e,disabled] of controls)e.disabled=disabled;renderAll()}}
async function captureButton(title,onButton){if(!isSelectedLive()){toast('Controller must be connected to listen for input',true);return}const token=++captureRun;$('captureTitle').textContent=title;$('captureModal').classList.add('show');try{await post('/api/bluebridge/capture/start',{mode:'ONCE'});const end=Date.now()+10000;while(token===captureRun&&Date.now()<end){const raw=(await api('/api/bluebridge/capture/status')).capture||{};const c=testerOutput()&&raw.output?{...raw,...raw.output,dpad:[0,1,9,8,10,2,6,4,5][Number(raw.output.hat)||0]||0}:raw;if(c.ready){const i=Number(c.button);await post('/api/bluebridge/capture/stop');$('captureModal').classList.remove('show');captureRun++;onButton(i);return}await sleep(80)}if(token===captureRun){await post('/api/bluebridge/capture/stop');$('captureModal').classList.remove('show');captureRun++;toast('No controller button detected',true)}}catch(e){$('captureModal').classList.remove('show');captureRun++;toast(e.message,true)}}async function cancelCapture(){captureRun++;$('captureModal').classList.remove('show');try{await post('/api/bluebridge/capture/stop')}catch(_){}}function captureMappingSource(){captureButton('Choose the physical button to remap',i=>{const row=document.querySelector('.map-item[data-input="'+i+'"]');if(row){document.querySelectorAll('.map-item').forEach(r=>r.classList.remove('hit'));row.classList.add('hit');row.scrollIntoView({behavior:'smooth',block:'center'});row.querySelector('select').focus()}})}function captureMappingDestination(i){captureButton('Choose output for '+label(i),b=>{if(b>=16){toast('That control is an extended input and cannot be used as a direct output',true);return}profileData.map[i]=b;renderMapping();toast(label(i)+' → '+label(b))})}function captureSelect(id,title){captureButton(title,i=>{$(id).value=i;if(id==='turboModifier')renderTurboHelp();toast(label(i)+' selected')})}
async function pair(start){if(start&&statusData.pairing)start=false;try{await post('/api/bluebridge/pair',{start});toast(start?'Pairing started':'Pairing stopped');setTimeout(refresh,250)}catch(e){toast(e.message,true)}}async function disconnectController(){if(!confirm('Disconnect this controller? Pairing and profiles will be preserved.'))return;try{await post('/api/bluebridge/controllers/disconnect');offlineManagement=false;$('controllerManagement').classList.add('hidden');$('testerBtn').classList.add('hidden');$('disconnectBtn').classList.add('hidden');$('currentController').textContent='No controller connected';$('currentState').textContent='Turn on a paired controller normally, or start pairing to add one.';toast('Controller disconnected');setTimeout(refresh,450)}catch(e){toast(e.message,true)}}async function createProfile(){const name=$('newProfile').value.trim();if(!name)return;try{await post('/api/bluebridge/profiles/create',{name});$('newProfile').value='';profileData=null;await refresh()}catch(e){toast(e.message,true)}}async function activateCurrent(){try{await post('/api/bluebridge/profiles/select',{index:currentProfile});toast('Profile activated');setTimeout(refresh,300)}catch(e){toast(e.message,true)}}async function duplicateCurrent(){const name=prompt('Name for duplicated profile',(profileData?.name||'Profile')+' Copy');if(!name)return;try{await post('/api/bluebridge/profiles/duplicate',{index:currentProfile,name});profileData=null;await refresh()}catch(e){toast(e.message,true)}}async function deleteCurrent(){if(currentProfile===0||!confirm('Delete this profile?'))return;try{await post('/api/bluebridge/profiles/delete',{index:currentProfile});currentProfile=0;profileData=null;await refresh()}catch(e){toast(e.message,true)}}
async function closeManagedController(){if(profileSaving)return;editorDirty=false;if(!offlineManagement||isSelectedLive())return;try{controllersData=(await api('/api/bluebridge/controllers')).controllers||{controllers:[]};if(isSelectedLive()){renderAll();return}offlineManagement=false;currentController=-1;currentProfile=-1;profilesData=null;profileData=null;$('controllerManagement').classList.add('hidden');const connected=controllerByIndex(controllersData.connected_index);if(connected){await post('/api/bluebridge/controllers/select',{index:connected.index});currentController=Number(connected.index)}await refresh()}catch(e){toast(e.message,true)}}
function openPaired(){showPage('paired');renderPaired()}function openBlocked(){if(!statusData.capabilities?.device_blacklist){toast('Blocked device management requires newer BlueBridge firmware',true);return}showPage('blocked');renderBlocked()}function renderPaired(){const root=$('pairedList');if(!root)return;root.innerHTML='';const q=($('controllerSearch')?.value||'').toLowerCase();const list=(controllersData.controllers||[]).filter(c=>!q||String(c.name).toLowerCase().includes(q)||String(c.bluetooth_id||'').toLowerCase().includes(q));$('pairedCount').textContent=list.length+' paired controller'+(list.length===1?'':'s');for(const c of list){const r=document.createElement('div');r.className='paired-row'+(c.connected?' connected':'');r.innerHTML='<div><h3></h3><div class="subtle"></div></div><div class="actions"><button class="btn small manage">Manage</button><button class="btn small rename">Rename</button><button class="btn small reset-name">Reset name</button><button class="btn small danger block">Block</button><button class="btn small danger forget">Forget</button></div>';r.querySelector('h3').textContent=c.name;r.querySelector('.subtle').textContent=(c.connected?'Connected':'Offline')+' • '+c.profiles+' profile'+(c.profiles===1?'':'s')+' • Bluetooth ID: '+(c.bluetooth_id||'-');r.querySelector('.manage').onclick=()=>manageController(c.index);const rename=r.querySelector('.rename'),reset=r.querySelector('.reset-name'),block=r.querySelector('.block');rename.disabled=!statusData.capabilities?.controller_rename;rename.title=rename.disabled?'Update firmware to rename controllers':'';reset.disabled=rename.disabled||!c.custom_name;reset.title=rename.title;block.disabled=!statusData.capabilities?.device_blacklist||!c.bluetooth_id;block.onclick=()=>blockController(c);r.querySelector('.forget').onclick=()=>forgetController(c.index,c.name);root.append(r)}}function renderBlocked(){const root=$('blockedList');if(!root)return;root.innerHTML='';const list=(blockedDevicesData&&blockedDevicesData.blocked_devices)||[];$('blockedCount').textContent=list.length+' blocked device'+(list.length===1?'':'s');if(!list.length){const empty=document.createElement('div');empty.className='subtle';empty.textContent='No Bluetooth devices are blocked.';root.append(empty);return}for(const d of list){const r=document.createElement('div');r.className='paired-row';r.innerHTML='<div><h3></h3><div class="subtle"></div></div><div class="actions"><button class="btn small">Unblock</button></div>';r.querySelector('h3').textContent=d.name||'Bluetooth Device';r.querySelector('.subtle').textContent='Bluetooth ID: '+(d.id||'-');r.querySelector('button').onclick=()=>unblockDevice(d);root.append(r)}}async function blockController(c){if(!confirm('Block '+c.name+'?\n\nThe controller will be forgotten and this Bluetooth ID will remain blocked until you explicitly unblock it.'))return;try{await post('/api/bluebridge/blocked-devices/block',{id:c.bluetooth_id,name:c.name});if(currentController===Number(c.index)){currentController=-1;profileData=null}await refresh();renderPaired();renderBlocked();toast('Device blocked')}catch(e){toast(e.message,true)}}async function unblockDevice(d){if(!confirm('Unblock '+(d.name||d.id)+'? This device will be allowed to pair again.'))return;try{await post('/api/bluebridge/blocked-devices/unblock',{id:d.id});blockedDevicesData=(await api('/api/bluebridge/blocked-devices')).blocked_devices||{blocked_devices:[]};renderBlocked();toast('Device unblocked')}catch(e){toast(e.message,true)}}async function manageController(index){if(profileSaving)return;editorDirty=false;try{const c=controllerByIndex(index);await post('/api/bluebridge/controllers/select',{index});currentController=Number(index);offlineManagement=!!(c&&!c.connected);currentProfile=-1;profileData=null;await loadProfiles(true);showPage('overview');renderAll()}catch(e){toast(e.message,true)}}async function forgetController(index,name){if(!confirm('Forget '+name+' and delete its BlueBridge profiles?'))return;try{await post('/api/bluebridge/controllers/forget',{index});if(currentController===Number(index)){currentController=-1;profileData=null}await refresh();renderPaired()}catch(e){toast(e.message,true)}}
function applyTesterCapabilities(){const c=testerOutput()?{dpad:true,left_trigger:true,right_trigger:true,left_stick:true,right_stick:true}:capabilities();$('testDpad').parentElement.classList.toggle('hidden',!c.dpad);$('testLT').parentElement.classList.toggle('hidden',!c.left_trigger);$('testRT').parentElement.classList.toggle('hidden',!c.right_trigger);$('testLeft').parentElement.classList.toggle('hidden',!c.left_stick);$('testRight').parentElement.classList.toggle('hidden',!c.right_stick)}async function openTester(){const connected=controllerByIndex(controllersData.connected_index);if(!connected)return;try{if(currentController!==Number(connected.index)){await post('/api/bluebridge/controllers/select',{index:connected.index});currentController=Number(connected.index);await loadProfiles(true)}$('testerName').textContent=connected.name;$('testerView').value='raw';$('testerView').querySelector('[value=output]').disabled=!statusData.capabilities?.remapped_tester;$('testerView').title=statusData.capabilities?.remapped_tester?'':'Update firmware to test remapped output';buildTesterButtons();applyTesterCapabilities();showPage('tester');await post('/api/bluebridge/capture/start',{mode:'TESTER'});testerTimer=setInterval(updateTester,90);await updateTester()}catch(e){toast(e.message,true)}}function buildTesterButtons(){const root=$('testerButtons');root.innerHTML='';(testerOutput()?outputLabels().map((n,i)=>({n,i})):physicalButtons()).forEach(({n,i})=>{const d=document.createElement('div');d.className='test-key';d.dataset.button=i;d.textContent=n;root.append(d)})}async function updateTester(){try{const raw=(await api('/api/bluebridge/capture/status')).capture||{};const c=testerOutput()&&raw.output?{...raw,...raw.output,dpad:[0,1,9,8,10,2,6,4,5][Number(raw.output.hat)||0]||0}:raw;if(Number(c.mode||0)===0){clearInterval(testerTimer);testerTimer=null;showPage('overview');await refresh();toast('Controller disconnected');return}for(const e of $('testerButtons').children)e.classList.toggle('on',!!(Number(c.buttons)&(1<<Number(e.dataset.button))));const d=Number(c.dpad||0),ds=[];if(d&1)ds.push('Up');if(d&2)ds.push('Down');if(d&4)ds.push('Left');if(d&8)ds.push('Right');$('testDpad').textContent=ds.join(' + ')||'Neutral';$('testLT').textContent=String(c.lt??0);$('testRT').textContent=String(c.rt??0);$('testLeft').textContent='X '+(c.x??0)+' / Y '+(c.y??0);$('testRight').textContent='X '+(c.rx??0)+' / Y '+(c.ry??0);$('testBattery').textContent=c.battery_supported?(Number(c.battery_percent||0)+'%'):'Unavailable';$('rumbleBtn').disabled=!c.rumble_supported;$('rumbleStatus').textContent=c.rumble_supported?'Rumble supported':'Rumble is not available for this controller'}catch(e){clearInterval(testerTimer);testerTimer=null;toast(e.message,true)}}async function closeTester(){clearInterval(testerTimer);testerTimer=null;try{await post('/api/bluebridge/capture/stop')}catch(_){}showPage('overview');refresh()}async function testRumble(){try{await post('/api/bluebridge/rumble',{strength:Number($('rumbleStrength').value),duration:500});toast('Rumble test started')}catch(e){toast(e.message,true)}}
let releaseCheckBusy=false,firmwareRelease=null;
function resetFirmwareRelease(){firmwareRelease=null;$('githubVersion').textContent='Check GitHub for an available firmware update.';$('githubDownload').disabled=true;}
async function checkFirmwareRelease(){
  if(!statusData.detected||releaseCheckBusy||firmwareUpdating)return;
  releaseCheckBusy=true;$('githubCheck').disabled=true;$('githubDownload').disabled=true;
  $('githubVersion').textContent='Checking for updates…';
  try{
    const j=await api('/api/bluebridge/firmware/releases?force=1'),r=j.release||{};
    firmwareRelease=r;
    $('githubVersion').textContent=r.available?(r.update_available?'Update available: v':'Up to date. Latest available firmware: v')+r.version:(r.message||'Online firmware is not available yet. You can install a local UF2 file below.');
    $('githubDownload').disabled=!(r.available&&r.update_available);
  }catch(e){firmwareRelease=null;$('githubVersion').textContent='Unable to check for updates. Please try again later.';}
  finally{releaseCheckBusy=false;$('githubCheck').disabled=!statusData.detected;}
}
async function downloadFirmware(){
  if(firmwareUpdating||!firmwareRelease||!firmwareRelease.update_available)return;
  firmwareUpdating=true;$('githubCheck').disabled=true;$('githubDownload').disabled=true;$('firmwareUpdateBtn').disabled=true;
  const status=$('firmwareUpdateStatus');
  try{
    status.className='subtle firmware-status busy';status.textContent='Downloading and validating firmware…';
    const j=await post('/api/bluebridge/firmware/download'),info=j.firmware;
    const configuration=$('firmwareConfig').value,label=configuration==='preserve'?'Preserve Configuration':'Reset Configuration';
    if(!confirm('Install MC BlueBridge firmware?\n\nInstalled: v'+info.current_version+'\nNew: v'+info.version+'\nConfiguration: '+label+'\n\nBlueBridge will disconnect and restart.'+(info.relation==='same'?'\nThis version is already installed.':info.relation==='older'?'\nWarning: this is older firmware and may be incompatible with newer settings.':''))){await post('/api/bluebridge/firmware/cancel');status.className='subtle firmware-status';status.textContent='Firmware update cancelled.';return;}
    status.textContent='Installing firmware… BlueBridge will disconnect and restart.';
    const result=await post('/api/bluebridge/firmware/install',{configuration}),installed=result.firmware||{};
    status.className='subtle firmware-status'+(installed.state==='success'?'':' warning');
    status.textContent=installed.message||'Firmware installed';toast(status.textContent);
    profileData=null;resetFirmwareRelease();await refresh();renderFirmware();
  }catch(e){status.className='subtle firmware-status error';status.textContent=e.message;toast(e.message,true);}
  finally{firmwareUpdating=false;$('githubCheck').disabled=!statusData.detected;$('firmwareUpdateBtn').disabled=false;$('githubDownload').disabled=!(firmwareRelease&&firmwareRelease.update_available);}
}
async function inspectManualFirmware(){
  if(firmwareUpdating||releaseCheckBusy)return;
  const file=$('firmwareFile').files[0],preview=$('manualFirmwarePreview');
  if(!file){preview.textContent='Choose a local UF2 file to inspect its version.';return;}
  if(!/\.uf2$/i.test(file.name)){preview.textContent='Choose a .uf2 firmware file.';return;}
  firmwareUpdating=true;$('firmwareUpdateBtn').disabled=true;$('githubCheck').disabled=true;$('githubDownload').disabled=true;
  preview.textContent='Validating selected firmware…';
  try{
    const r=await fetch('/api/bluebridge/firmware/inspect',{method:'POST',headers:{'Content-Type':'application/octet-stream'},body:file}),j=await r.json();
    if(!r.ok||j.ok===false)throw new Error(j.message||'Firmware validation failed');
    const info=j.firmware;
    preview.textContent='Selected: v'+info.version+' · Installed: v'+info.current_version+(info.relation==='same'?' · This version is already installed.':info.relation==='older'?' · Warning: older firmware; newer settings may be incompatible.':'');
  }catch(e){preview.textContent=e.message;}
  finally{firmwareUpdating=false;$('firmwareUpdateBtn').disabled=false;$('githubCheck').disabled=!statusData.detected;$('githubDownload').disabled=!(firmwareRelease&&firmwareRelease.update_available);}
}
$('firmwareFile').onchange=guardAdapterAction(inspectManualFirmware);
async function updateFirmware(){if(firmwareUpdating||releaseCheckBusy)return;const input=$('firmwareFile'),file=input.files[0],button=$('firmwareUpdateBtn'),status=$('firmwareUpdateStatus');if(!file){toast('Choose an MC BlueBridge UF2 file first',true);return}if(!/\.uf2$/i.test(file.name)){toast('Choose a .uf2 firmware file',true);return}button.disabled=true;firmwareUpdating=true;status.className='subtle firmware-status busy';status.textContent='Validating firmware…';try{const r=await fetch('/api/bluebridge/firmware/inspect',{method:'POST',headers:{'Content-Type':'application/octet-stream'},body:file}),j=await r.json();if(!r.ok||j.ok===false)throw new Error(j.message||'Firmware validation failed');const info=j.firmware||{};if(info.relation==='same'){if(!confirm('Same firmware version detected.\n\nInstalled: v'+info.current_version+'\nUploaded: v'+info.version+'\n\nThis firmware version is already installed. Reinstall it anyway?')){status.className='subtle firmware-status';status.textContent='Firmware update cancelled.';return}}else if(info.relation==='older'){if(!confirm('Older firmware detected.\n\nInstalled: v'+info.current_version+'\nUploaded: v'+info.version+'\n\nSettings created by newer firmware may not be compatible with this version. Install the older version anyway?')){status.className='subtle firmware-status';status.textContent='Firmware update cancelled.';return}}const configuration=$('firmwareConfig').value,label=configuration==='preserve'?'Preserve Configuration':'Reset Configuration';if(!confirm('Ready to update MC BlueBridge.\n\nCurrent firmware: v'+info.current_version+'\nNew firmware: v'+info.version+'\nConfiguration: '+label+'\n\nBlueBridge will restart during the update. Continue?')){status.className='subtle firmware-status';status.textContent='Firmware update cancelled.';return}status.textContent='Installing firmware… BlueBridge will disconnect and restart.';const result=await post('/api/bluebridge/firmware/install',{configuration}),installed=result.firmware||{},state=installed.state||'success';input.value='';$('manualFirmwarePreview').textContent='Choose a local UF2 file to inspect its version.';resetFirmwareRelease();profileData=null;if(state==='success'){status.className='subtle firmware-status';status.textContent='Firmware updated successfully: v'+(installed.previous_version||info.current_version)+' → v'+(installed.version||info.version)+'.';toast('MC BlueBridge firmware updated')}else{status.className='subtle firmware-status warning';status.textContent=installed.message||'Firmware was installed, but post-update verification needs attention.';toast('Firmware installed with a warning')}await refresh();renderFirmware()}catch(e){status.className='subtle firmware-status error';status.textContent=e.message;toast(e.message,true)}finally{button.disabled=false;firmwareUpdating=false}}
async function exportConfig(){try{const r=await fetch('/api/bluebridge/config/export');if(!r.ok)throw new Error(await r.text());const b=await r.blob(),a=document.createElement('a');a.href=URL.createObjectURL(b);a.download='MC-BlueBridge-Backup.bbconfig';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)}catch(e){toast(e.message,true)}}async function resetConfiguration(){if(!confirm('Reset MC BlueBridge configuration?\n\nThis restores default settings and forgets all paired controllers. This cannot be undone unless you exported a backup.'))return;try{await post('/api/bluebridge/config/reset');profileData=null;currentController=-1;currentProfile=-1;toast('BlueBridge configuration reset');await refresh();renderFirmware()}catch(e){toast(e.message,true)}}$('importFile').onchange=async e=>{const f=e.target.files[0];if(!f)return;try{const r=await fetch('/api/bluebridge/config/import',{method:'POST',headers:{'Content-Type':'application/json'},body:await f.text()}),j=await r.json();if(!r.ok||j.ok===false)throw new Error(j.message||'Import failed');toast('Configuration imported');profileData=null;await refresh()}catch(e){toast(e.message,true)}finally{e.target.value=''}};document.querySelectorAll('.tab').forEach(b=>b.onclick=()=>{document.querySelectorAll('.tab').forEach(x=>x.classList.remove('active'));document.querySelectorAll('.tabpage').forEach(x=>x.classList.remove('active'));b.classList.add('active');$(b.dataset.tab).classList.add('active')});window.addEventListener('beforeunload',()=>{if(testerTimer)navigator.sendBeacon('/api/bluebridge/capture/stop?adapter_id='+encodeURIComponent(selectedAdapterId),'{}')});function guardAdapterAction(work){return async function(...args){adapterActions++;$('adapterSelector').disabled=true;try{return await work.apply(this,args);}finally{adapterActions--;$('adapterSelector').disabled=adapterBusy>0||adapterActions>0||adapterSwitching||firmwareUpdating;}};}
for(const name of ['saveControllerOutput','renameAdapter','renameController','saveProfile','outputChanged','pair','disconnectController','closeManagedController','createProfile','activateCurrent','duplicateCurrent','deleteCurrent','manageController','forgetController','openTester','closeTester','testRumble','captureButton','updateFirmware','downloadFirmware','checkFirmwareRelease','exportConfig','resetConfiguration','setDiagnosticsCapture','downloadDiagnostics'])window[name]=guardAdapterAction(window[name]);
$('importFile').onchange=guardAdapterAction($('importFile').onchange);
let diagnosticsBusy=false,diagnosticsRefreshing=false,diagnosticsTimer=null;
function renderDiagnostics(data){
  const active=!!data.capturing;
  $('diagnosticsStart').disabled=active||diagnosticsBusy||!selectedAdapterId;
  $('diagnosticsStop').disabled=!active||diagnosticsBusy;
  $('diagnosticsDownload').disabled=diagnosticsBusy||!selectedAdapterId;
  $('diagnosticsBadge').textContent=active?'— Capturing':'';
  $('diagnosticsState').textContent=(active?'Capturing':'Capture stopped')+' · '+(data.event_count||0)+' events'+(data.error?' · '+data.error:'');
  $('diagnosticsDetails').textContent=JSON.stringify({connections:data.connections||[],last_failure:data.last_failure||null},null,2);
}
async function refreshDiagnostics(){
  if(diagnosticsBusy||diagnosticsRefreshing||!selectedAdapterId||!$('diagnosticsPanel').open)return;
  diagnosticsRefreshing=true;
  const adapter=selectedAdapterId;
  try{const result=await api('/api/bluebridge/diagnostics');if(selectedAdapterId===adapter){renderDiagnostics(result.diagnostics||{});}}
  catch(e){if(selectedAdapterId===adapter)$('diagnosticsState').textContent=e.message;}
  finally{diagnosticsRefreshing=false;}
}
function diagnosticsToggled(){
  if(diagnosticsTimer){clearInterval(diagnosticsTimer);diagnosticsTimer=null;}
  if($('diagnosticsPanel').open){refreshDiagnostics();diagnosticsTimer=setInterval(()=>{if(document.visibilityState==='visible')refreshDiagnostics();},2000);}
}
async function setDiagnosticsCapture(start){
  if(diagnosticsBusy||!selectedAdapterId)return;
  diagnosticsBusy=true;
  $('diagnosticsStart').disabled=$('diagnosticsStop').disabled=$('diagnosticsDownload').disabled=true;
  try{const result=await post('/api/bluebridge/diagnostics/'+(start?'start':'stop'));renderDiagnostics(result.diagnostics||{});}
  catch(e){toast(e.message,true);}
  finally{diagnosticsBusy=false;await refreshDiagnostics();}
}
async function downloadDiagnostics(){
  if(diagnosticsBusy||!selectedAdapterId)return;
  diagnosticsBusy=true;
  $('diagnosticsDownload').disabled=true;
  $('diagnosticsState').textContent='Preparing diagnostic download…';
  try{
    const result=await api('/api/bluebridge/diagnostics/report');
    const url=URL.createObjectURL(new Blob([JSON.stringify(result.report,null,2)],{type:'application/json'}));
    const a=document.createElement('a');a.href=url;a.download='BlueBridge-Diagnostics-'+new Date().toISOString().replace(/[:.]/g,'-')+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
  }catch(e){toast(e.message,true);}
  finally{diagnosticsBusy=false;await refreshDiagnostics();}
}
refresh();setInterval(()=>{if(document.visibilityState==='visible'&&!profileSaving&&!testerTimer&&!firmwareUpdating&&!$('captureModal').classList.contains('show'))refresh()},4000);

// BLUEBRIDGE_TOUCH_MOUSE
function setDS4TabVisible(name, visible){
  const tab=$(name+'Tab');
  if(!visible&&tab.classList.contains('active'))document.querySelector('.tab[data-tab="mapping"]').click();
  tab.classList.toggle('hidden',!visible);
  $(name+'Panel').classList.toggle('hidden',!visible);
}
function selectedDS4(){
  if(!statusData.detected)return null;
  const selected=selectedController();
  const controller=(offlineManagement||selected?.connected) ? selected : controllerByIndex(controllersData.connected_index);
  return Number(controller?.kind)===4?controller:null;
}
let ds4Selection='',touchMouseSaving=false,touchMouseDirty=false;
function renderDS4Settings(){
  const controller=selectedDS4();
  const key=controller?JSON.stringify([selectedAdapterId,controller.index,controller.id]):'';
  if(key!==ds4Selection){
    ds4Selection=key;
    touchMouseDirty=lightbarPaletteDirty=lightbarControllerDirty=false;
  }
  renderLightbar();
  renderTouchMouse();
}
function renderTouchMouse(){
  const supported=!!selectedDS4()&&!!statusData.capabilities?.touch_mouse;
  setDS4TabVisible('touchMouse',supported);
  renderDS4Gyro();
  const data=statusData.touch_mouse;
  $('touchMouseSave').disabled=!supported||!data||touchMouseSaving||(statusData.capabilities?.ds4_gyro&&!statusData.ds4_aim);
  if(!supported)return;
  if(!data){$('touchMouseEnabled').disabled=true;$('touchMouseStatus').textContent='Unable to read mouse settings. Refresh to retry.';return;}
  if(!touchMouseSaving&&!touchMouseDirty) $('touchMouseEnabled').checked=!!data.enabled;
  const eligible=!statusData.multi_controller&&Number(statusData.output_mode)===1&&data.available;
  $('touchMouseEnabled').disabled=touchMouseSaving;
  $('touchMouseStatus').textContent=!eligible
    ? 'Mouse output requires single-controller MiSTer mode. Your saved choice is retained.'
    : data.enabled!==data.active
      ? 'Setting saved. Waiting for the adapter to restart.'
      : data.active?'Mouse output is active. Exit Controller Tester to use it.':'Mouse output is off.';
}
async function saveTouchMouse(){
  if(touchMouseSaving||!selectedDS4()||!statusData.touch_mouse)return;
  touchMouseSaving=true;
  $('touchMouseSave').disabled=true;
  $('touchMouseEnabled').disabled=true;
  try{
    const result=await post('/api/bluebridge/touch-mouse',pointerPayload());
    if(statusData.capabilities?.ds4_gyro)statusData.ds4_aim=pointerPayload().ds4_aim;
    touchMouseDirty=false;
    statusData.touch_mouse.enabled=$('touchMouseEnabled').checked;
    toast(result.mouse?.restart_required?'Mouse setting saved. Adapter restarting…':'Mouse setting saved.');
    setTimeout(()=>refresh(),1500);
  }catch(e){toast(e.message,true);}
  finally{touchMouseSaving=false;renderTouchMouse();}
}
saveTouchMouse=guardAdapterAction(saveTouchMouse);

// BLUEBRIDGE_DS4_GYRO
function renderDS4Gyro(){
  const supported=!!selectedDS4()&&!!statusData.capabilities?.ds4_gyro,aim=statusData.ds4_aim;
  $('ds4GyroPanel').classList.toggle('hidden',!supported);
  $('ds4GyroPanel').disabled=!supported||!aim||touchMouseSaving;
  if(!supported||!aim||touchMouseDirty||touchMouseSaving)return;
  $('ds4GyroEnabled').checked=!!aim.enabled;$('ds4GyroSensitivity').value=String(aim.sensitivity);
  $('ds4GyroActivation').value=String(aim.activation);
  $('ds4GyroInvertX').checked=!!(aim.flags&1);$('ds4GyroInvertY').checked=!!(aim.flags&2);$('ds4GyroFire').checked=!!(aim.flags&4);
  const labels=['Cross','Circle','Square','Triangle','L1','R1','L2','R2','Share','Options','L3','R3','PS','Touchpad click'];
  $('ds4GyroPause').replaceChildren(new Option('None',255),...labels.map((name,i)=>new Option(name,i)));
  $('ds4GyroPause').value=String(aim.pause_button);
}
function pointerPayload(){
  const payload={enabled:$('touchMouseEnabled').checked};
  if(statusData.capabilities?.ds4_gyro){
    if(!statusData.ds4_aim)throw Error('Unable to read DS4 gyro settings. Refresh before saving.');
    const sensitivity=Number($('ds4GyroSensitivity').value);
    if(!Number.isInteger(sensitivity)||sensitivity<1||sensitivity>200)throw Error('Choose a whole-number sensitivity from 1 to 200%.');
    payload.ds4_aim={enabled:$('ds4GyroEnabled').checked,sensitivity,
      activation:Number($('ds4GyroActivation').value),pause_button:Number($('ds4GyroPause').value),
      flags:($('ds4GyroInvertX').checked?1:0)|($('ds4GyroInvertY').checked?2:0)|($('ds4GyroFire').checked?4:0)};
  }
  return payload;
}
$('ds4GyroPanel').addEventListener('input',()=>touchMouseDirty=true);
$('ds4GyroPanel').addEventListener('change',()=>touchMouseDirty=true);

// BLUEBRIDGE_DS4_LIGHTBAR
let lightbarSaving=false,lightbarPaletteDirty=false,lightbarControllerDirty=false,lightbarAdapter='',lightbarControllerId='';
function lightbarHex(rgb){return '#'+rgb.map(v=>Number(v).toString(16).padStart(2,'0')).join('');}
function lightbarRGB(hex){if(!/^#[0-9a-f]{6}$/i.test(hex))throw Error('Choose a valid colour.');return [1,3,5].map(i=>parseInt(hex.slice(i,i+2),16));}
function lightbarThemeChanged(){
  const theme=Number($('lightbarTheme').value),colours={1:['#000040','#402000'],2:['#400000','#004000']}[theme];
  if(colours){$('lightbarP1').value=colours[0];$('lightbarP2').value=colours[1];}
  lightbarPaletteDirty=true;
}
function lightbarColourChanged(player){if(player<2)$('lightbarTheme').value='0';lightbarPaletteDirty=true;}
function renderLightbar(){
  if(lightbarAdapter!==selectedAdapterId){lightbarAdapter=selectedAdapterId;lightbarPaletteDirty=lightbarControllerDirty=false;lightbarControllerId='';}
  const supported=!!selectedDS4()&&!!statusData.capabilities?.ds4_lightbar,data=statusData.lightbar;
  setDS4TabVisible('lightbar',supported);
  $('lightbarDefaults').disabled=!supported||!data||lightbarSaving;
  if(!supported)return;
  if(!data){$('lightbarStatus').textContent='Unable to read light-bar settings. Refresh to retry.';$('lightbarController').classList.add('hidden');return;}
  if(!lightbarPaletteDirty&&!lightbarSaving){$('lightbarTheme').value=String(data.theme);data.players.forEach((rgb,i)=>$('lightbarP'+(i+1)).value=lightbarHex(rgb));}
  const c=selectedDS4(),choice=c&&data.controllers.find(x=>Number(x.index)===Number(c.index)&&Number(x.id)===Number(c.id));
  const key=c?String(c.id)+':'+c.index:'';
  if(key!==lightbarControllerId){lightbarControllerId=key;lightbarControllerDirty=false;}
  const ds4=Number(c?.kind)===4;
  $('lightbarController').classList.toggle('hidden',!ds4||!choice);
  $('lightbarController').disabled=lightbarSaving||!choice;
  if(ds4&&choice){
    $('lightbarControllerName').textContent=c.name+' colour';
    if(!lightbarControllerDirty&&!lightbarSaving){$('lightbarPlayer').value=String(choice.player);$('lightbarCustom').checked=!!choice.custom_enabled;$('lightbarCustomColour').value=lightbarHex(choice.rgb);}
    $('lightbarCustomColour').disabled=!$('lightbarCustom').checked||lightbarSaving;
    $('lightbarPlayer').disabled=$('lightbarCustom').checked||lightbarSaving;
    $('lightbarControllerStatus').textContent=c.connected?'Connected on BlueBridge slot '+(Number(c.slot)+1)+'.':'Saved choice will apply when this DS4 connects.';
  }
  $('lightbarStatus').textContent=lightbarPaletteDirty||lightbarControllerDirty?'Unsaved colour changes.':'Colours are saved on the adapter.';
}
async function saveLightbarPalette(){
  if(lightbarSaving||!selectedDS4())return;lightbarSaving=true;renderLightbar();
  try{
    const result=await post('/api/bluebridge/lightbar/palette',{theme:Number($('lightbarTheme').value),players:[1,2,3,4].map(i=>lightbarRGB($('lightbarP'+i).value))});
    statusData.lightbar=result.lightbar;lightbarPaletteDirty=false;toast('Theme and colours saved.');
  }catch(e){toast(e.message,true);}finally{lightbarSaving=false;renderLightbar();}
}
async function saveLightbarController(){
  if(lightbarSaving)return;const c=selectedDS4();if(!c)return;
  lightbarSaving=true;renderLightbar();
  try{
    const result=await post('/api/bluebridge/lightbar/controller',{index:Number(c.index),id:Number(c.id),player:Number($('lightbarPlayer').value),custom_enabled:$('lightbarCustom').checked,rgb:lightbarRGB($('lightbarCustomColour').value)});
    statusData.lightbar=result.lightbar;lightbarControllerDirty=false;toast('Controller colour saved.');
  }catch(e){toast(e.message,true);}finally{lightbarSaving=false;renderLightbar();}
}
saveLightbarPalette=guardAdapterAction(saveLightbarPalette);saveLightbarController=guardAdapterAction(saveLightbarController);

// BLUEBRIDGE_DS4_RIGHT_CLICK_V1
let ds4RightClickDirty=false,ds4RightClickSaving=false,ds4RightClickSelection='';
function renderDS4RightClick(){
  const controller=selectedDS4();
  const key=JSON.stringify([selectedAdapterId,controller?.index,controller?.id]);
  if(key!==ds4RightClickSelection){ds4RightClickSelection=key;ds4RightClickDirty=false;}
  const supported=!!controller&&!!statusData.capabilities?.ds4_right_click;
  const data=statusData.ds4_mouse;
  $('ds4RightClickSection').classList.toggle('hidden',!supported);
  $('ds4RightClickEnabled').disabled=!supported||!data||ds4RightClickSaving;
  $('ds4RightClickSave').disabled=!supported||!data||ds4RightClickSaving;
  if(!supported)return;
  if(!data){$('ds4RightClickStatus').textContent='Unable to read right-click setting. Refresh to retry.';return;}
  if(!ds4RightClickDirty&&!ds4RightClickSaving)$('ds4RightClickEnabled').checked=!!data.right_click;
  $('ds4RightClickStatus').textContent=data.right_click?'Right-click is enabled.':'Right-click is off; the whole touchpad clicks left.';
}
async function saveDS4RightClick(){
  if(ds4RightClickSaving||!selectedDS4()||!statusData.ds4_mouse)return;
  const adapter=selectedAdapterId;
  ds4RightClickSaving=true;renderDS4RightClick();
  try{
    const result=await post('/api/bluebridge/ds4-mouse',{right_click:$('ds4RightClickEnabled').checked});
    if(selectedAdapterId!==adapter)return;
    statusData.ds4_mouse=result.settings;ds4RightClickDirty=false;
    toast('Right-click option saved. Release any held click to use the new setting.');
  }catch(e){toast(e.message,true);}finally{ds4RightClickSaving=false;renderDS4RightClick();}
}
saveDS4RightClick=guardAdapterAction(saveDS4RightClick);
function renderControllerTabs() {
  const tabs=[...$('controllerTabs').querySelectorAll('.tab')];
  const hasProfile=!!profileData;
  $('profileEditorHeader').classList.toggle('hidden',!hasProfile);
  for(const tab of tabs) {
    const id=tab.dataset.tab;
    if(id==='touchMousePanel'||id==='lightbarPanel')continue;
    const limited=(id==='analog'&&!adapterFeature('profile_tuning')) ||
      (id==='turbo'&&(!adapterFeature('turbo')||statusData.multi_controller)) ||
      (id==='macros'&&(!adapterFeature('macros')||statusData.multi_controller));
    tab.classList.toggle('hidden',!hasProfile||limited);
    $(id).classList.toggle('hidden',!hasProfile||limited);
  }
  const available=tabs.filter(tab=>!tab.classList.contains('hidden'));
  $('editor').classList.toggle('hidden',!available.length);
  if(available.length&&!available.some(tab=>tab.classList.contains('active')))available[0].click();
}
</script></body></html>'''.encode("utf-8")


def send_http(sock, status, content_type, body, extra_headers=None):
    if isinstance(body, str):
        body = body.encode("utf-8")

    # Accepted clients initially use a short timeout for request parsing and
    # WebSocket handshakes. Large binary responses such as MiSTer screenshots
    # can legitimately take longer over Wi-Fi, so do not let that handshake
    # timeout truncate an otherwise valid HTTP response.
    try:
        sock.settimeout(None)
    except Exception:
        pass

    headers = [
        "HTTP/1.1 %s" % status,
        "Content-Type: %s" % content_type,
        "Content-Length: %d" % len(body),
        "Cache-Control: no-store",
        "X-Content-Type-Options: nosniff",
        "Connection: close",
    ]
    if extra_headers:
        headers.extend(extra_headers)

    sock.sendall(("\r\n".join(headers) + "\r\n\r\n").encode("ascii"))
    view = memoryview(body)
    offset = 0
    chunk_size = 64 * 1024
    while offset < len(view):
        end = min(offset + chunk_size, len(view))
        sock.sendall(view[offset:end])
        offset = end



def ioctl_set(fd, request, value):
    fcntl.ioctl(fd, request, int(value))


def input_event(event_type, code, value):
    now = time.time()
    sec = int(now)
    usec = int((now - sec) * 1000000)
    return struct.pack("llHHi", sec, usec, event_type, code, value)


class UInputDevice:
    def __init__(self, name):
        self.name = name
        self.fd = os.open(UINPUT_PATH, os.O_WRONLY | os.O_NONBLOCK)

    def enable_ev(self, code):
        ioctl_set(self.fd, UI_SET_EVBIT, code)

    def enable_key(self, code):
        ioctl_set(self.fd, UI_SET_KEYBIT, code)

    def enable_abs(self, code):
        ioctl_set(self.fd, UI_SET_ABSBIT, code)

    def create(self, vendor, product, abs_ranges=None):
        if abs_ranges is None:
            abs_ranges = {}

        data = bytearray(1116)
        name_bytes = self.name.encode("utf-8")[:79]
        data[0:len(name_bytes)] = name_bytes

        struct.pack_into("HHHH", data, 80, BUS_USB, vendor, product, 1)

        absmax_offset = 92
        absmin_offset = absmax_offset + (64 * 4)

        for code, values in abs_ranges.items():
            min_value, max_value = values
            struct.pack_into("i", data, absmin_offset + code * 4, min_value)
            struct.pack_into("i", data, absmax_offset + code * 4, max_value)

        os.write(self.fd, data)
        fcntl.ioctl(self.fd, UI_DEV_CREATE, 0)
        time.sleep(0.25)

    def emit(self, event_type, code, value):
        os.write(self.fd, input_event(event_type, code, value))
        os.write(self.fd, input_event(EV_SYN, SYN_REPORT, 0))

    def key(self, code, down):
        self.emit(EV_KEY, code, 1 if down else 0)

    def abs(self, code, value):
        self.emit(EV_ABS, code, value)

    def destroy(self):
        try:
            fcntl.ioctl(self.fd, UI_DEV_DESTROY, 0)
        except Exception:
            pass

        try:
            os.close(self.fd)
        except Exception:
            pass


class RemoteState:
    def __init__(self):
        self.keyboard = None
        self.controller = None
        self.lock = threading.RLock()
        self.held_keys = set()
        self.held_buttons = set()

    def init_devices(self):
        self.keyboard = UInputDevice("MiSTer Companion Virtual Keyboard")
        self.keyboard.enable_ev(EV_KEY)

        for code in KEY_CODES.values():
            self.keyboard.enable_key(code)

        self.keyboard.create(0x4D43, 0x0001)

        self.controller = UInputDevice("MiSTer Companion Virtual Controller")
        self.controller.enable_ev(EV_KEY)

        for code in CONTROLLER_BUTTONS.values():
            self.controller.enable_key(code)

        self.controller.create(0x4D43, 0x0002)

    def keyboard_key(self, code, down):
        with self.lock:
            if down:
                self.held_keys.add(code)
            else:
                self.held_keys.discard(code)

            self.keyboard.key(code, down)

    def controller_button(self, code, down):
        with self.lock:
            if down:
                self.held_buttons.add(code)
            else:
                self.held_buttons.discard(code)

            self.controller.key(code, down)

    def set_dpad(self, name, down):
        # MiSTer reliably handles these directions as keyboard navigation keys.
        # The Companion protocol remains controller-based; only the daemon's
        # local uinput translation changes.
        dpad_keys = {
            "up": KEY_CODES["KEY_UP"],
            "down": KEY_CODES["KEY_DOWN"],
            "left": KEY_CODES["KEY_LEFT"],
            "right": KEY_CODES["KEY_RIGHT"],
        }

        if name not in dpad_keys:
            raise ValueError("Unknown D-pad direction: %s" % name)

        self.keyboard_key(dpad_keys[name], down)

    def release_all(self):
        with self.lock:
            for code in list(self.held_keys):
                try:
                    self.keyboard.key(code, False)
                except Exception:
                    pass

            for code in list(self.held_buttons):
                try:
                    self.controller.key(code, False)
                except Exception:
                    pass

            self.held_keys.clear()
            self.held_buttons.clear()


    def destroy(self):
        self.release_all()

        with self.lock:
            if self.keyboard:
                self.keyboard.destroy()
                self.keyboard = None

            if self.controller:
                self.controller.destroy()
                self.controller = None


state = RemoteState()


def normalize_action(action):
    action = (action or "").lower().strip()

    if action == "press":
        return "down"

    if action == "release":
        return "up"

    if action in ("down", "up", "tap"):
        return action

    return ""


def run_action(action, callback):
    action = normalize_action(action)

    if action == "down":
        callback(True)
        return

    if action == "up":
        callback(False)
        return

    if action == "tap":
        callback(True)
        time.sleep(0.045)
        callback(False)
        return

    raise ValueError("Unknown action: %s" % action)



class BlueBridgeDiagnostics:
    def __init__(self, adapter_id):
        self.lock = threading.RLock()
        self.adapter_id = adapter_id
        self.active = False
        self.started = None
        self.sequence = 0
        self.events = collections.deque(maxlen=1500)
        self.connections = {}
        self.failures = {}
        self.current = None
        self.last_failure = None
        self.error = ""
        self.thread = None
        self.stop = threading.Event()

    def record(self, kind, value):
        with self.lock:
            if not self.active:
                return
            self.sequence += 1
            self.events.append({"sequence": self.sequence, "time": datetime.datetime.now().astimezone().isoformat(timespec="milliseconds"), "adapter": self.adapter_id, "kind": kind, "value": value})

    def snapshot(self, value, selected=False):
        with self.lock:
            key = str(value.get("slot", 0))
            if self.connections.get(key) != value:
                self.record("bluetooth", value)
            self.connections[key] = dict(value)
            if selected:
                self.current = dict(value)
            if value.get("failed_stage") not in (None, "", "none") or value.get("status", -1) > 0:
                if self.failures.get(key) != value:
                    self.failures[key] = dict(value)
                    self.last_failure = dict(value)

    def summary(self):
        with self.lock:
            return {"capturing": self.active, "started": self.started, "event_count": len(self.events), "connections": list(self.connections.values()), "last_failure": self.last_failure, "error": self.error}

    def report(self):
        with self.lock:
            return json.loads(json.dumps({"app": "MiSTer Companion Remote " + DAEMON_VERSION, "host": platform.platform(), "adapter_id": self.adapter_id, "capturing": self.active, "started": self.started, "connections": list(self.connections.values()), "connection_failures": list(self.failures.values()), "current": self.current, "last_failure": self.last_failure, "events": list(self.events), "diagnostic_error": self.error}))

    def start(self, manager):
        with self.lock:
            if self.active:
                return
            if self.thread is not None and self.thread.is_alive():
                raise RuntimeError("Previous capture is stopping; try again shortly")
            self.events.clear()
            self.connections.clear()
            self.failures.clear()
            self.sequence = 0
            self.current = self.last_failure = None
            self.error = ""
            self.started = datetime.datetime.now().astimezone().isoformat(timespec="milliseconds")
            self.stop.clear()
            self.active = True
            self.thread = threading.Thread(target=self._worker, args=(manager,), daemon=True)
            self.thread.start()

    def finish(self):
        with self.lock:
            self.active = False
            self.stop.set()

    def _worker(self, manager):
        while not self.stop.is_set():
            if manager.lock.acquire(blocking=False):
                try:
                    manager.sample_diagnostics()
                    with self.lock:
                        self.error = ""
                except Exception as error:
                    with self.lock:
                        self.error = str(error)
                    self.record("diagnostic_error", str(error))
                finally:
                    manager.lock.release()
            self.stop.wait(2.0)


"""Shared Full/Lite identity, capabilities, versions and UF2 validation."""
import re
import struct

BLUEBRIDGE_MODELS = {
    'full': {'edition': 'full', 'hardware': 'Pico 2 W', 'family': 'RP2350', 'marker': 'MCBLUEBRIDGE', 'board': 'PICO2W', 'asset': 'mc_bluebridge.uf2', 'label': 'Pico 2 W (Full)', 'flash_end': 0x103f0000},
    'lite': {'edition': 'lite', 'hardware': 'Pico W', 'family': 'RP2040', 'marker': 'MCBLUEBRIDGE_LITE', 'board': 'PICOW', 'asset': 'mc_bluebridge_lite.uf2', 'label': 'Pico W (Lite)', 'flash_end': 0x101f0000},
}
LITE_EXCLUDED_FEATURES = {'multi_controller_mode', 'multi_controller_diagnostics', 'controller_output_override', 'native_xinput_modes', 'turbo', 'macros', 'profile_tuning', 'output_selection'}

def bluebridge_identity(data):
    fields = str(data.get('firmware_id', '')).split('|')
    if data.get('protocol') != 2 or len(fields) < 3 or not fields[1]:
        raise ValueError('This device is not a compatible MC BlueBridge adapter')
    for edition, model in BLUEBRIDGE_MODELS.items():
        if data.get('hardware') == model['hardware'] and fields[0] == model['marker'] and fields[2] == model['board'] and data.get('edition', edition) == edition:
            return dict(model)
    raise ValueError('BlueBridge hardware and firmware identity do not match')

def is_bluebridge_lite(data):
    return data.get('edition') == 'lite' or str(data.get('firmware_id', '')).startswith('MCBLUEBRIDGE_LITE|')

def bluebridge_feature(data, feature):
    if is_bluebridge_lite(data) and feature in LITE_EXCLUDED_FEATURES:
        return False
    caps = data.get('capabilities', {})
    if feature in caps:
        return caps[feature] is True
    return feature in ('turbo', 'macros', 'profile_tuning', 'output_selection')

def version_key(value):
    text = str(value).strip()
    text = re.sub(r'\s+(alpha|beta|rc)[.-]?(\d+)$', r'-\1.\2', text, flags=re.I)
    match = re.fullmatch(r'v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?', text)
    if not match:
        raise ValueError('Invalid firmware version: ' + str(value))
    pre = match.group(4)
    if pre:
        pre = re.sub(r'^(alpha|beta|rc)[.-]?(\d+)$', r'\1.\2', pre.lower(), flags=re.I)
    identifiers = tuple((0, int(p)) if p.isdigit() else (1, p) for p in (pre or '').split('.'))
    return tuple(int(match.group(i)) for i in (1, 2, 3)) + (1 if pre is None else 0, identifiers)

def inspect_bluebridge_uf2(data):
    if not data or len(data) % 512 or len(data) > 8 * 1024 * 1024:
        raise ValueError('Invalid UF2 file size')
    chunks, groups, families, seen = [], {}, set(), set()
    for offset in range(0, len(data), 512):
        block = data[offset:offset + 512]
        magic0, magic1, flags, target, size, number, count, family = struct.unpack_from('<8I', block)
        if (magic0, magic1, struct.unpack_from('<I', block, 508)[0]) != (0x0a324655, 0x9e5d5157, 0x0ab16f30):
            raise ValueError('Invalid UF2 block')
        if not 0 < size <= 476 or not count or number >= count or not flags & 0x2000:
            raise ValueError('Invalid UF2 payload or block sequence')
        compatibility = (offset == 0 and family == 0xe48bff57 and flags in (0x2000, 0xa000) and size == 256 and number == 0 and count == 2 and 0x10000000 <= target < 0x12000000 and target % 256 == 0 and block[32:288] == b'\xef' * 256 and (not flags & 0x8000 or struct.unpack_from('<I', block, 288)[0] == 0x9957e304))
        if compatibility:
            continue
        if family not in (0xe48bff56, 0xe48bff59, 0xe48bff5b) or flags & 1:
            raise ValueError('Unsupported UF2 device family or non-flash payload')
        key = (family, number)
        if key in seen:
            raise ValueError('Duplicate UF2 block')
        seen.add(key)
        groups.setdefault((family, count), set()).add(number)
        families.add(family)
        chunks.append((target, block[32:32 + size]))
    if not groups:
        raise ValueError('UF2 contains no firmware blocks')
    total = sum(len(numbers) for numbers in groups.values())
    counts = {count for family, count in groups}
    complete = all(len(numbers) == count for (family, count), numbers in groups.items())
    global_complete = len(counts) == 1 and next(iter(counts)) == total and len({n for numbers in groups.values() for n in numbers}) == total
    if not complete and not global_complete:
        raise ValueError('Incomplete UF2 block sequence')
    if 0xe48bff56 in families and families != {0xe48bff56}:
        raise ValueError('UF2 mixes Full and Lite device families')
    edition = 'lite' if families == {0xe48bff56} else 'full'
    model = BLUEBRIDGE_MODELS[edition]
    image, end = bytearray(), None
    for address, payload in sorted(chunks):
        if address < 0x10000000 or address + len(payload) > model['flash_end'] or (end is not None and address < end):
            raise ValueError('UF2 payload overlaps or exceeds firmware flash storage')
        if end is not None and address != end:
            image.extend(b'\x00')
        image.extend(payload)
        end = address + len(payload)
    pattern = rb'(MCBLUEBRIDGE(?:_LITE)?)\|([^|\x00\r\n]{1,80})\|(PICO2W|PICOW)\|SCHEMA=([0-9]+)'
    markers = set(re.findall(pattern, bytes(image)))
    if len(markers) > 1:
        raise ValueError('UF2 contains conflicting firmware identities')
    schema = None
    if markers:
        marker, raw_version, board, raw_schema = next(iter(markers))
        if marker.decode('ascii') != model['marker'] or board.decode('ascii') != model['board']:
            raise ValueError('UF2 firmware identity does not match its device family')
        version, schema = raw_version.decode('ascii'), int(raw_schema)
        version_key(version)
    elif edition == 'full' and b'MC BlueBridge' in image and b'MCBLUEBRIDGE_LITE|' not in image:
        # Preserve compatibility with older Full firmware predating the marker.
        versions = [v.decode('ascii') for v in re.findall(rb'(?<![0-9])[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?![0-9])', image)]
        if not versions:
            raise ValueError('Unable to identify BlueBridge firmware version')
        version = max(versions, key=version_key)
    else:
        raise ValueError('Unable to identify this file as MC BlueBridge firmware')
    return dict(model, version=version, config_schema=schema, size=len(data))

def inspect_connected_bluebridge_firmware(data, current):
    info = inspect_bluebridge_uf2(data)
    if not current.get('detected'):
        raise RuntimeError('MC BlueBridge not detected')
    model = bluebridge_identity(current)
    if info['edition'] != model['edition']:
        raise ValueError('This UF2 is for %s; the connected adapter is %s' % (info['label'], model['label']))
    current_version = str(current.get('firmware', '0.0.0'))
    a, b = version_key(info['version']), version_key(current_version)
    info.update(current_version=current_version, relation='newer' if a > b else 'same' if a == b else 'older')
    return info


"""Read-only USB identity and fail-closed BOOTSEL target verification."""
import hashlib
import json
import os
import platform
import plistlib
import re
import subprocess
from pathlib import Path


def _read_device_text(path):
    try:
        return Path(path).read_text(errors='replace').strip()
    except OSError:
        return ''


def normalized_usb_serial(value):
    return re.sub(r'[^A-Z0-9]', '', str(value).upper())


def linux_usb_identity(node):
    path = Path(node).resolve()
    for parent in (path,) + tuple(path.parents):
        if (parent / 'idVendor').is_file():
            return {'usb_path': str(parent), 'usb_serial': _read_device_text(parent / 'serial'),
                    'usb_vid': int(_read_device_text(parent / 'idVendor'), 16),
                    'usb_pid': int(_read_device_text(parent / 'idProduct'), 16)}
    return {}


def _windows_usb_identity(volume='', port=''):
    # Walk from either a disk or a COM interface to its physical USB device.
    script = r'''
$ErrorActionPreference = 'Stop'
$volume = __VOLUME__
$port = __PORT__
if ($volume) {
  $logical = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $volume + "'")
  $partitions = @(Get-CimAssociatedInstance -InputObject $logical -Association Win32_LogicalDiskToPartition)
  if ($partitions.Count -ne 1) { throw 'Ambiguous partition' }
  $disks = @(Get-CimAssociatedInstance -InputObject $partitions[0] -Association Win32_DiskDriveToDiskPartition)
  if ($disks.Count -ne 1) { throw 'Ambiguous disk' }
  $id = $disks[0].PNPDeviceID
} else {
  $ports = @(Get-CimInstance Win32_SerialPort | Where-Object { $_.DeviceID -eq $port })
  if ($ports.Count -ne 1) { throw 'Unable to identify serial interface' }
  $id = $ports[0].PNPDeviceID
}
for ($i=0; $i -lt 12 -and $id; $i++) {
  $usb = [regex]::Match($id, '^USB\\VID_([0-9A-F]{4})&PID_([0-9A-F]{4})\\', 'IgnoreCase')
  if ($usb.Success -and $id -notmatch '&MI_') {
    $locations = @(Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_LocationPaths' -ErrorAction SilentlyContinue)
    $location = if ($locations) { @($locations[0].Data)[0] } else { '' }
    @{ usb_path=$location; usb_serial=($id -split '\\')[-1]; usb_vid=[Convert]::ToInt32($usb.Groups[1].Value,16); usb_pid=[Convert]::ToInt32($usb.Groups[2].Value,16) } | ConvertTo-Json -Compress
    exit
  }
  $id = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent').Data
}
throw 'Physical USB device not found'
'''
    script = script.replace('__VOLUME__', "'" + volume.replace("'", "''") + "'").replace('__PORT__', "'" + port.replace("'", "''") + "'")
    result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', script], capture_output=True, text=True, timeout=12, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    if result.returncode:
        return {}
    value = json.loads(result.stdout)
    return value if isinstance(value, dict) else {}


def _mac_usb_identity(volume='', port=''):
    disk = ''
    if volume:
        info = plistlib.loads(subprocess.check_output(['diskutil', 'info', '-plist', volume], timeout=8))
        disk = info.get('ParentWholeDisk') or info.get('DeviceIdentifier', '')
    tree = plistlib.loads(subprocess.check_output(['ioreg', '-a', '-r', '-c', 'IOUSBHostDevice'], timeout=8))
    matches = []
    def walk(node, usb=None):
        if not isinstance(node, dict):
            return
        if node.get('USB Serial Number') or (node.get('idVendor') is not None and node.get('idProduct') is not None):
            usb = {'usb_serial': str(node.get('USB Serial Number', '')), 'usb_path': str(node.get('locationID', '')),
                   'usb_vid': node.get('idVendor'), 'usb_pid': node.get('idProduct')}
        if usb and ((port and port in (node.get('IOCalloutDevice'), node.get('IODialinDevice'))) or (disk and node.get('BSD Name') in (disk, disk + 's1'))):
            matches.append(usb)
        for child in node.get('IORegistryEntryChildren', []):
            walk(child, usb)
    for node in tree:
        walk(node)
    unique = {json.dumps(value, sort_keys=True): value for value in matches}
    return next(iter(unique.values())) if len(unique) == 1 else {}


def connected_usb_identity(port, serial=''):
    system = platform.system()
    try:
        if system == 'Linux':
            value = linux_usb_identity('/sys/class/tty/' + os.path.basename(port) + '/device')
        elif system == 'Windows':
            value = _windows_usb_identity(port=port)
        elif system == 'Darwin':
            value = _mac_usb_identity(port=port)
        else:
            value = {}
    except (OSError, ValueError, subprocess.SubprocessError):
        value = {}
    if serial and not value.get('usb_serial'):
        value['usb_serial'] = serial
    return value


def boot_family(text):
    families = {value.upper() for value in re.findall(r'\b(RP2040|RP2350)\b', text, re.I)}
    # The original RP2040 ROM uses RP2, not the literal chip name RP2040.
    if re.search(r'^Board-ID:\s*RPI-RP2\s*$', text, re.I | re.M) or re.search(r'^Model:\s*Raspberry Pi RP2\s*$', text, re.I | re.M):
        families.add('RP2040')
    if len(families) != 1:
        raise ValueError('Selected volume is not an unambiguous supported Pico BOOTSEL device')
    return families.pop()


def read_boot_target(volume):
    path = Path(volume)
    before = path.stat()
    text = (path / 'INFO_UF2.TXT').read_text(errors='replace')
    family = boot_family(text)
    system = platform.system()
    if system == 'Linux':
        identity = linux_usb_identity('/sys/dev/block/%d:%d' % (os.major(before.st_dev), os.minor(before.st_dev)))
    elif system == 'Windows':
        identity = _windows_usb_identity(volume=str(path)[:2])
    elif system == 'Darwin':
        identity = _mac_usb_identity(volume=str(path))
    else:
        identity = {}
    after = path.stat()
    if (before.st_dev, before.st_ino) != (after.st_dev, after.st_ino):
        raise RuntimeError('BOOTSEL volume changed while checking its identity')
    raw_serial = str(identity.get('usb_serial', ''))
    serial = normalized_usb_serial(raw_serial)
    # RP2040 BOOTSEL uses a ROM-build serial, not the flash ID used by firmware.
    # Require physical USB topology for that family; never trust a drive label alone.
    if family == 'RP2040':
        usb_ids = (identity.get('usb_vid'), identity.get('usb_pid'))
        verified = bool(identity.get('usb_path')) and usb_ids in ((0x2e8a, 0x0003), (None, None))
    else:
        verified = len(serial) >= 8 and len(set(serial)) > 1 and not (system == 'Windows' and '&' in raw_serial)
    model = 'Pico W (Lite)' if family == 'RP2040' else 'Pico 2 W (Full)'
    token = {'family': family, 'usb_serial': serial, 'usb_path': identity.get('usb_path', ''), 'usb_vid': identity.get('usb_vid'), 'usb_pid': identity.get('usb_pid'), 'info': text, 'volume_device': before.st_dev, 'volume_inode': before.st_ino}
    fingerprint = hashlib.sha256(json.dumps(token, sort_keys=True).encode()).hexdigest()
    return dict(identity, path=str(path), family=family, edition='lite' if family == 'RP2040' else 'full', usb_serial=serial, verified=verified, fingerprint=fingerprint, volume_device=before.st_dev, volume_inode=before.st_ino, label='%s — %s — USB %s' % (path, family, serial or identity.get('usb_path') or 'identity unavailable'), model=model)


def same_boot_target(expected, current):
    return bool(expected and current and expected.get('verified') and current.get('verified') and expected.get('fingerprint') == current.get('fingerprint'))


def boot_target_matches_adapter(target, adapter, firmware):
    if not target.get('verified') or target.get('family') != firmware.get('family'):
        return False
    old_path, new_path = adapter.get('usb_path'), target.get('usb_path')
    if target['family'] == 'RP2040':
        # Serial changes across firmware/ROM modes and is shared by RP2040 units.
        return bool(old_path and new_path and old_path == new_path)
    serial = normalized_usb_serial(adapter.get('usb_serial', ''))
    if not serial or serial != target.get('usb_serial'):
        return False
    return not old_path or not new_path or old_path == new_path


def write_boot_firmware(data, expected, firmware, progress=None):
    """Never choose a target here: only write a previously selected fingerprint."""
    if not expected or not expected.get('verified'):
        raise RuntimeError('Unable to verify the selected BOOTSEL device identity; firmware was not written')
    current = read_boot_target(expected['path'])
    if not same_boot_target(expected, current):
        raise RuntimeError('The selected BOOTSEL device changed; select it again. Firmware was not written')
    if current['family'] != firmware['family']:
        raise ValueError('Selected %s device cannot accept %s firmware' % (current['family'], firmware['label']))
    report = progress or (lambda percent, message: None)
    directory_fd = None
    target = None
    written = 0
    try:
        if os.name == 'posix':
            directory_fd = os.open(current['path'], os.O_RDONLY | getattr(os, 'O_DIRECTORY', 0))
            stat = os.fstat(directory_fd)
            if (stat.st_dev, stat.st_ino) != (current['volume_device'], current['volume_inode']):
                raise RuntimeError('BOOTSEL volume was replaced; firmware was not written')
            fd = os.open(firmware['asset'], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o666, dir_fd=directory_fd)
            target = os.fdopen(fd, 'wb', buffering=0)
        else:
            target = open(Path(current['path']) / firmware['asset'], 'wb', buffering=0)
        if not same_boot_target(expected, read_boot_target(expected['path'])):
            raise RuntimeError('BOOTSEL device changed before writing; firmware was not written')
        while written < len(data):
            count = target.write(memoryview(data)[written:written + 65536])
            if not count:
                raise OSError('Firmware copy stopped before all bytes were written')
            written += count
            report(int(written * 100 / len(data)), 'Writing %s firmware to selected BOOTSEL device…' % firmware['label'])
        try:
            os.fsync(target.fileno())
        except OSError:
            # Successful UF2 writes normally disconnect the boot volume.
            if Path(current['path'], 'INFO_UF2.TXT').exists():
                raise
    finally:
        if target is not None:
            try:
                target.close()
            except OSError:
                if written != len(data):
                    raise
        if directory_fd is not None:
            os.close(directory_fd)
    return firmware


class BlueBridgeManager:
    def __init__(self, adapter_id=None):
        self.lock = threading.RLock()
        self.adapter_id = adapter_id
        self.adapter_name = "MC BlueBridge adapter"
        self.verified = False
        self.path = None
        self.fd = None
        self.rx = b""
        self.counter = 0
        self.info = {}
        self.diagnostics = BlueBridgeDiagnostics(adapter_id)

    def _read_text(self, path):
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as f:
                return f.read().strip()
        except Exception:
            return ""

    def _usb_info(self, tty_path):
        name = os.path.basename(tty_path)
        node = os.path.realpath("/sys/class/tty/%s/device" % name)
        info = {"path": tty_path, "product": "", "manufacturer": "", "serial": "", "vendor": "", "product_id": ""}
        seen = set()
        while node and node not in seen and node != "/":
            seen.add(node)
            if not info["product"]:
                info["product"] = self._read_text(os.path.join(node, "product"))
            if not info["manufacturer"]:
                info["manufacturer"] = self._read_text(os.path.join(node, "manufacturer"))
            if not info["serial"]:
                info["serial"] = self._read_text(os.path.join(node, "serial"))
            if not info["vendor"]:
                info["vendor"] = self._read_text(os.path.join(node, "idVendor"))
                if info["vendor"]:
                    info["usb_path"] = node
            if not info["product_id"]:
                info["product_id"] = self._read_text(os.path.join(node, "idProduct"))
            node = os.path.dirname(node)
        return info

    @staticmethod
    def identity(info):
        return info.get("serial") or "usb:" + os.path.basename(info.get("usb_path", info["path"]))

    def discover_all(self):
        found = []
        candidates = sorted(glob.glob("/dev/ttyACM*") + glob.glob("/dev/ttyUSB*"))
        for path in candidates:
            info = self._usb_info(path)
            try:
                vid = int(info.get("vendor", ""), 16)
                pid = int(info.get("product_id", ""), 16)
            except ValueError:
                continue
            if (vid == 0x2e8a and (pid in (0x10b1, 0x10b2, 0x10b3, 0x10c6) or 0xb000 <= pid <= 0xbfff)) or (vid, pid) in ((0x0f0d, 0x0092), (0x054c, 0x0ce6), (0x045e, 0x028e)):
                found.append((path, info))
        return found

    def discover(self):
        for path, info in self.discover_all():
            if self.adapter_id is None or self.identity(info) == self.adapter_id:
                return path, info
        return None, {}

    @property
    def firmware_upload(self):
        suffix = hashlib.sha256(str(self.adapter_id).encode("utf-8")).hexdigest()[:16]
        return BLUEBRIDGE_FIRMWARE_UPLOAD.replace(".uf2", "-" + suffix + ".uf2")

    @property
    def pre_update_backup(self):
        suffix = hashlib.sha256(str(self.adapter_id).encode("utf-8")).hexdigest()[:16]
        return BLUEBRIDGE_PRE_UPDATE_BACKUP.replace(".bbconfig", "-" + suffix + ".bbconfig")

    def _configure(self, fd):
        attrs = termios.tcgetattr(fd)
        attrs[0] = 0
        attrs[1] = 0
        attrs[2] = termios.CLOCAL | termios.CREAD | termios.CS8
        attrs[3] = 0
        attrs[4] = termios.B115200
        attrs[5] = termios.B115200
        attrs[6][termios.VMIN] = 0
        attrs[6][termios.VTIME] = 0
        termios.tcsetattr(fd, termios.TCSANOW, attrs)
        termios.tcflush(fd, termios.TCIOFLUSH)

    def close(self):
        if self.fd is not None:
            try:
                os.close(self.fd)
            except Exception:
                pass
        self.fd = None
        self.path = None
        self.rx = b""
        self.info = {}

    def connect(self):
        path, info = self.discover()
        if not path:
            self.close()
            raise RuntimeError("MC BlueBridge not detected")
        if self.fd is not None and self.path == path:
            return
        self.close()
        fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        self._configure(fd)
        self.fd = fd
        self.path = path
        self.info = info
        self.rx = b""
        time.sleep(0.05)
        try:
            hello = self.request_json("HELLO")
            if not bluebridge_identity(hello):
                raise RuntimeError("The selected device is not an MC BlueBridge adapter")
            if hello.get("adapter_id") and hello["adapter_id"] != self.adapter_id:
                raise RuntimeError("BlueBridge adapter identity changed")
            self.hello = hello
            self.verified = True
            self.adapter_name = hello.get("adapter_name") or "MC BlueBridge adapter"
        except Exception:
            self.close()
            raise

    def _next_id(self):
        self.counter = (self.counter + 1) & 0x7fffffff
        if self.counter == 0:
            self.counter = 1
        return str(self.counter)

    def _write(self, data):
        raw = data.encode("utf-8")
        offset = 0
        while offset < len(raw):
            try:
                n = os.write(self.fd, raw[offset:])
            except BlockingIOError:
                n = 0
            if n:
                offset += n
            else:
                select.select([], [self.fd], [], 0.1)

    def _readline(self, timeout):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            pos = self.rx.find(b"\n")
            if pos >= 0:
                raw = self.rx[:pos]
                self.rx = self.rx[pos + 1:]
                return raw.decode("utf-8", errors="replace").rstrip("\r")
            remaining = max(0.0, end - time.monotonic())
            ready, _, _ = select.select([self.fd], [], [], min(0.15, remaining))
            if not ready:
                continue
            try:
                chunk = os.read(self.fd, 4096)
            except BlockingIOError:
                chunk = b""
            if chunk:
                self.rx += chunk
            else:
                time.sleep(0.01)
        raise TimeoutError("BlueBridge did not respond")

    def _send(self, command, *args):
        self.connect()
        request_id = self._next_id()
        fields = ["BB1", request_id, command]
        fields.extend(str(x).replace("\r", " ").replace("\n", " ") for x in args)
        if command in ("HELLO", "STATUS", "MODE_GET", "BT_DIAGNOSTICS", "HID_DIAGNOSTICS", "CONTROLLERS", "BLOCKED_DEVICES"):
            self.diagnostics.record("tx", "|".join(fields))
        self._write("|".join(fields) + "\n")
        return request_id

    def _parse_line(self, line):
        parts = line.split("|", 3)
        if len(parts) < 3 or parts[0] != "BB1":
            return None
        return parts[1], parts[2], parts[3] if len(parts) > 3 else ""

    def request(self, command, *args, timeout=2.5):
        with self.lock:
            try:
                request_id = self._send(command, *args)
                end = time.monotonic() + timeout
                while time.monotonic() < end:
                    line = self._readline(max(0.05, end - time.monotonic()))
                    if command in ("HELLO", "STATUS", "MODE_GET", "BT_DIAGNOSTICS", "HID_DIAGNOSTICS", "CONTROLLERS", "BLOCKED_DEVICES"):
                        self.diagnostics.record("rx", line)
                    parsed = self._parse_line(line)
                    if not parsed or parsed[0] != request_id:
                        continue
                    _, status, payload = parsed
                    if status == "ERR":
                        raise RuntimeError(payload or "BlueBridge command failed")
                    if status != "OK":
                        raise RuntimeError("Unexpected BlueBridge response")
                    return payload
                raise TimeoutError("BlueBridge did not respond")
            except Exception:
                self.close()
                raise

    def request_json(self, command, *args, timeout=2.5):
        payload = self.request(command, *args, timeout=timeout)
        if not payload:
            return {}
        try:
            return json.loads(payload)
        except Exception:
            return {"value": payload}

    def sample_diagnostics(self):
        hello = self.request_json("HELLO")
        mode = self.request_json("MODE_GET") if hello.get("capabilities", {}).get("multi_controller_mode") else {"multi_controller": False, "max_connected": 1}
        selected = self.request_json("BT_DIAGNOSTICS")
        self.diagnostics.snapshot(selected, selected=True)
        connections = [selected]
        all_available = bool(hello.get("capabilities", {}).get("multi_controller_diagnostics")) or not mode.get("multi_controller")
        if mode.get("multi_controller") and all_available:
            connections = []
            for slot in range(max(1, min(int(mode.get("max_connected", 4)), 4))):
                value = self.request_json("BT_DIAGNOSTICS", slot)
                self.diagnostics.snapshot(value)
                connections.append(value)
        return {"mode": mode, "connections": connections, "all_connections_available": all_available}

    def diagnostic_report(self):
        extra = {}
        for key, work in (("adapter_status", self.status), ("connection_capture", self.sample_diagnostics), ("controllers", self.controllers), ("blocked_devices", self.blocked_devices)):
            try:
                extra[key] = work()
            except Exception as error:
                extra[key + "_error"] = str(error)
        if extra.get("adapter_status", {}).get("controller_connected"):
            try:
                hid = self.request_json("HID_DIAGNOSTICS", 0)
                total = int(hid.get("descriptor_length", 0))
                if not 0 <= total <= 8192:
                    raise ValueError("Invalid HID descriptor length")
                chunks = [hid.get("descriptor_hex", "")]
                for offset in range(128, total, 128):
                    chunk = self.request_json("HID_DIAGNOSTICS", offset)
                    if int(chunk.get("offset", -1)) != offset or int(chunk.get("descriptor_length", -1)) != total:
                        raise RuntimeError("HID descriptor changed while reading")
                    chunks.append(chunk.get("descriptor_hex", ""))
                hid["full_descriptor_hex"] = "".join(chunks)
                if len(bytes.fromhex(hid["full_descriptor_hex"])) != total:
                    raise RuntimeError("Incomplete HID descriptor")
                extra["hid"] = hid
            except Exception as error:
                extra["hid_error"] = str(error)
        return dict(self.diagnostics.report(), **extra)

    def status(self):
        try:
            hello = self.request_json("HELLO")
            status = self.request_json("STATUS")
            identity = bluebridge_identity(hello)
            self.hello = hello
            status.update(identity)
            status["firmware_id"] = hello["firmware_id"]
            status["detected"] = True
            status["port"] = self.path
            status["serial"] = self.info.get("serial", "")
            status["usb_product"] = self.info.get("product", "")
            status["protocol"] = hello.get("protocol", status.get("protocol"))
            status["config_schema"] = hello.get("config_schema")
            status["capabilities"] = hello.get("capabilities", {})
            if status["capabilities"].get("ds4_right_click"):
                try:
                    status["ds4_mouse"] = self.request_json("DS4_MOUSE_GET")
                except Exception as right_click_error:
                    status["ds4_mouse_error"] = str(right_click_error)
            # BLUEBRIDGE_TOUCH_MOUSE: optional firmware capability; older adapters remain usable.
            if status["capabilities"].get("touch_mouse"):
                try:
                    status["touch_mouse"] = self.request_json("TOUCH_MOUSE_GET")
                except Exception as mouse_error:
                    status["touch_mouse_error"] = str(mouse_error)
            if status["capabilities"].get("ds4_lightbar"):
                try:
                    status["lightbar"] = self.request_json("LIGHTBAR_GET")
                except Exception as lightbar_error:
                    status["lightbar_error"] = str(lightbar_error)
            if status["capabilities"].get("ds4_gyro"):
                try:
                    status["ds4_aim"] = self.request_json("DS4_AIM_GET")
                except Exception as gyro_error:
                    status["ds4_aim_error"] = str(gyro_error)
            self.adapter_name = hello.get("adapter_name") or "MC BlueBridge adapter"
            status["adapter_id"] = self.adapter_id
            status["adapter_name"] = self.adapter_name
            status["adapter_custom_name"] = hello.get("adapter_custom_name", "")
            return status
        except Exception as e:
            return {"detected": False, "connected": False, "message": str(e)}

    def controllers(self):
        return self.request_json("CONTROLLERS")

    def blocked_devices(self):
        return self.request_json("BLOCKED_DEVICES")

    def profiles(self):
        return self.request_json("PROFILES")

    def profile(self, index):
        return self.request_json("PROFILE_GET", int(index))

    def export_config(self):
        with self.lock:
            try:
                request_id = self._send("CONFIG_EXPORT")
                schema = None
                size = None
                checksum = None
                chunks = {}
                end = time.monotonic() + 8.0
                while time.monotonic() < end:
                    parsed = self._parse_line(self._readline(max(0.05, end - time.monotonic())))
                    if not parsed or parsed[0] != request_id:
                        continue
                    _, status, payload = parsed
                    if status == "ERR":
                        raise RuntimeError(payload or "BlueBridge export failed")
                    if status == "DATA_BEGIN":
                        fields = payload.split("|")
                        if len(fields) != 3:
                            raise RuntimeError("Invalid BlueBridge export header")
                        schema = int(fields[0])
                        size = int(fields[1])
                        checksum = int(fields[2])
                    elif status == "DATA":
                        fields = payload.split("|", 1)
                        if len(fields) != 2:
                            raise RuntimeError("Invalid BlueBridge export chunk")
                        chunks[int(fields[0])] = fields[1]
                    elif status == "DATA_END":
                        break
                if schema is None or size is None or checksum is None:
                    raise RuntimeError("Incomplete BlueBridge export")
                data = bytearray(size)
                written = 0
                for offset in sorted(chunks):
                    raw = bytes.fromhex(chunks[offset])
                    end_offset = offset + len(raw)
                    if offset != written or end_offset > size:
                        raise RuntimeError("Invalid BlueBridge export data")
                    data[offset:end_offset] = raw
                    written = end_offset
                if written != size:
                    raise RuntimeError("Incomplete BlueBridge export data")
                return {
                    "format": "MC-BLUEBRIDGE-CONFIG-1",
                    "schema": schema,
                    "size": size,
                    "checksum": checksum,
                    "data": base64.b64encode(bytes(data)).decode("ascii"),
                }
            except Exception:
                self.close()
                raise

    def import_config(self, package):
        if str(package.get("format", "")) != "MC-BLUEBRIDGE-CONFIG-1":
            raise ValueError("Unsupported BlueBridge configuration file")
        schema = int(package.get("schema", 0))
        size = int(package.get("size", 0))
        checksum = int(package.get("checksum", 0))
        try:
            data = base64.b64decode(str(package.get("data", "")), validate=True)
        except Exception:
            raise ValueError("Invalid BlueBridge configuration data")
        if len(data) != size:
            raise ValueError("BlueBridge configuration size does not match")
        self.request("CONFIG_IMPORT_BEGIN", schema, size, checksum, timeout=3.0)
        chunk_size = 128
        for offset in range(0, len(data), chunk_size):
            self.request("CONFIG_IMPORT_CHUNK", offset, data[offset:offset + chunk_size].hex().upper(), timeout=3.0)
        self.request("CONFIG_IMPORT_COMMIT", timeout=4.0)
        return True


class BlueBridgeRegistry:
    def __init__(self):
        self.lock = threading.RLock()
        self.managers = {}
        self.scanner = BlueBridgeManager()

    def inventory(self):
        with self.lock:
            present = {}
            for path, info in self.scanner.discover_all():
                adapter_id = BlueBridgeManager.identity(info)
                if adapter_id in present:
                    continue
                manager = self.managers.get(adapter_id)
                if manager is None:
                    manager = BlueBridgeManager(adapter_id)
                    self.managers[adapter_id] = manager
                if not manager.verified and not manager.status().get("detected"):
                    continue
                present[adapter_id] = (manager, info)
            return present

    def adapters(self):
        return [{"id": key, "name": manager.adapter_name, "edition": bluebridge_identity(manager.hello)["edition"], "label": bluebridge_identity(manager.hello)["label"], "serial": info.get("serial", ""), "port": info["path"]} for key, (manager, info) in self.inventory().items()]

    def resolve(self, adapter_id):
        present = self.inventory()
        with self.lock:
            if adapter_id:
                manager = self.managers.get(adapter_id)
                if manager is None or not manager.verified:
                    raise RuntimeError("Selected MC BlueBridge adapter is not available")
                return manager
            if len(present) != 1:
                raise RuntimeError("Select an MC BlueBridge adapter" if present else "MC BlueBridge not detected")
            return next(iter(present.values()))[0]

    def close(self):
        with self.lock:
            for manager in self.managers.values():
                manager.diagnostics.finish()
                with manager.lock:
                    manager.close()


bluebridge_registry = BlueBridgeRegistry()

BLUEBRIDGE_FIRMWARE_UPLOAD = "/media/fat/Scripts/.config/companion_remote/bluebridge_update.uf2"
BLUEBRIDGE_PRE_UPDATE_BACKUP = "/media/fat/Scripts/.config/companion_remote/MC-BlueBridge-Pre-Update.bbconfig"
BLUEBRIDGE_UF2_FAMILIES = {0xE48BFF57, 0xE48BFF59, 0xE48BFF5B}
BLUEBRIDGE_UF2_CODE_FAMILIES = {0xE48BFF59, 0xE48BFF5B}

import urllib.request
import urllib.error
import json
import re
import time
import threading

BLUEBRIDGE_RELEASE_URL = "https://api.github.com/repos/Anime0t4ku/MC-BlueBridge/releases"


def _lookup_bluebridge_release(installed="", opener=None, edition="full"):
    if edition not in BLUEBRIDGE_MODELS: raise ValueError("Invalid BlueBridge edition")
    asset_name = BLUEBRIDGE_MODELS[edition]["asset"]
    opener = opener or urllib.request.urlopen
    candidates = []
    stable_only = bool(installed and version_key(installed)[3])
    try:
        for page in range(1, 21):
            request = urllib.request.Request(BLUEBRIDGE_RELEASE_URL + "?per_page=100&page=" + str(page), headers={"User-Agent": "MiSTer-Companion-BlueBridge", "Accept": "application/vnd.github+json"})
            with opener(request, timeout=15) as response:
                releases = json.load(response)
            if not isinstance(releases, list):
                return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
            for release in releases:
                if release.get("draft"):
                    continue
                try:
                    key = version_key(release.get("tag_name", ""))
                except ValueError:
                    continue
                if stable_only and (not key[3] or release.get("prerelease")):
                    continue
                for asset in release.get("assets", []):
                    url = asset.get("browser_download_url", "")
                    if asset.get("name") == asset_name and url.startswith("https://github.com/Anime0t4ku/MC-BlueBridge/releases/download/") and 0 < int(asset.get("size", 0)) <= 8 * 1024 * 1024:
                        candidates.append((key, release, asset))
                        break
            if len(releases) < 100:
                break
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
        return {"available": False, "state": "error", "message": "Unable to check for updates. Please try again later."}
    except (OSError, ValueError, urllib.error.URLError):
        return {"available": False, "state": "error", "message": "Unable to check for updates. Please try again later."}
    if not candidates:
        return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
    stable = [c for c in candidates if c[0][3] and not c[1].get("prerelease")]
    key, release, asset = max((stable or candidates) if not installed else candidates, key=lambda c: c[0])
    return {"edition": edition, "asset": asset_name, "available": True, "version": release["tag_name"].lstrip("v"), "url": asset["browser_download_url"], "size": asset["size"], "update_available": not installed or key > version_key(installed)}

def download_bluebridge_release(info):
    if not info.get("available") or not info.get("url", "").startswith("https://github.com/Anime0t4ku/MC-BlueBridge/releases/download/"):
        raise ValueError("No firmware release available")
    request = urllib.request.Request(info["url"], headers={"User-Agent": "MiSTer-Companion-BlueBridge"})
    with urllib.request.urlopen(request, timeout=60) as response:
        data = response.read(8 * 1024 * 1024 + 1)
    if not data or len(data) > 8 * 1024 * 1024 or len(data) != info["size"]:
        raise ValueError("Incomplete or oversized firmware download")
    return data

_release_cache = {}
_release_cache_lock = threading.RLock()

def bluebridge_release(installed="", opener=None, force=False, edition="full"):
    cache_key = (installed, edition)
    if opener is not None:
        return _lookup_bluebridge_release(installed, opener, edition)
    with _release_cache_lock:
        entry = _release_cache.get(cache_key)
        if not force and entry and time.monotonic() < entry[0]:
            return dict(entry[1])
        info = _lookup_bluebridge_release(installed, edition=edition)
        _release_cache[cache_key] = (time.monotonic() + (300 if info.get("available") else 60), info)
        return dict(info)

def supports_dualsense(firmware):
    try:
        return version_key(firmware) >= version_key('1.1.0')
    except ValueError:
        return False


PS3_OUTPUT_MODE = 8


def supports_ps3_output(data):
    if not bluebridge_feature(data, 'output_selection'):
        return False
    try:
        return version_key(data.get('firmware')) >= version_key('2.3.0')
    except ValueError:
        return False


OUTPUT_NAMES = {
    1: 'MiSTer', 2: 'X-Input (BlueBridge)', 3: 'Generic HID',
    4: 'Nintendo Switch', 5: 'Xbox 360', 6: 'DualSense',
    7: 'X-Input (X360)', PS3_OUTPUT_MODE: 'PS3 (DualShock 3)',
}
USB_MANAGEMENT_WARNING = (
    'On some devices, this mode may lose the USB serial connection, so BlueBridge '
    'management will be unavailable. Hold BOOTSEL for 5 seconds to disconnect all '
    'controllers and return to MiSTer mode. Saved output overrides are preserved '
    'and apply again when the controller reconnects. Continue?'
)

PS3_MANAGEMENT_WARNING = (
    'PS3 (DualShock 3) output disables USB management and uses a single controller. Configure and pair the '
    'adapter before switching. Hold BOOTSEL for 5 seconds to disconnect all '
    'controllers and return to MiSTer mode. Saved output overrides are preserved '
    'and apply again when the controller reconnects. Continue?'
)


def validate_output_mode(manager, mode):
    if type(mode) is not int or mode not in OUTPUT_NAMES:
        raise ValueError('Invalid output mode')
    hello = manager.request_json('HELLO')
    if is_bluebridge_lite(hello) and mode != 1:
        raise ValueError('BlueBridge Lite supports MiSTer output only')
    if mode == 7 and not hello.get('capabilities', {}).get('native_xinput_modes'):
        raise ValueError('X-Input (X360) requires BlueBridge firmware v2.0.0 or later.')
    if mode == 6 and not supports_dualsense(hello.get('firmware')):
        raise ValueError('DualSense requires BlueBridge firmware v1.1.0 or later.')
    if mode == PS3_OUTPUT_MODE and not supports_ps3_output(hello):
        raise ValueError('PS3 (DualShock 3) requires BlueBridge Full firmware v2.3.0 or later.')
    return mode


def save_controller_output(manager, payload):
    if not isinstance(payload, dict):
        raise ValueError('Invalid controller output settings')
    for key, maximum in (('index', 7), ('id', 4294967295), ('mode', PS3_OUTPUT_MODE)):
        value = payload.get(key)
        if type(value) is not int or not 0 <= value <= maximum:
            raise ValueError('Invalid controller output ' + key)
    if not manager.request_json('HELLO').get('capabilities', {}).get('controller_output_override'):
        raise ValueError('Controller output overrides require BlueBridge firmware v2.0.0 or later.')
    if payload['mode']:
        validate_output_mode(manager, payload['mode'])
    return manager.request_json('CONTROLLER_OUTPUT_SET', payload['index'], payload['id'], payload['mode'])


def _version_tuple(value):
    return version_key(value)

def _uf2_info(data):
    return inspect_bluebridge_uf2(data)

def save_controller_model(manager, payload):
    if not isinstance(payload, dict):
        raise ValueError('Invalid controller model settings')
    for key, maximum in (('index', 7), ('id', 4294967295), ('model', 1)):
        value = payload.get(key)
        if type(value) is not int or not 0 <= value <= maximum:
            raise ValueError('Invalid controller model ' + key)
    if not bluebridge_feature(manager.request_json('HELLO'), 'controller_model_override'):
        raise ValueError('Controller model selection requires BlueBridge firmware v2.1.1 or later.')
    current = manager.request_json('CONTROLLER_MODEL_GET', payload['index'])
    if current.get('id') != payload['id']:
        raise ValueError('The selected controller changed. Refresh controllers and try again.')
    if payload['model'] and current.get('model_override_available') is not True:
        raise ValueError('Controller model selection is available only for generic X-Input or D-Input devices.')
    return manager.request_json('CONTROLLER_MODEL_SET', payload['index'], payload['id'], payload['model'])


def _inspect_bluebridge_firmware(data, bluebridge):
    return inspect_connected_bluebridge_firmware(data, bluebridge.status())

def _manager_release(manager, force=False):
    status = manager.status()
    if not status.get('detected'):
        raise RuntimeError('Connect a BlueBridge adapter before downloading firmware')
    return bluebridge_release(status.get('firmware', ''), force=force, edition=bluebridge_identity(status)['edition'])


def _find_boot_device(usb_path, firmware, serial):
    if not usb_path or not normalized_usb_serial(serial):
        raise RuntimeError('Cannot verify the selected adapter physical USB identity')
    matches = []
    for node in sorted(glob.glob('/sys/class/block/*')):
        identity = linux_usb_identity(os.path.join(node, 'device'))
        candidate = dict(identity, verified=True, family=firmware['family'])
        if identity.get('usb_path') != usb_path or not boot_target_matches_adapter(candidate, {'usb_path': usb_path, 'usb_serial': serial}, firmware):
            continue
        device = '/dev/' + os.path.basename(node)
        try:
            label = subprocess.check_output(['blkid', '-s', 'LABEL', '-o', 'value', device], stderr=subprocess.DEVNULL, text=True).strip()
            expected_label = 'RPI-RP2' if firmware['family'] == 'RP2040' else 'RP2350'
            if label == expected_label: matches.append(device)
        except (OSError, subprocess.SubprocessError):
            pass
    if len(matches) > 1:
        raise RuntimeError('Ambiguous BOOTSEL device; firmware was not written')
    return matches[0] if matches else None

def _mounted_path(device):
    real = os.path.realpath(device)
    try:
        with open("/proc/mounts", "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                fields = line.split()
                if len(fields) >= 2 and os.path.realpath(fields[0]) == real:
                    return fields[1], False
    except Exception:
        pass
    mountpoint = "/tmp/mc_bluebridge_bootsel_" + os.path.basename(real)
    os.makedirs(mountpoint, exist_ok=True)
    result = subprocess.run(["mount", device, mountpoint], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if result.returncode != 0:
        raise RuntimeError((result.stderr or "Unable to mount BOOTSEL update volume").strip())
    return mountpoint, True

def _wait_for_bluebridge(bluebridge, timeout=60.0, stable_reads=3):
    end = time.monotonic() + timeout
    last = None
    stable = 0
    latest = None
    while time.monotonic() < end:
        try:
            status = bluebridge.status()
            if status.get("detected"):
                latest = status
                stable += 1
                if stable >= stable_reads:
                    return latest
            else:
                stable = 0
                last = status.get("message")
        except Exception as e:
            stable = 0
            last = str(e)
        time.sleep(0.75)
    return None

def _retry_bluebridge_action(bluebridge, action, timeout=15.0):
    end = time.monotonic() + timeout
    last = None
    while time.monotonic() < end:
        try:
            return action()
        except Exception as e:
            last = str(e)
            bluebridge.close()
            time.sleep(1.0)
    raise RuntimeError(last or "BlueBridge did not respond")

def _reset_bluebridge_configuration(bluebridge):
    _retry_bluebridge_action(bluebridge, lambda: bluebridge.request("FORGET_ALL", timeout=4.0))
    try:
        bluebridge.request("CONFIG_RESET", timeout=2.0)
    except Exception:
        pass
    try:
        bluebridge.request("PAIR_STOP", timeout=2.0)
    except Exception:
        pass
    bluebridge.close()
    status = _wait_for_bluebridge(bluebridge, timeout=30.0, stable_reads=2)
    if status is None:
        raise RuntimeError("BlueBridge did not return after configuration reset")
    controllers = _retry_bluebridge_action(bluebridge, lambda: bluebridge.controllers(), timeout=10.0)
    if controllers.get("controllers"):
        raise RuntimeError("BlueBridge returned, but stored controllers are still present")
    return status

def _install_bluebridge_firmware(bluebridge, settings_mode):
    if settings_mode not in ("preserve", "reset"):
        raise ValueError("Invalid configuration option")
    with open(bluebridge.firmware_upload, "rb") as f:
        data = f.read()
    info = _inspect_bluebridge_firmware(data, bluebridge)
    if settings_mode == "preserve":
        backup = bluebridge.export_config()
        os.makedirs(os.path.dirname(bluebridge.pre_update_backup), exist_ok=True)
        with open(bluebridge.pre_update_backup, "w", encoding="utf-8") as f:
            json.dump(backup, f, indent=2)
            f.flush()
            os.fsync(f.fileno())
    usb_path = bluebridge.info.get("usb_path")
    if not usb_path:
        raise RuntimeError("Unable to identify the selected adapter USB port")
    adapter_usb = dict(bluebridge.info)
    adapter_usb['usb_serial'] = adapter_usb.get('serial', '')
    if not normalized_usb_serial(adapter_usb['usb_serial']):
        raise RuntimeError('Cannot verify adapter USB identity; firmware was not written')
    bluebridge.request("REBOOT_BOOTSEL", timeout=3.0)
    bluebridge.close()
    device = None
    end = time.monotonic() + 12.0
    while time.monotonic() < end and not device:
        device = _find_boot_device(usb_path, info, adapter_usb["usb_serial"])
        if not device:
            time.sleep(0.25)
    if not device:
        raise RuntimeError("The selected adapter was not verified in BOOTSEL mode; firmware was not written")
    mountpoint, mounted_here = _mounted_path(device)
    try:
        target = read_boot_target(mountpoint)
        if not boot_target_matches_adapter(target, adapter_usb, info):
            raise RuntimeError('BOOTSEL device does not match the selected adapter; firmware was not written')
        write_boot_firmware(data, target, info)

    finally:
        if mounted_here:
            time.sleep(0.5)
            subprocess.run(["umount", mountpoint], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    status = _wait_for_bluebridge(bluebridge)
    result = {"version": info["version"], "previous_version": info["current_version"], "configuration": settings_mode, "state": "success", "message": "Firmware updated successfully"}
    if status is None:
        result["state"] = "verification_timeout"
        result["message"] = "Firmware was transferred successfully, but BlueBridge did not return in time for verification. Refresh this page after BlueBridge reconnects."
    elif bluebridge_identity(status)["edition"] != info["edition"] or _version_tuple(status.get("firmware", "0.0.0")) != _version_tuple(info["version"]):
        result["state"] = "verification_warning"
        result["message"] = "Firmware was transferred, but BlueBridge reported v%s instead of v%s." % (status.get("firmware", "unknown"), info["version"])
    else:
        if settings_mode == "reset":
            try:
                _reset_bluebridge_configuration(bluebridge)
                result["message"] = "Firmware updated successfully and configuration reset"
            except Exception as e:
                result["state"] = "configuration_warning"
                result["message"] = "Firmware v%s is installed, but the requested configuration step could not be confirmed: %s" % (info["version"], str(e))
    try:
        os.unlink(bluebridge.firmware_upload)
    except Exception:
        pass
    return result

def response(ok=True, response_type="result", message="", version=DAEMON_VERSION, **extra):
    result = {
        "ok": ok,
        "type": response_type,
        "message": message,
        "version": version,
    }
    result.update(extra)
    return result


def handle_command(command):
    command_type = str(command.get("type", "")).lower().strip()

    if command_type in ("ping", "status"):
        return response(True, "status", "MiSTer Companion Remote daemon is running")

    if command_type == "system":
        system_command = str(command.get("command", "")).lower().strip()

        if system_command in ("release_all", "release-all"):
            state.release_all()
            return response(True, "system", "Released all inputs")

        if system_command in ("soft_reboot", "soft-reboot", "return_home", "return-home"):
            state.release_all()

            def return_home():
                time.sleep(0.20)
                os.system('sync; echo "load_core /media/fat/menu.rbf" > /dev/MiSTer_cmd')

            threading.Thread(target=return_home, daemon=True).start()
            return response(True, "system", "Returning to MiSTer Home")

        if system_command in ("cold_reboot", "cold-reboot", "reboot"):
            state.release_all()

            def cold_reboot():
                time.sleep(0.35)
                subprocess.Popen(
                    "sync; /sbin/reboot >/dev/null 2>&1",
                    shell=True,
                    close_fds=True,
                )

            threading.Thread(target=cold_reboot, daemon=True).start()
            return response(True, "system", "Cold reboot requested")

        return response(False, "error", "Unknown system command")

    if command_type in ("screenshot", "screen"):
        png = capture_screenshot()
        return response(True, "screenshot", "Screenshot captured", url="/api/screenshot", bytes=len(png))

    if command_type in ("games", "game"):
        action = str(command.get("action", "")).lower().strip()
        if action in ("systems", "list_systems", "list-systems"):
            return response(True, "games", "OK", systems=list_systems())
        if action in ("list", "browse", "search"):
            system = str(command.get("system", "")).strip()
            query = str(command.get("query", "") or command.get("q", "")).strip()
            return response(True, "games", "OK", games=list_games(system, query))
        if action in ("launch", "start"):
            system = str(command.get("system", "")).strip()
            path = str(command.get("path", "")).strip()
            target = launch_game(system, path)
            return response(True, "games", "Launch requested", system=system, path=path, target=target)
        return response(False, "error", "Unknown game action")

    if command_type in ("scripts", "script"):
        action = str(command.get("action", "")).lower().strip()
        if action in ("list", "browse"):
            return response(True, "scripts", "OK", scripts=list_scripts(), status=script_status())
        if action in ("status", "active"):
            return response(True, "scripts", "OK", status=script_status())
        if action in ("launch", "start", "run"):
            info = launch_script(command.get("path", ""))
            return response(True, "scripts", "Script launched", status=info)
        if action in ("stop", "kill"):
            stopped = stop_script()
            return response(True, "scripts", "Script stopped" if stopped else "No script was running", status=script_status())
        if action in ("console", "open_console", "open-console"):
            return response(True, "scripts", "Script console opened", status=open_script_console())
        if action in ("close_console", "close-console"):
            return response(True, "scripts", "Returned from script console", status=close_script_console())
        return response(False, "error", "Unknown script action")

    if command_type == "keyboard":
        key = str(command.get("key", "")).upper().strip()
        action = command.get("action", "")

        if key not in KEY_CODES:
            return response(False, "error", "Unknown keyboard key: %s" % key)

        run_action(action, lambda down: state.keyboard_key(KEY_CODES[key], down))
        return response(True, "keyboard", "OK")

    if command_type == "controller":
        control = str(command.get("control", "")).lower().strip()
        name = str(command.get("name", "") or command.get("button", "")).lower().strip()
        action = command.get("action", "")

        if control == "dpad" or name in ("up", "down", "left", "right"):
            run_action(action, lambda down: state.set_dpad(name, down))
            return response(True, "controller", "OK")

        if name not in CONTROLLER_BUTTONS:
            return response(False, "error", "Unknown controller button: %s" % name)

        run_action(action, lambda down: state.controller_button(CONTROLLER_BUTTONS[name], down))
        return response(True, "controller", "OK")

    return response(False, "error", "Unknown command type: %s" % command_type)


def read_exact(sock, size):
    data = b""

    while len(data) < size:
        chunk = sock.recv(size - len(data))

        if not chunk:
            raise ConnectionError("socket closed")

        data += chunk

    return data


def read_ws_frame(sock):
    header = read_exact(sock, 2)
    b1, b2 = header[0], header[1]

    opcode = b1 & 0x0F
    masked = b2 & 0x80
    length = b2 & 0x7F

    if length == 126:
        length = struct.unpack(">H", read_exact(sock, 2))[0]
    elif length == 127:
        length = struct.unpack(">Q", read_exact(sock, 8))[0]

    mask = b""

    if masked:
        mask = read_exact(sock, 4)

    payload = read_exact(sock, length) if length else b""

    if masked:
        payload = bytes(payload[i] ^ mask[i % 4] for i in range(len(payload)))

    return opcode, payload


def send_ws_frame(sock, payload):
    if isinstance(payload, str):
        payload = payload.encode("utf-8")

    header = bytearray()
    header.append(0x81)

    length = len(payload)

    if length < 126:
        header.append(length)
    elif length <= 65535:
        header.append(126)
        header.extend(struct.pack(">H", length))
    else:
        header.append(127)
        header.extend(struct.pack(">Q", length))

    sock.sendall(bytes(header) + payload)


def send_json(sock, payload):
    send_ws_frame(sock, json.dumps(payload))


def websocket_accept(key):
    value = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    digest = hashlib.sha1(value.encode("utf-8")).digest()
    return base64.b64encode(digest).decode("ascii")


def _read_http_request(sock):
    data = b""
    while b"\r\n\r\n" not in data and len(data) < 131072:
        chunk = sock.recv(4096)
        if not chunk:
            break
        data += chunk
    head, sep, body = data.partition(b"\r\n\r\n")
    text = head.decode("iso-8859-1", errors="ignore")
    lines = text.split("\r\n")
    if not lines or len(lines[0].split()) < 2:
        return "", "", {}, b""
    first = lines[0].split()
    method, target = first[0].upper(), first[1]
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            key, value = line.split(":", 1)
            headers[key.lower().strip()] = value.strip()
    try:
        content_length = int(headers.get("content-length", "0"))
    except Exception:
        content_length = 0
    while len(body) < content_length:
        chunk = sock.recv(min(4096, content_length - len(body)))
        if not chunk:
            break
        body += chunk
    return method, target, headers, body[:content_length]


def _json_http(sock, payload, status="200 OK"):
    send_http(sock, status, "application/json; charset=utf-8", json.dumps(payload).encode("utf-8"))


# BLUEBRIDGE_DS4_GYRO
def save_pointer_settings(bluebridge,payload):
    aim=payload.get("ds4_aim")
    if aim is None:return bluebridge.request_json("TOUCH_MOUSE_SET",int(payload["enabled"]))
    if not bluebridge.request_json("HELLO").get("capabilities",{}).get("ds4_gyro"):
        raise ValueError("This firmware does not advertise DS4 gyro support")
    if not isinstance(aim,dict) or type(aim.get("enabled")) is not bool:
        raise ValueError("Invalid DS4 gyro settings")
    for name,low,high in [("sensitivity",1,200),("activation",0,2),("flags",0,7),("pause_button",0,255)]:
        value=aim.get(name)
        if type(value) is not int or value<low or value>high:raise ValueError("Invalid DS4 gyro "+name)
    if aim["pause_button"]>13 and aim["pause_button"]!=255:raise ValueError("Invalid DS4 pause button")
    return bluebridge.request_json("DS4_AIM_SET",int(aim["enabled"]),aim["sensitivity"],aim["activation"],aim["flags"],aim["pause_button"],int(payload["enabled"]))

# BLUEBRIDGE_DS4_LIGHTBAR
def lightbar_rgb(value):
    if not isinstance(value,list) or len(value)!=3 or any(type(v) is not int or v<0 or v>255 for v in value):
        raise ValueError("A colour must contain three whole numbers from 0 to 255")
    return value
def save_lightbar_palette(bluebridge,payload):
    if not isinstance(payload,dict):raise ValueError("Invalid colour settings")
    theme=payload.get("theme");players=payload.get("players")
    if type(theme) is not int or theme<0 or theme>2:raise ValueError("Invalid colour theme")
    if not isinstance(players,list) or len(players)!=4:raise ValueError("Four player colours are required")
    colours=[lightbar_rgb(rgb) for rgb in players]
    expected={1:[[0,0,64],[64,32,0]],2:[[64,0,0],[0,64,0]]}
    if theme and colours[:2]!=expected[theme]:raise ValueError("Theme colours changed; select Custom")
    bluebridge.request("LIGHTBAR_PALETTE_SET",theme,*[v for rgb in colours for v in rgb])
    return bluebridge.request_json("LIGHTBAR_GET")
def save_lightbar_controller(bluebridge,payload):
    if not isinstance(payload,dict):raise ValueError("Invalid controller colour settings")
    for name,maximum in [("index",7),("id",4294967295),("player",4)]:
        value=payload.get(name)
        if type(value) is not int or value<0 or value>maximum:raise ValueError("Invalid controller "+name)
    if type(payload.get("custom_enabled")) is not bool:raise ValueError("Invalid custom colour choice")
    rgb=lightbar_rgb(payload.get("rgb"))
    bluebridge.request("LIGHTBAR_SET",payload["index"],payload["id"],payload["player"],int(payload["custom_enabled"]),*rgb)
    return bluebridge.request_json("LIGHTBAR_GET")

# BLUEBRIDGE_DS4_RIGHT_CLICK_V1
def save_ds4_mouse_settings(bluebridge,payload):
    if not isinstance(payload,dict) or type(payload.get("right_click")) is not bool:
        raise ValueError("right_click must be a boolean")
    if not bluebridge.request_json("HELLO").get("capabilities",{}).get("ds4_right_click"):
        raise ValueError("This firmware does not support the right-click option")
    bluebridge.request("DS4_MOUSE_SET",int(payload["right_click"]))
    return bluebridge.request_json("DS4_MOUSE_GET")

# MC Control extension. This module is injected into the existing generated
# Python daemon. It never uses the legacy RemoteState controller or keyboard.
MC_CONTROL_VERSION = 1
MC_CONTROL_BUTTONS = (
    304, 305, 307, 308, 310, 311, 312, 313, 314, 315, 317, 318, 316
)
MC_CONTROL_AXES = (0, 1, 3, 4)
MC_CONTROL_MASK = (1 << 17) - 1
MC_CONTROL_PHYS_IOCTL = 0x40000000 | (struct.calcsize("P") << 16) | (0x55 << 8) | 108
mc_control_lock = threading.Lock()
mc_control_ids = set()


class MCControlPad:
    def __init__(self, device_id):
        if not isinstance(device_id, str) or not re.fullmatch(
                r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", device_id):
            raise ValueError("Invalid MC Control identity")
        self.device_id = device_id
        self.dev = None
        self.closed = False
        self.buttons = 0
        self.axes = [0, 0, 0, 0]
        self.hat = [0, 0]
        with mc_control_lock:
            if device_id in mc_control_ids or len(mc_control_ids) >= 4:
                raise ValueError("MC Control controller already active or limit reached")
            mc_control_ids.add(device_id)
        try:
            self.dev = UInputDevice("MC Control")
            # Stable input type and per-handheld physical identifier. Unlike
            # the old virtual controller, the D-pad is a real gamepad hat.
            try:
                fcntl.ioctl(self.dev.fd, MC_CONTROL_PHYS_IOCTL,
                            ("mc-control/" + device_id + "\0").encode("ascii"))
            except OSError:
                # Vendor/product/name remain stable on older uinput kernels.
                pass
            self.dev.enable_ev(EV_KEY)
            self.dev.enable_ev(EV_ABS)
            for code in MC_CONTROL_BUTTONS:
                self.dev.enable_key(code)
            ranges = {code: (-32767, 32767) for code in MC_CONTROL_AXES}
            ranges.update({16: (-1, 1), 17: (-1, 1)})
            for code in ranges:
                self.dev.enable_abs(code)
            self.dev.create(0x4D43, 0x0003, ranges)
        except Exception:
            self.close()
            raise

    def apply(self, buttons, axes):
        # Validate the whole snapshot before making any change. Booleans are
        # deliberately excluded even though Python considers them integers.
        if type(buttons) is not int or buttons < 0 or buttons > MC_CONTROL_MASK:
            raise ValueError("Invalid MC Control buttons")
        if not isinstance(axes, list) or len(axes) != 4 or any(
                type(x) is not int or x < -32767 or x > 32767 for x in axes):
            raise ValueError("Invalid MC Control axes")
        for bit, code in enumerate(MC_CONTROL_BUTTONS):
            if (self.buttons ^ buttons) & (1 << bit):
                self.dev.key(code, bool(buttons & (1 << bit)))
        for i, code in enumerate(MC_CONTROL_AXES):
            if axes[i] != self.axes[i]:
                self.dev.abs(code, axes[i])
        # Snapshot bits 13/14/15/16: up/down/left/right.
        hat = [int(bool(buttons & (1 << 16))) - int(bool(buttons & (1 << 15))),
               int(bool(buttons & (1 << 14))) - int(bool(buttons & (1 << 13)))]
        for i in range(2):
            if hat[i] != self.hat[i]:
                self.dev.abs(16 + i, hat[i])
        self.buttons = buttons
        self.axes = list(axes)
        self.hat = hat

    def close(self):
        if self.closed:
            return
        self.closed = True
        try:
            if self.dev:
                try:
                    self.apply(0, [0, 0, 0, 0])
                finally:
                    self.dev.destroy()
                    self.dev = None
        finally:
            with mc_control_lock:
                mc_control_ids.discard(self.device_id)


def mc_read_exact(sock, length, deadline):
    out = bytearray()
    while len(out) < length:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("MC Control heartbeat timeout")
        sock.settimeout(remaining)
        chunk = sock.recv(length - len(out))
        if not chunk:
            raise ConnectionError("MC Control disconnected")
        out.extend(chunk)
    return bytes(out)


def mc_read_frame(sock, deadline):
    b1, b2 = mc_read_exact(sock, 2, deadline)
    opcode = b1 & 0x0F
    if b1 & 0xF0 != 0x80 or not b2 & 0x80 or opcode not in (1, 8, 9, 10):
        raise ValueError("Unsupported MC Control WebSocket frame")
    length = b2 & 0x7f
    if length == 126:
        length = struct.unpack(">H", mc_read_exact(sock, 2, deadline))[0]
    elif length == 127:
        raise ValueError("MC Control frame too large")
    if length > 4096 or (opcode != 1 and length > 125):
        raise ValueError("MC Control frame too large")
    mask = mc_read_exact(sock, 4, deadline)
    raw = mc_read_exact(sock, length, deadline)
    return opcode, bytes(b ^ mask[i % 4] for i, b in enumerate(raw))


def handle_mc_control(sock, headers):
    pad = None
    try:
        key = headers.get("sec-websocket-key")
        if not key:
            sock.sendall(b"HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
            return
        accept = websocket_accept(key)
        sock.sendall(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n"
                      "Connection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept).encode("ascii"))
        sock.settimeout(3)
        send_json(sock, response(True, "hello", "MiSTer Companion Remote MC Control connected",
                                 mc_control=MC_CONTROL_VERSION))
        deadline = time.monotonic() + 3.0
        while running:
            opcode, payload = mc_read_frame(sock, deadline)
            if opcode == 8:
                break
            if opcode == 9:
                sock.sendall(bytes([0x8A, len(payload)]) + payload)
                continue
            if opcode != 1:
                continue
            command = json.loads(payload.decode("utf-8"))
            if not isinstance(command, dict) or command.get("type") != "mc_control":
                raise ValueError("MC Control endpoint only accepts MC Control commands")
            action = command.get("action")
            if action == "open" and pad is None:
                pad = MCControlPad(command.get("device_id"))
            elif action == "state" and pad is not None:
                pad.apply(command.get("buttons"), command.get("axes"))
            elif action == "close" and pad is not None:
                pad.close()
                pad = None
                send_json(sock, response(True, "mc_control", "Controller disconnected"))
                break
            else:
                raise ValueError("Invalid MC Control controller operation")
            deadline = time.monotonic() + 3.0
            send_json(sock, response(True, "mc_control", "OK"))
    except (OSError, ValueError, TimeoutError, ConnectionError):
        # Either endpoint failure or an expired heartbeat destroys only this
        # session's controller, never the existing remote's pressed keys.
        pass
    finally:
        if pad is not None:
            try:
                pad.close()
            except Exception:
                pass


def handle_client(sock, address, path):
    mc_client = False
    try:
        method, target, headers, request_body = _read_http_request(sock)
        if not target:
            return
        parsed = urllib.parse.urlsplit(target)
        request_path = parsed.path
        query = urllib.parse.parse_qs(parsed.query, keep_blank_values=True)

        if request_path == path + "/mc-control":
            mc_client = True
            handle_mc_control(sock, headers)
            return

        if request_path == "/status":
            _json_http(sock, response(True, "status", "MiSTer Companion Remote daemon is running"))
            return
        if request_path in ("/", "/index.html"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", HOME_HTML)
            return
        if request_path in ("/controller", "/controller/"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", CONTROLLER_HTML)
            return
        if request_path in ("/keyboard", "/keyboard/"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", KEYBOARD_HTML)
            return
        if request_path in ("/games", "/games/"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", GAMES_HTML)
            return
        if request_path in ("/scripts", "/scripts/"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", SCRIPTS_HTML)
            return
        if request_path in ("/bluebridge", "/bluebridge/"):
            send_http(sock, "200 OK", "text/html; charset=utf-8", BLUEBRIDGE_HTML)
            return
        if request_path == "/assets/logo.png" or request_path == "/favicon.ico":
            send_http(sock, "200 OK", "image/png", LOGO_PNG, ["Cache-Control: public, max-age=86400"])
            return

        if request_path == "/api/bluebridge/adapters":
            try:
                _json_http(sock, response(True, "bluebridge", "OK", adapters=bluebridge_registry.adapters()))
            except Exception as e:
                _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
            return
        if request_path.startswith("/api/bluebridge/"):
            try:
                bluebridge = bluebridge_registry.resolve(headers.get("x-bluebridge-adapter", "") or query.get("adapter_id", [""])[0])
            except Exception as e:
                if request_path == "/api/bluebridge/status":
                    _json_http(sock, response(True, "bluebridge", "OK", status={"detected": False, "connected": False, "message": str(e)}))
                else:
                    _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                return
            with bluebridge.lock:
                restricted = {'/api/bluebridge/profile/tuning':'profile_tuning', '/api/bluebridge/profile/macro':'macros', '/api/bluebridge/mode':'multi_controller_mode', '/api/bluebridge/controllers/output':'controller_output_override'}
                if method == 'POST' and request_path in restricted:
                    if not bluebridge_feature(bluebridge.request_json('HELLO'), restricted[request_path]):
                        _json_http(sock, response(False, 'error', 'This feature is not available on the connected BlueBridge adapter'), '400 Bad Request')
                        return
                if request_path in ("/api/bluebridge/diagnostics", "/api/bluebridge/diagnostics/start", "/api/bluebridge/diagnostics/stop", "/api/bluebridge/diagnostics/report"):
                    required = "POST" if request_path.endswith(("/start", "/stop")) else "GET"
                    if method != required:
                        _json_http(sock, response(False, "error", required + " required"), "405 Method Not Allowed")
                        return
                    if request_path.endswith("/start"):
                        bluebridge.diagnostics.start(bluebridge)
                    elif request_path.endswith("/stop"):
                        bluebridge.diagnostics.finish()
                    if request_path.endswith("/report"):
                        _json_http(sock, response(True, "bluebridge", "OK", report=bluebridge.diagnostic_report()))
                    else:
                        _json_http(sock, response(True, "bluebridge", "OK", diagnostics=bluebridge.diagnostics.summary()))
                    return
                if request_path == "/api/bluebridge/adapter/rename":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        if not bluebridge.request_json("HELLO").get("capabilities", {}).get("adapter_rename"):
                            raise RuntimeError("Adapter naming requires newer BlueBridge firmware")
                        name = str(payload.get("name", "")).strip()
                        if len(name.encode("utf-8")) > 31 or any(c in name for c in ("|", "\r", "\n")):
                            raise ValueError("Adapter name must be 31 bytes or fewer and contain no line breaks or |")
                        bluebridge.request("ADAPTER_RENAME", name)
                        bluebridge.adapter_name = name or "MC BlueBridge adapter"
                        bluebridge.close()
                        _json_http(sock, response(True, "bluebridge", "Adapter name saved"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/status":
                    _json_http(sock, response(True, "bluebridge", "OK", status=bluebridge.status()))
                    return
                if request_path == "/api/bluebridge/firmware/releases":
                    try:
                        info = _manager_release(bluebridge, force=query.get("force", [""])[0] == "1")
                        _json_http(sock, response(True, "bluebridge", "OK", release=info))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/firmware/download":
                    try:
                        if method != "POST":
                            raise ValueError("POST required")
                        info = _manager_release(bluebridge)
                        data = download_bluebridge_release(info)
                        firmware = _inspect_bluebridge_firmware(data, bluebridge)
                        if version_key(firmware["version"]) != version_key(info["version"]):
                            raise ValueError("Firmware does not match release tag")
                        os.makedirs(os.path.dirname(bluebridge.firmware_upload), exist_ok=True)
                        with open(bluebridge.firmware_upload, "wb") as f:
                            f.write(data)
                            f.flush()
                            os.fsync(f.fileno())
                        _json_http(sock, response(True, "bluebridge", "Firmware validated", firmware=firmware))
                    except Exception as e:
                        try:
                            os.unlink(bluebridge.firmware_upload)
                        except OSError:
                            pass
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/firmware/inspect":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        if not request_body or len(request_body) > 8 * 1024 * 1024:
                            raise ValueError("Firmware file is empty or too large")
                        info = _inspect_bluebridge_firmware(request_body, bluebridge)
                        os.makedirs(os.path.dirname(bluebridge.firmware_upload), exist_ok=True)
                        with open(bluebridge.firmware_upload, "wb") as f:
                            f.write(request_body)
                            f.flush()
                            os.fsync(f.fileno())
                        _json_http(sock, response(True, "bluebridge", "Firmware validated", firmware=info))
                    except Exception as e:
                        try:
                            os.unlink(bluebridge.firmware_upload)
                        except Exception:
                            pass
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/firmware/install":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        result = _install_bluebridge_firmware(bluebridge, str(payload.get("configuration", "preserve")))
                        _json_http(sock, response(True, "bluebridge", "Firmware updated", firmware=result))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/firmware/cancel":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        os.unlink(bluebridge.firmware_upload)
                    except Exception:
                        pass
                    _json_http(sock, response(True, "bluebridge", "Firmware update cancelled"))
                    return
                if request_path == "/api/bluebridge/controllers":
                    try:
                        _json_http(sock, response(True, "bluebridge", "OK", controllers=bluebridge.controllers()))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/controllers/rename":
                    try:
                        if method != "POST":
                            raise ValueError("POST required")
                        if not bluebridge.request_json("HELLO").get("capabilities", {}).get("controller_rename"):
                            raise ValueError("Update firmware to rename controllers")
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        name = str(payload.get("name", "")).strip()
                        if len(name.encode("utf-8")) > 31:
                            raise ValueError("Controller name must be 31 bytes or fewer")
                        name = name.replace("|", " ").replace("\r", " ").replace("\n", " ")
                        bluebridge.request("CONTROLLER_RENAME", int(payload.get("index", -1)), name)
                        _json_http(sock, response(True, "bluebridge", "Controller renamed"))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/controllers/select":
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("CONTROLLER_SELECT", int(payload.get("index", -1)))
                        _json_http(sock, response(True, "bluebridge", "Controller selected"))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/capture/start":
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        mode = str(payload.get("mode", "ONCE")).upper()
                        bluebridge.request("CAPTURE_START", "TESTER" if mode == "TESTER" else "ONCE")
                        _json_http(sock, response(True, "bluebridge", "Capture started"))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/capture/status":
                    try:
                        _json_http(sock, response(True, "bluebridge", "OK", capture=bluebridge.request_json("CAPTURE_STATUS")))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/capture/stop":
                    try:
                        bluebridge.request("CAPTURE_STOP")
                        _json_http(sock, response(True, "bluebridge", "Capture stopped"))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/rumble":
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        strength = max(0, min(255, int(payload.get("strength", 128))))
                        duration = max(50, min(3000, int(payload.get("duration", 500))))
                        bluebridge.request("CONTROLLER_RUMBLE", strength, duration)
                        _json_http(sock, response(True, "bluebridge", "Rumble started"))
                    except Exception as e:
                        _json_http(sock, response(False, "bluebridge", str(e)), "400 Bad Request")
                    return

                if request_path == "/api/bluebridge/controllers/disconnect":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        bluebridge.request("CONTROLLER_DISCONNECT")
                        _json_http(sock, response(True, "bluebridge", "Controller disconnect requested"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/controllers/forget":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("CONTROLLER_FORGET", int(payload.get("index", -1)))
                        _json_http(sock, response(True, "bluebridge", "Controller forgotten"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/blocked-devices":
                    try:
                        _json_http(sock, response(True, "bluebridge", "OK", blocked_devices=bluebridge.blocked_devices()))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/blocked-devices/block":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("DEVICE_BLOCK", str(payload.get("id", "")), str(payload.get("name", "Bluetooth Device")).replace("|", " ").replace("\r", " ").replace("\n", " ")[:31])
                        _json_http(sock, response(True, "bluebridge", "Device blocked"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/blocked-devices/unblock":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("DEVICE_UNBLOCK", str(payload.get("id", "")))
                        _json_http(sock, response(True, "bluebridge", "Device unblocked"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profiles":
                    try:
                        _json_http(sock, response(True, "bluebridge", "OK", profiles=bluebridge.profiles()))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/profile":
                    try:
                        index = int(query.get("index", ["0"])[0])
                        _json_http(sock, response(True, "bluebridge", "OK", profile=bluebridge.profile(index)))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/pair":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("PAIR_START" if payload.get("start", True) else "PAIR_STOP")
                        _json_http(sock, response(True, "bluebridge", "OK", status=bluebridge.status()))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/forget":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        bluebridge.request("FORGET_ALL")
                        _json_http(sock, response(True, "bluebridge", "Paired controllers cleared"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/profiles/create":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        name = str(payload.get("name", "")).strip()
                        if not re.fullmatch(r"[A-Za-z0-9 _.-]{1,23}", name):
                            raise ValueError("Invalid profile name")
                        result = bluebridge.request_json("PROFILE_CREATE", name)
                        _json_http(sock, response(True, "bluebridge", "Profile created", result=result))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profiles/duplicate":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        name = str(payload.get("name", "Copy")).strip()
                        if not re.fullmatch(r"[A-Za-z0-9 _.-]{1,23}", name):
                            raise ValueError("Invalid profile name")
                        result = bluebridge.request_json("PROFILE_DUPLICATE", int(payload.get("index", -1)), name)
                        _json_http(sock, response(True, "bluebridge", "Profile duplicated", result=result))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profiles/select":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("PROFILE_SELECT", int(payload.get("index", -1)))
                        bluebridge.close()
                        _json_http(sock, response(True, "bluebridge", "Profile activated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profiles/delete":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("PROFILE_DELETE", int(payload.get("index", -1)))
                        _json_http(sock, response(True, "bluebridge", "Profile deleted"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profiles/rename":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        name = str(payload.get("name", "")).strip()
                        if not re.fullmatch(r"[A-Za-z0-9 _.-]{1,23}", name):
                            raise ValueError("Invalid profile name")
                        bluebridge.request("PROFILE_RENAME", int(payload.get("index", -1)), name)
                        _json_http(sock, response(True, "bluebridge", "Profile renamed"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profile/map":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        if is_bluebridge_lite(bluebridge.request_json('HELLO')) and int(payload.get('output', -1)) in range(16, 22):
                            raise ValueError('BlueBridge Lite supports button remapping only')
                        bluebridge.request("PROFILE_MAP", int(payload.get("profile", -1)), int(payload.get("input", -1)), int(payload.get("output", -1)))
                        _json_http(sock, response(True, "bluebridge", "Mapping updated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profile/tuning":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        profile_index = int(payload.get("profile", -1))
                        bluebridge.request("PROFILE_TUNE", profile_index, int(bool(payload.get("invert_x"))), int(bool(payload.get("invert_y"))), int(bool(payload.get("invert_rx"))), int(bool(payload.get("invert_ry"))), int(payload.get("deadzone_left", 8)), int(payload.get("deadzone_right", 8)), int(payload.get("trigger_deadzone", 4)), int(payload.get("turbo_rate_hz", 12)), int(payload.get("turbo_mask", 0)))
                        if not bluebridge.request_json("STATUS").get("multi_controller", False) and bluebridge_feature(bluebridge.request_json("HELLO"), "turbo"):
                            bluebridge.request("PROFILE_TURBO_MODIFIER", profile_index, int(payload.get("turbo_modifier", 8)))
                            bluebridge.request("PROFILE_TURBO_CONTROL", profile_index, int(bool(payload.get("turbo_enabled"))), int(payload.get("turbo_control_mode", 0)), int(payload.get("turbo_control_button", 13)))
                        _json_http(sock, response(True, "bluebridge", "Profile tuning updated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profile/macro":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.request("PROFILE_MACRO", int(payload.get("profile", -1)), int(payload.get("macro", -1)), int(bool(payload.get("enabled"))), str(payload.get("name", "")).replace("|", " ").replace("\r", " ").replace("\n", " ")[:15], int(payload.get("output_mask", 0)))
                        _json_http(sock, response(True, "bluebridge", "Macro updated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profile/mister-mapping":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        profile = int(payload.get("profile", -1))
                        mode = str(payload.get("mode", "separate")).lower().strip()
                        if mode == "separate":
                            bluebridge.request("PROFILE_MAPPING_SEPARATE", profile)
                        elif mode == "share":
                            bluebridge.request("PROFILE_MAPPING_SHARE", profile, int(payload.get("target", -1)))
                        else:
                            raise ValueError("Invalid MiSTer mapping mode")
                        bluebridge.close()
                        _json_http(sock, response(True, "bluebridge", "MiSTer mapping updated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/profile/identity":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        profile = int(payload.get("profile", -1))
                        if payload.get("unique", True):
                            bluebridge.request("PROFILE_MAPPING_SEPARATE", profile)
                        else:
                            bluebridge.request("PROFILE_MAPPING_SHARE", profile, 0)
                        bluebridge.close()
                        _json_http(sock, response(True, "bluebridge", "MiSTer mapping updated"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/mode":
                    try:
                        if method == "POST":
                            payload = json.loads(request_body.decode("utf-8") or "{}")
                            enabled = payload.get("multi_controller")
                            if not isinstance(enabled, bool):
                                raise ValueError("multi_controller must be a boolean")
                            bluebridge.request("MODE_SET", int(enabled))
                            bluebridge.close()
                            _json_http(sock, response(True, "bluebridge", "Adapter restarting"))
                        elif method == "GET":
                            _json_http(sock, response(True, "bluebridge", "OK", mode=bluebridge.request_json("MODE_GET")))
                        else:
                            _json_http(sock, response(False, "error", "GET or POST required"), "405 Method Not Allowed")
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                # BLUEBRIDGE_TOUCH_MOUSE
                if request_path == "/api/bluebridge/ds4-mouse":
                    if method != "POST":
                        _json_http(sock,response(False,"error","POST required"),"405 Method Not Allowed")
                        return
                    try:
                        payload=json.loads(request_body.decode("utf-8") or "{}")
                        settings=save_ds4_mouse_settings(bluebridge,payload)
                        _json_http(sock,response(True,"bluebridge","Right-click option saved",settings=settings))
                    except Exception as right_click_error:
                        _json_http(sock,response(False,"error",str(right_click_error)),"400 Bad Request")
                    return
                if request_path == "/api/bluebridge/touch-mouse":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        if not bluebridge.request_json("HELLO").get("capabilities", {}).get("touch_mouse"):
                            raise ValueError("This firmware does not support touchpad mouse output")
                        payload = json.loads(request_body.decode("utf-8") or "{}")
                        if not isinstance(payload, dict) or type(payload.get("enabled")) is not bool:
                            raise ValueError("enabled must be a boolean")
                        result = save_pointer_settings(bluebridge,payload)
                        _json_http(sock, response(True, "bluebridge", "Mouse setting saved", mouse=result))
                    except Exception as mouse_error:
                        _json_http(sock, response(False, "error", str(mouse_error)), "400 Bad Request")
                    return
                if request_path in ("/api/bluebridge/lightbar/palette","/api/bluebridge/lightbar/controller"):
                    if method != "POST":
                        _json_http(sock,response(False,"error","POST required"),"405 Method Not Allowed")
                        return
                    try:
                        if not bluebridge.request_json("HELLO").get("capabilities",{}).get("ds4_lightbar"):
                            raise ValueError("This firmware does not advertise DS4 light-bar support")
                        payload=json.loads(request_body.decode("utf-8") or "{}")
                        result=save_lightbar_palette(bluebridge,payload) if request_path.endswith("/palette") else save_lightbar_controller(bluebridge,payload)
                        _json_http(sock,response(True,"bluebridge","Colours saved",lightbar=result))
                    except Exception as lightbar_error:
                        _json_http(sock,response(False,"error",str(lightbar_error)),"400 Bad Request")
                    return
                if request_path == "/api/bluebridge/controllers/model":
                    if method != "POST":
                        _json_http(sock,response(False,"error","POST required"),"405 Method Not Allowed")
                        return
                    try:
                        payload=json.loads(request_body.decode("utf-8") or "{}")
                        settings=save_controller_model(bluebridge,payload)
                        _json_http(sock,response(True,"bluebridge","Controller model saved",settings=settings))
                    except Exception as model_error:
                        _json_http(sock,response(False,"error",str(model_error)),"400 Bad Request")
                    return
                if request_path == "/api/bluebridge/controllers/output":
                    if method != "POST":
                        _json_http(sock,response(False,"error","POST required"),"405 Method Not Allowed")
                        return
                    try:
                        payload=json.loads(request_body.decode("utf-8") or "{}")
                        settings=save_controller_output(bluebridge,payload)
                        _json_http(sock,response(True,"bluebridge","Output override saved",settings=settings))
                    except Exception as output_error:
                        _json_http(sock,response(False,"error",str(output_error)),"400 Bad Request")
                    return
                if request_path == "/api/bluebridge/output":
                    try:
                        if method == "POST":
                            payload = json.loads(request_body.decode("utf-8") or "{}")
                            mode = validate_output_mode(bluebridge, payload.get("mode"))
                            bluebridge.request("OUTPUT_SET", mode)
                            bluebridge.close()
                            _json_http(sock, response(True, "bluebridge", "OK", output={"mode": mode, "name": OUTPUT_NAMES[mode]}))
                        else:
                            _json_http(sock, response(True, "bluebridge", "OK", output=bluebridge.request_json("OUTPUT_GET")))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return
                if request_path == "/api/bluebridge/config/reset":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        _reset_bluebridge_configuration(bluebridge)
                        _json_http(sock, response(True, "bluebridge", "Configuration reset"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "503 Service Unavailable")
                    return
                if request_path == "/api/bluebridge/config/export":
                    try:
                        package = bluebridge.export_config()
                        body = json.dumps(package, indent=2).encode("utf-8")
                        send_http(sock, "200 OK", "application/json; charset=utf-8", body, ["Content-Disposition: attachment; filename=MC-BlueBridge-Backup.bbconfig"])
                    except Exception as e:
                        send_http(sock, "503 Service Unavailable", "text/plain; charset=utf-8", str(e).encode("utf-8"))
                    return
                if request_path == "/api/bluebridge/config/import":
                    if method != "POST":
                        _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                        return
                    try:
                        package = json.loads(request_body.decode("utf-8") or "{}")
                        bluebridge.import_config(package)
                        _json_http(sock, response(True, "bluebridge", "Configuration imported"))
                    except Exception as e:
                        _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
                    return

        if request_path == "/api/scripts/list":
            try:
                _json_http(sock, response(True, "scripts", "OK", scripts=list_scripts(), status=script_status()))
            except Exception as e:
                _json_http(sock, response(False, "error", "Unable to list scripts: %s" % e), "500 Internal Server Error")
            return
        if request_path == "/api/scripts/status":
            _json_http(sock, response(True, "scripts", "OK", status=script_status()))
            return
        if request_path == "/api/scripts/launch":
            if method != "POST":
                _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                return
            try:
                payload = json.loads(request_body.decode("utf-8") or "{}")
                info = launch_script(payload.get("path", ""))
                _json_http(sock, response(True, "scripts", "Script launched", status=info))
            except Exception as e:
                _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
            return
        if request_path == "/api/scripts/stop":
            if method != "POST":
                _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                return
            try:
                stopped = stop_script()
                _json_http(sock, response(True, "scripts", "Script stopped" if stopped else "No script was running", status=script_status()))
            except Exception as e:
                _json_http(sock, response(False, "error", str(e)), "500 Internal Server Error")
            return
        if request_path == "/api/scripts/console":
            if method != "POST":
                _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                return
            try:
                _json_http(sock, response(True, "scripts", "Script console opened", status=open_script_console()))
            except Exception as e:
                _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
            return

        if request_path == "/api/games/systems":
            try:
                _json_http(sock, response(True, "games", "OK", systems=list_systems()))
            except Exception as e:
                _json_http(sock, response(False, "error", "Unable to list systems: %s" % e), "500 Internal Server Error")
            return
        if request_path == "/api/games/list":
            try:
                system = query.get("system", ["All"])[0] or "All"
                q = query.get("q", [""])[0]
                refresh = query.get("refresh", ["0"])[0].lower() in ("1", "true", "yes")
                offset = query.get("offset", ["0"])[0]
                limit = query.get("limit", ["200"])[0]
                page, total, has_more = list_games_page(system, q, offset=offset, limit=limit, refresh=refresh)
                _json_http(sock, response(True, "games", "OK", games=page, total=total, offset=max(0, int(offset or 0)), has_more=has_more))
            except Exception as e:
                _json_http(sock, response(False, "error", "Unable to list games: %s" % e), "500 Internal Server Error")
            return
        if request_path == "/api/games/launch":
            if method != "POST":
                _json_http(sock, response(False, "error", "POST required"), "405 Method Not Allowed")
                return
            try:
                payload = json.loads(request_body.decode("utf-8") or "{}")
                system = str(payload.get("system", "")).strip()
                game_path = str(payload.get("path", "")).strip()
                launch_target = launch_game(system, game_path)
                _json_http(sock, response(True, "games", "Launch requested", system=system, path=game_path, target=launch_target))
            except Exception as e:
                _json_http(sock, response(False, "error", str(e)), "400 Bad Request")
            return
        if request_path == "/api/artwork":
            system = query.get("system", [""])[0]
            game_path = query.get("path", [""])[0]
            art = artwork_for_game(system, game_path)
            if not art:
                send_http(sock, "404 Not Found", "text/plain; charset=utf-8", b"Artwork not found")
                return
            try:
                with open(art, "rb") as f:
                    body = f.read()
                send_http(sock, "200 OK", "image/jpeg", body, ["Cache-Control: public, max-age=3600"])
            except Exception as e:
                send_http(sock, "500 Internal Server Error", "text/plain; charset=utf-8", str(e).encode("utf-8"))
            return
        if request_path == "/api/screenshot":
            try:
                fresh = query.get("fresh", ["0"])[0].lower() in ("1", "true", "yes")
                if fresh:
                    body = capture_screenshot()
                else:
                    body = _read_png(latest_screenshot_path())
                send_http(sock, "200 OK", "image/png", body, ["Cache-Control: no-store"])
            except Exception as e:
                send_http(sock, "500 Internal Server Error", "text/plain; charset=utf-8", str(e).encode("utf-8"))
            return

        if request_path != path:
            send_http(sock, "404 Not Found", "text/plain; charset=utf-8", b"Not found")
            return

        ws_key = headers.get("sec-websocket-key")
        if not ws_key:
            sock.sendall(b"HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
            return
        accept = websocket_accept(ws_key)
        response_headers = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Accept: %s\r\n"
            "\r\n"
        ) % accept
        sock.sendall(response_headers.encode("ascii"))
        try:
            sock.settimeout(None)
        except Exception:
            pass
        send_json(sock, response(True, "hello", "MiSTer Companion Remote daemon connected"))
        while running:
            opcode, payload = read_ws_frame(sock)
            if opcode == 0x8:
                break
            if opcode == 0x9:
                sock.sendall(bytes([0x8A, len(payload)]) + payload)
                continue
            if opcode != 0x1:
                continue
            try:
                command = json.loads(payload.decode("utf-8"))
                result = handle_command(command)
            except Exception as e:
                result = response(False, "error", str(e))
            send_json(sock, result)
    except Exception as e:
        try:
            print("Client %s disconnected: %s" % (address, e), flush=True)
        except Exception:
            pass
    finally:
        if not mc_client:
            try:
                state.release_all()
            except Exception:
                pass
        try:
            sock.close()
        except Exception:
            pass


def signal_handler(_signum, _frame):
    global running
    running = False

    try:
        stop_script()
    except Exception:
        pass

    try:
        bluebridge_registry.close()
    except Exception:
        pass

    try:
        state.release_all()
    except Exception:
        pass

    try:
        state.destroy()
    except Exception:
        pass

    sys.exit(0)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", default="9191")
    parser.add_argument("--path", default="/remote/v1")
    parser.add_argument("--version", action="version", version=DAEMON_VERSION)
    args = parser.parse_args()

    signal.signal(signal.SIGTERM, signal_handler)
    signal.signal(signal.SIGINT, signal_handler)

    state.init_devices()

    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((args.host, int(args.port)))
    server.listen(5)

    print("MiSTer Companion Remote daemon listening on ws://%s:%s%s" % (args.host, args.port, args.path), flush=True)

    try:
        while running:
            try:
                client, address = server.accept()
            except OSError:
                if not running:
                    break
                continue

            try:
                client.settimeout(10)
            except Exception:
                pass

            thread = threading.Thread(
                target=handle_client,
                args=(client, address, args.path),
                daemon=True,
            )
            thread.start()
    finally:
        try:
            server.close()
        except Exception:
            pass

        state.destroy()


if __name__ == "__main__":
    main()
PYEOF

    # Stamp the generated daemon with the shell script version so a replaced
    # companion_remote.sh can detect and refresh an older daemon automatically.
    if command -v sed >/dev/null 2>&1; then
        sed -i "s/__COMPANION_REMOTE_VERSION__/$SCRIPT_VERSION/g" "$DAEMON" 2>/dev/null
    fi

    chmod +x "$DAEMON" 2>/dev/null
}

script_installed() {
    [ -f "$SCRIPT_PATH" ]
}

daemon_installed() {
    [ -f "$DAEMON" ]
}

installed_daemon_version() {
    if ! daemon_installed; then
        return 1
    fi

    "$DAEMON" --version 2>/dev/null | head -n 1
}

daemon_needs_refresh() {
    if ! daemon_installed; then
        return 0
    fi

    _daemon_version="$(installed_daemon_version)"

    if [ -z "$_daemon_version" ]; then
        return 0
    fi

    [ "$_daemon_version" != "$SCRIPT_VERSION" ]
}

pid_value() {
    if [ -f "$PID" ]; then
        cat "$PID" 2>/dev/null | head -n 1
    fi
}

process_running_by_pid() {
    _pid="$1"

    case "$_pid" in
        ''|*[!0-9]*|0) return 1 ;;
    esac

    if ! kill -0 "$_pid" 2>/dev/null; then
        return 1
    fi

    if [ ! -r "/proc/$_pid/cmdline" ]; then
        return 1
    fi

    tr '\000' '\n' < "/proc/$_pid/cmdline" 2>/dev/null | grep -F -x "$DAEMON" >/dev/null 2>&1
}

daemon_running() {
    _pid="$(pid_value)"

    if process_running_by_pid "$_pid"; then
        return 0
    fi

    rm -f "$PID" 2>/dev/null

    if command -v pgrep >/dev/null 2>&1; then
        if pgrep -f "$DAEMON" >/dev/null 2>&1; then
            return 0
        fi
    fi

    ps | grep "$DAEMON" | grep -v grep >/dev/null 2>&1
}

port_listening() {
    if command -v netstat >/dev/null 2>&1; then
        netstat -lnt 2>/dev/null | grep -q ":$PORT "
        return $?
    fi

    if command -v ss >/dev/null 2>&1; then
        ss -lnt 2>/dev/null | grep -q ":$PORT "
        return $?
    fi

    return 1
}

startup_enabled() {
    if [ ! -f "$STARTUP" ]; then
        return 1
    fi

    grep -F "# MiSTer Companion Remote BEGIN" "$STARTUP" >/dev/null 2>&1
}

remove_startup_block() {
    if [ ! -f "$STARTUP" ]; then
        return 0
    fi

    _tmp="$STARTUP.tmp.$$"

    awk '
        BEGIN { skip = 0 }

        /^# MiSTer Companion Remote BEGIN$/ {
            skip = 1
            next
        }

        /^# MiSTer Companion Remote END$/ {
            skip = 0
            next
        }

        /^# MiSTer Companion Remote$/ {
            skip = 1
            next
        }

        skip == 1 && /^fi$/ {
            skip = 0
            next
        }

        skip == 1 {
            next
        }

        /companion_remote.sh start --unattended/ {
            next
        }

        /companion_remote_daemon/ {
            next
        }

        {
            print
        }
    ' "$STARTUP" > "$_tmp" 2>/dev/null

    if [ -f "$_tmp" ]; then
        mv "$_tmp" "$STARTUP"
        chmod +x "$STARTUP" 2>/dev/null
        return 0
    fi

    rm -f "$_tmp" 2>/dev/null
    return 1
}

print_status() {
    if script_installed; then
        SCRIPT_INSTALLED=1
    else
        SCRIPT_INSTALLED=0
    fi

    if [ -d "$BASE" ]; then
        BASE_EXISTS=1
    else
        BASE_EXISTS=0
    fi

    if [ -f "$CONFIG" ]; then
        CONFIG_EXISTS=1
    else
        CONFIG_EXISTS=0
    fi

    if daemon_installed; then
        DAEMON_INSTALLED=1
    else
        DAEMON_INSTALLED=0
    fi

    if daemon_running; then
        DAEMON_RUNNING=1
    else
        DAEMON_RUNNING=0
    fi

    if port_listening; then
        PORT_LISTENING=1
    else
        PORT_LISTENING=0
    fi

    if startup_enabled; then
        START_ON_BOOT=1
    else
        START_ON_BOOT=0
    fi

    INSTALLED_DAEMON_VERSION="$(installed_daemon_version 2>/dev/null)"
    if [ -z "$INSTALLED_DAEMON_VERSION" ]; then
        INSTALLED_DAEMON_VERSION="unknown"
    fi

    if daemon_needs_refresh; then
        DAEMON_UPDATE_REQUIRED=1
    else
        DAEMON_UPDATE_REQUIRED=0
    fi

    print_line "SCRIPT_INSTALLED=$SCRIPT_INSTALLED"
    print_line "VERSION=$SCRIPT_VERSION"
    print_line "BASE_EXISTS=$BASE_EXISTS"
    print_line "CONFIG_EXISTS=$CONFIG_EXISTS"
    print_line "DAEMON_INSTALLED=$DAEMON_INSTALLED"
    print_line "DAEMON_VERSION=$INSTALLED_DAEMON_VERSION"
    print_line "DAEMON_UPDATE_REQUIRED=$DAEMON_UPDATE_REQUIRED"
    print_line "DAEMON_RUNNING=$DAEMON_RUNNING"
    print_line "PORT_LISTENING=$PORT_LISTENING"
    print_line "START_ON_BOOT=$START_ON_BOOT"
    print_line "HOST=$HOST"
    print_line "PORT=$PORT"
    print_line "WS_PATH=$WS_PATH"
    print_line "SCRIPT_PATH=$SCRIPT_PATH"
    print_line "BASE=$BASE"
    print_line "DAEMON=$DAEMON"
    print_line "CONFIG=$CONFIG"
    print_line "LOG=$LOG"
    print_line "PID=$PID"
}

status_text() {
    if daemon_installed; then
        DAEMON_INSTALLED_TEXT="Installed"
    else
        DAEMON_INSTALLED_TEXT="Missing"
    fi

    if daemon_running; then
        DAEMON_RUNNING_TEXT="Running"
    else
        DAEMON_RUNNING_TEXT="Stopped"
    fi

    if port_listening; then
        PORT_TEXT="Listening"
    else
        PORT_TEXT="Not listening"
    fi

    if startup_enabled; then
        BOOT_TEXT="Enabled"
    else
        BOOT_TEXT="Disabled"
    fi

    cat <<EOF
Version: $SCRIPT_VERSION
Daemon version: $(installed_daemon_version 2>/dev/null || echo unknown)
Status: $DAEMON_RUNNING_TEXT
Daemon: $DAEMON_INSTALLED_TEXT
Boot: $BOOT_TEXT
Port $PORT: $PORT_TEXT
EOF
}

full_status_text() {
    cat <<EOF
$(status_text)

Web Remote:
http://<MiSTer IP>:$PORT/

WebSocket:
ws://<MiSTer IP>:$PORT$WS_PATH

Script:
$SCRIPT_PATH

Config:
$CONFIG

Log:
$LOG
EOF
}

print_status_human() {
    print_line "Status"
    print_line "------"
    full_status_text
}

install_manager() {
    ensure_base
    write_default_config
    create_daemon_file

    log_line "Install requested."

    if daemon_installed; then
        chmod +x "$DAEMON" 2>/dev/null
        log_line "Daemon file created."
        print_line "OK: Daemon manager installed. Daemon file created."
        return 0
    fi

    log_line "Daemon file could not be created."
    print_line "ERROR: Daemon file could not be created:"
    print_line "$DAEMON"
    return 1
}

stop_daemon() {
    log_line "Stop requested."

    _pid="$(pid_value)"

    if process_running_by_pid "$_pid"; then
        kill "$_pid" 2>/dev/null
        sleep 1

        if process_running_by_pid "$_pid"; then
            kill -9 "$_pid" 2>/dev/null
            sleep 1
        fi
    fi

    if command -v pkill >/dev/null 2>&1; then
        pkill -f "$DAEMON" 2>/dev/null
    fi

    rm -f "$PID" 2>/dev/null

    if daemon_running; then
        print_line "ERROR: Daemon still appears to be running."
        log_line "Stop failed. Daemon still appears to be running."
        return 1
    fi

    print_line "OK: Daemon stopped."
    log_line "Daemon stopped."
    return 0
}

start_daemon() {
    ensure_base
    write_default_config
    log_line "Start requested."

    if daemon_running; then
        if daemon_needs_refresh; then
            _old_version="$(installed_daemon_version 2>/dev/null)"
            [ -n "$_old_version" ] || _old_version="unknown"
            print_line "INFO: Updating daemon from $_old_version to $SCRIPT_VERSION."
            log_line "Running daemon is outdated ($_old_version). Refreshing to $SCRIPT_VERSION."
            stop_daemon >/dev/null 2>&1
        else
            print_line "OK: Daemon already running."
            log_line "Daemon already running."
            return 0
        fi
    fi

    if daemon_needs_refresh; then
        _old_version="$(installed_daemon_version 2>/dev/null)"
        [ -n "$_old_version" ] || _old_version="missing or unversioned"
        log_line "Refreshing daemon ($_old_version -> $SCRIPT_VERSION)."
        create_daemon_file
    fi

    if ! daemon_installed; then
        print_line "ERROR: Daemon could not be created."
        print_line ""
        print_line "Expected:"
        print_line "$DAEMON"
        log_line "Start failed. Daemon could not be created."
        return 1
    fi

    chmod +x "$DAEMON" 2>/dev/null

    if [ ! -e /dev/uinput ] && command -v modprobe >/dev/null 2>&1; then
        modprobe uinput >/dev/null 2>&1
    fi

    "$DAEMON" --host "$HOST" --port "$PORT" --path "$WS_PATH" >> "$LOG" 2>&1 &
    _pid="$!"
    echo "$_pid" > "$PID"

    sleep 1

    if daemon_running; then
        print_line "OK: Daemon started."
        log_line "Daemon started with PID $_pid."
        return 0
    fi

    rm -f "$PID" 2>/dev/null
    print_line "ERROR: Daemon failed to start."
    print_line ""
    print_line "Check log:"
    print_line "$LOG"
    log_line "Daemon failed to start."
    return 1
}

restart_daemon() {
    stop_daemon >/dev/null 2>&1
    start_daemon
}

start_stop_daemon() {
    if daemon_running; then
        stop_daemon
    else
        start_daemon
    fi
}

enable_startup() {
    ensure_base
    write_default_config
    mkdir -p "$STARTUP_DIR" 2>/dev/null

    if [ ! -f "$STARTUP" ]; then
        cat > "$STARTUP" <<'EOF'
#!/bin/sh
EOF
        chmod +x "$STARTUP" 2>/dev/null
    fi

    remove_startup_block >/dev/null 2>&1

    cat >> "$STARTUP" <<EOF

# MiSTer Companion Remote BEGIN
# Start MiSTer Companion Remote
$SCRIPT_PATH start --unattended &
# MiSTer Companion Remote END
EOF

    chmod +x "$STARTUP" 2>/dev/null
    print_line "OK: Start on boot enabled."
    log_line "Start on boot enabled."
    return 0
}

disable_startup() {
    if [ ! -f "$STARTUP" ]; then
        print_line "OK: Start on boot already disabled."
        log_line "Start on boot already disabled. user-startup.sh missing."
        return 0
    fi

    if ! remove_startup_block; then
        print_line "ERROR: Could not update:"
        print_line "$STARTUP"
        log_line "Failed to disable start on boot."
        return 1
    fi

    print_line "OK: Start on boot disabled."
    log_line "Start on boot disabled."
    return 0
}

toggle_startup_unattended() {
    if startup_enabled; then
        disable_startup
    else
        enable_startup
    fi
}

uninstall_manager() {
    log_line "Uninstall requested."

    stop_daemon >/dev/null 2>&1
    disable_startup >/dev/null 2>&1

    if [ -d "$BASE" ]; then
        rm -rf "$BASE" 2>/dev/null
    fi

    if [ -f "$SCRIPT_PATH" ]; then
        rm -f "$SCRIPT_PATH" 2>/dev/null
    fi

    print_line "OK: Companion Remote daemon files removed."
    log_line "Daemon files removed."
    return 0
}

show_log() {
    if [ ! -f "$LOG" ]; then
        print_line "No log file found yet."
        return 0
    fi

    print_line "Last log lines:"
    print_line "---------------"

    if command -v tail >/dev/null 2>&1; then
        tail -n 40 "$LOG"
    else
        cat "$LOG"
    fi
}

clear_log() {
    ensure_base
    : > "$LOG"
    print_line "OK: Log cleared."
}

run_menu_action() {
    ACTION="$1"
    RESULT_FILE="$BASE/.last_action_result"

    mkdir -p "$BASE"
    rm -f "$RESULT_FILE"

    case "$ACTION" in
        install)
            install_manager > "$RESULT_FILE" 2>&1
            ACTION_RESULT=$?
            ;;
        start-stop)
            start_stop_daemon > "$RESULT_FILE" 2>&1
            ACTION_RESULT=$?
            ;;
        toggle-boot)
            toggle_startup_unattended > "$RESULT_FILE" 2>&1
            ACTION_RESULT=$?
            ;;
        uninstall)
            uninstall_manager > "$RESULT_FILE" 2>&1
            ACTION_RESULT=$?
            ;;
        *)
            echo "Unknown action: $ACTION" > "$RESULT_FILE"
            ACTION_RESULT=1
            ;;
    esac

    if [ ! -s "$RESULT_FILE" ]; then
        echo "Done." > "$RESULT_FILE"
    fi

    RESULT_TEXT="$(cat "$RESULT_FILE" 2>/dev/null)"
    show_message "$RESULT_TEXT"

    rm -f "$RESULT_FILE" 2>/dev/null
    return $ACTION_RESULT
}

main_menu() {
    if ! has_cmd dialog; then
        echo "dialog was not found. This script requires dialog for controller-friendly menu support."
        exit 1
    fi

    while true; do
        MENU_TEXT="$(status_text)

Choose an option:"

        CHOICE="$(dialog --clear --title "$TITLE" \
            --menu "$MENU_TEXT" 18 82 5 \
            1 "Install / Prepare" \
            2 "Start / Stop Daemon" \
            3 "Toggle Start on Boot" \
            0 "Exit" \
            3>&1 1>&2 2>&3)"

        DIALOG_RESULT=$?
        clear
        sleep 0.3

        if [ $DIALOG_RESULT -ne 0 ]; then
            break
        fi

        case "$CHOICE" in
            1)
                run_menu_action install
                ;;
            2)
                run_menu_action start-stop
                ;;
            3)
                run_menu_action toggle-boot
                ;;
            0)
                break
                ;;
        esac

        clear
        sleep 0.3
    done

    clear
}

usage() {
    print_line "$TITLE"
    print_line ""
    print_line "Usage:"
    print_line "  $SCRIPT_PATH"
    print_line "  $SCRIPT_PATH status --unattended"
    print_line "  $SCRIPT_PATH status-human"
    print_line "  $SCRIPT_PATH install --unattended"
    print_line "  $SCRIPT_PATH uninstall --unattended"
    print_line "  $SCRIPT_PATH start --unattended"
    print_line "  $SCRIPT_PATH stop --unattended"
    print_line "  $SCRIPT_PATH restart --unattended"
    print_line "  $SCRIPT_PATH enable-boot --unattended"
    print_line "  $SCRIPT_PATH disable-boot --unattended"
    print_line "  $SCRIPT_PATH log --unattended"
    print_line "  $SCRIPT_PATH clear-log --unattended"
    print_line ""
    print_line "Direct MiSTer use:"
    print_line "  Run without arguments to open the minimal controller-friendly menu."
}

for arg in "$@"; do
    case "$arg" in
        --unattended)
            UNATTENDED=1
            ;;
        status|status-human|install|uninstall|start|stop|restart|enable-boot|disable-boot|log|clear-log|help)
            if [ -z "$COMMAND" ]; then
                COMMAND="$arg"
            fi
            ;;
    esac
done

if [ -z "$COMMAND" ]; then
    if [ "$UNATTENDED" -eq 1 ]; then
        COMMAND="status"
    else
        main_menu
        exit 0
    fi
fi

case "$COMMAND" in
    status)
        print_status
        ;;
    status-human)
        print_status_human
        ;;
    install)
        install_manager
        ;;
    uninstall)
        uninstall_manager
        ;;
    start)
        start_daemon
        ;;
    stop)
        stop_daemon
        ;;
    restart)
        restart_daemon
        ;;
    enable-boot)
        enable_startup
        ;;
    disable-boot)
        disable_startup
        ;;
    log)
        show_log
        ;;
    clear-log)
        clear_log
        ;;
    help)
        usage
        ;;
    *)
        usage
        exit 1
        ;;
esac

exit $?
