library ui_native

source "src/scaffold.ch"
source "src/presenter.ch" if !windows
source "src/gtk.ch" if !windows
source "src/gtk_wsi.ch" if !windows
source "src/ime_bridge.ch" if !windows
source "src/native_shell.ch" if !windows
source "src/win32_presenter.ch" if windows
source "src/win32_ime.ch" if windows
source "src/win32_shell.ch" if windows
source "src/win32.ch" if windows
source "src/win32_a11y.ch" if windows
source "src/win32_debug.ch" if windows

import cstd
import std
import core
import fs
import path
import environment
import ui
import ui_debug
import ui_gpu
import window

link ":libcairo.so.2" if linux
link ":libnotify.so.4" if linux
link ":libatk-1.0.so.0" if linux
link "gdi32" if windows
link "user32" if windows
link "kernel32" if windows
link "comdlg32" if windows
