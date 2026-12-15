# Canonical assigned keys for shell-local interaction. The symbolic slot
# identifies an interaction position, not the physical key assigned to it.
rec {
  base = {
    "0" = "0";
    "1" = "1";
    "2" = "2";
    "3" = "3";
    "4" = "4";
    "5" = "5";
    "6" = "6";
    "7" = "7";
    "8" = "8";
    "9" = "9";
    A = "A";
    Alt = "ALT";
    AltGr = "AltGr";
    B = "B";
    Backspace = "BACKSPACE";
    Backtab = "SHIFT+TAB";
    BracketLeft = "[";
    BracketRight = "]";
    Backquote = "`";
    Backslash = "\\";
    Semicolon = ";";
    Apostrophe = "'";
    C = "C";
    Comma = ",";
    Control = "CTRL";
    D = "D";
    Delete = "DEL";
    Down = "DOWN";
    E = "E";
    Enter = "NUMENTER";
    Equal = "=";
    Escape = "ESC";
    F = "F";
    G = "G";
    H = "H";
    I = "I";
    J = "J";
    K = "K";
    L = "L";
    Left = "LEFT";
    M = "M";
    Meta = "SUPER";
    Minus = "-";
    N = "N";
    O = "O";
    P = "P";
    PageDown = "PGDN";
    PageUp = "PGUP";
    Period = ".";
    Plus = "+";
    Q = "Q";
    Question = "?";
    R = "R";
    Return = "ENTER";
    Right = "RIGHT";
    S = "S";
    Shift = "SHIFT";
    Slash = "/";
    Space = "SPACE";
    T = "T";
    Tab = "TAB";
    U = "U";
    Underscore = "_";
    Up = "UP";
    V = "V";
    W = "W";
    X = "X";
    Y = "Y";
    Z = "Z";
  };

  inherit ((import ../keybindings.nix)) navigation;

  # Optional scope-specific slot overrides. Keep unrelated panels independent.
  overrides = { };

  widgetChoices = [
    "SHIFT+Q"
    "SHIFT+W"
    "SHIFT+E"
    "SHIFT+A"
    "SHIFT+S"
    "SHIFT+D"
    "SHIFT+Z"
    "SHIFT+X"
    "SHIFT+C"
  ];

  # Action-specific assignments take precedence over shared slot defaults.
  # Changing an action must not silently remap every use of the same letter.
  actions = {
    "SystemContent.bar" = "9";
    "SystemContent.frame" = "0";
    "SystemContent.nightLight" = "T";
    "SystemContent.shellGlass" = "7";
    "SystemContent.vhsTune" = "SHIFT+8";
    "SystemContent.vhsToggle" = "8";

    # Visual modes follow the physical number row; Shift opens the paired detail.
    "SystemContent.crtToggle" = "1";
    "SystemContent.crtDetails" = "SHIFT+1";
    "SystemContent.glitchToggle" = "2";
    "SystemContent.glitchDetails" = "SHIFT+2";
    "SystemContent.monochromeToggle" = "3";
    "SystemContent.comfortToggle" = "5";
    "SystemContent.comfortDetails" = "SHIFT+5";
    "SystemContent.monochromeDetails" = "SHIFT+3";
    "SystemContent.musicReactive" = "4";
    "SystemContent.musicReactiveDetails" = "SHIFT+4";
    "SystemContent.trayPrevious" = "[";
    "SystemContent.trayNext" = "]";
    "SystemContent.shakeToggle" = "'";
    "SystemContent.shakeDetails" = "SHIFT+'";
    "SystemContent.motionBlurToggle" = "\\";
    "SystemContent.motionBlurDetails" = "SHIFT+\\";
    "SystemContent.scenes" = "=";

    "SystemContent.networkDetails" = "SHIFT+F";
    "SystemContent.bluetoothDetails" = "SHIFT+G";
    "SystemContent.brightnessFocus" = "SHIFT+B";
    "SystemContent.alertsDetails" = "SHIFT+A";
    "SystemContent.stayDetails" = "SHIFT+S";
    "SystemContent.powerDetails" = "SHIFT+V";
    "SystemContent.windowsDetails" = "SHIFT+6";
    "SystemContent.glassDetails" = "SHIFT+7";
    "SystemContent.nightLightDetails" = "SHIFT+T";
    "SystemContent.spectrumDetails" = "Y";
    "SystemContent.barDetails" = "SHIFT+9";
    "SystemContent.frameDetails" = "SHIFT+0";
    "SystemContent.motionDetails" = "SHIFT+-";
    "SystemContent.spacingDetails" = "SHIFT+O";
    "SystemContent.textDetails" = "SHIFT+U";
    "SystemContent.inputDetails" = "SHIFT+I";

  };

  # Action-owned keyhints. Display strings resolve their symbols through base
  # and scope overrides, not through duplicated labels in QML.
  hints =
    let
      # Assign a key once per action, grouped by the UI context that owns it.
      # Only unusual hints need a structured value.
      byScope = {
        activity = {
          "NotificationCard.dismiss" = "DEL";
          "NotificationCard.history" = "SHIFT+F";
          "NotificationCard.mark" = "M";
          "NotificationCard.open" = "ENTER";
          "NotificationCard.popup" = "SHIFT+P";
          "NotificationCard.policy" = "SHIFT+E";
          "NotificationCard.reply" = "R";
          "NotificationCard.silent" = "SHIFT+G";
          "NotificationCard.snoozeShort" = "SHIFT+D";
          "NotificationCard.snoozeHour" = "SHIFT+S";
          "NotificationCard.snoozeCustom" = "SHIFT+T";
          "NotificationCard.submit" = "ENTER";
          "NotificationCard.criticalOnly" = "SHIFT+U";
          "NotificationCard.privatePreview" = "SHIFT+V";
          "NotificationCard.defaults" = "SHIFT+R";
          "NotificationContent.apps" = "5";
          "NotificationContent.clearAll" = "7";
          "NotificationContent.confirmClear" = "ENTER";
          "NotificationContent.cancelClear" = "ESC";
          "NotificationContent.expand" = "E";
          "NotificationContent.groups" = "NAV_HORIZONTAL";
          "NotificationContent.history" = "6";
          "NotificationContent.markAllRead" = "1";
          "NotificationContent.markAllUnread" = "2";
          "NotificationContent.navigate" = "NAV_VERTICAL";
          "NotificationContent.presentation" = "4";
          "NotificationContent.silent" = "3";
        };
        calendar = {
          "CalendarContent.calendars" = "C";
          "CalendarContent.closeCalendars" = "ESC";
          "CalendarContent.days" = "NAV_HORIZONTAL";
          "CalendarContent.scrollUp" = "U";
          "CalendarContent.scrollDown" = "D";
          "CalendarContent.months" = "NAV_VERTICAL";
          "CalendarContent.previousMonth" = "NAV_KEY_UP_PRIMARY";
          "CalendarContent.nextMonth" = "NAV_KEY_DOWN_PRIMARY";
          "CalendarContent.selectCalendar" = "NAV_VERTICAL";
          "CalendarContent.today" = "T";
          "CalendarContent.refresh" = "R";
          "CalendarContent.toggleCalendar" = "SPACE";
          "WeatherSummary.forecast" = "F";
        };
        capture = {
          "ScreenshotPicker.cancel" = "ESC";
          "ScreenshotPicker.capture" = "ENTER";
          "ScreenshotPicker.display" = "TAB";
          "ScreenshotPicker.edit" = "E";
          "ScreenshotPicker.full" = "F";
          "ScreenshotPicker.window" = "W";
          "ScreenshotPicker.move" = "NAV_ALL";
          "ScreenshotPicker.options" = "NAV_VERTICAL";
          "ScreenshotPicker.resize" = "NAV_ALL_SHIFT";
          "ScreenshotPicker.freeze" = "Z";
          "ScreenshotPicker.text" = "SHIFT+O";
          "ScreenshotPicker.format" = "T";
          "ScreenshotPicker.quality" = "Q";
          "ScreenshotPicker.codec" = "C";
          "ScreenshotPicker.fps" = "R";
          "ScreenshotPicker.countdown" = "D";
          "ScreenshotPicker.cursor" = "C";
          "ScreenshotPicker.resetEncoding" = "X";
          "ScreenshotPicker.preset" = "V";
        };
        controls = {
          "SystemContent.lyricsToggle" = "Z";
          "SystemContent.lyricsDetails" = "SHIFT+Z";
          "AudioDeviceControl.chooser" = "P";
          "AudioDeviceControl.mute" = "M";
          "AudioDeviceControl.muteMicrophone" = "X";
          "AudioMixerContent.open" = "SHIFT+M";
          "BluetoothPanel.activate" = "ENTER";
          "BluetoothPanel.detail" = "V";
          "BluetoothPanel.rename" = "E";
          "BluetoothPanel.wake" = "W";
          "BluetoothPanel.forget" = "F";
          "BluetoothPanel.confirmForget" = "ENTER";
          "BluetoothPanel.cancelForget" = "ESC";
          "BluetoothPanel.pair" = "P";
          "BluetoothPanel.radio" = "B";
          "BluetoothPanel.scan" = "SHIFT+D";
          "BluetoothPanel.select" = "NAV_VERTICAL";
          "BluetoothPanel.trust" = "T";
          "MediaTransport.playCompact" = "SPACE";
          "MediaTransport.previousCompact" = ",";
          "MediaTransport.nextCompact" = ".";
          "ControlsMediaCard.open" = "N";
          "NetworkPanel.advanced" = "A";
          "NetworkPanel.shareWifi" = "SHIFT+Q";
          "NetworkPanel.hotspot" = "SHIFT+H";
          "NetworkPanel.confirmHotspot" = "ENTER";
          "NetworkPanel.cancelHotspot" = "ESC";
          "NetworkPanel.checkConnectivity" = "C";
          "NetworkPanel.connect" = "ENTER";
          "NetworkPanel.connectNetwork" = "ENTER";
          "NetworkPanel.connectProfile" = "ENTER";
          "NetworkPanel.detail" = "V";
          "NetworkPanel.editProfile" = "E";
          "NetworkPanel.saveProfile" = "SHIFT+S";
          "NetworkPanel.stageProfileText" = "ENTER";
          "NetworkPanel.cancelProfileText" = "ESC";
          "NetworkPanel.listScroll" = "NAV_VERTICAL";
          "NetworkPanel.passwordCancel" = "ESC";
          "NetworkPanel.passwordSubmit" = "ENTER";
          "NetworkPanel.refresh" = "R";
          "NetworkPanel.saved" = "P";
          "NetworkPanel.select" = "NAV_VERTICAL";
          "NetworkPanel.toggleWifi" = "W";
          "RecordingLibrary.choose" = "NAV_VERTICAL";
          "RecordingLibrary.copy" = "C";
          "RecordingLibrary.delete" = "SHIFT+D";
          "RecordingLibrary.confirmDelete" = "ENTER";
          "RecordingLibrary.cancelDelete" = "ESC";
          "RecordingLibrary.edit" = "E";
          "RecordingLibrary.reveal" = "SHIFT+F";
          "RecordingLibrary.exportOpen" = "SHIFT+E";
          "RecordingLibrary.exportFormat" = "F";
          "RecordingLibrary.exportCodec" = "C";
          "RecordingLibrary.exportAudio" = "A";
          "RecordingLibrary.exportFps" = "R";
          "RecordingLibrary.exportRate" = "B";
          "RecordingLibrary.exportQuality" = "Q";
          "RecordingLibrary.exportRun" = "ENTER";
          "RecordingLibrary.exportCancel" = "SHIFT+X";
          "RecordingLibrary.extend" = "NAV_HORIZONTAL_SHIFT";
          "RecordingLibrary.ocr" = "SHIFT+O";
          "RecordingLibrary.qr" = "SHIFT+Q";
          "RecordingLibrary.open" = "ENTER";
          "RecordingLibrary.pageUp" = "U";
          "RecordingLibrary.pageDown" = "D";
          "RecordingLibrary.ocrCopy" = "CTRL+C";
          "RecordingLibrary.ocrSelectAll" = "CTRL+A";
          "RecordingLibrary.refresh" = "R";
          "RecordingLibrary.imageDestination" = "SHIFT+S";
          "RecordingLibrary.videoDestination" = "SHIFT+V";
          "RecordingLibrary.destinationDefaults" = "SHIFT+R";
          "RecordingLibrary.word" = "NAV_HORIZONTAL";
          "DisplaySettings.output" = "SHIFT+D";
          "DisplaySettings.refresh" = "R";
          "DisplaySettings.native" = "E";
          "DisplaySettings.mode" = "M";
          "DisplaySettings.refreshRate" = "SHIFT+M";
          "DisplaySettings.scale" = "S";
          "DisplaySettings.editResolution" = "SHIFT+G";
          "DisplaySettings.editRefresh" = "SHIFT+F";
          "DisplaySettings.editScale" = "G";
          "DisplaySettings.editPositionX" = "SHIFT+H";
          "DisplaySettings.editPositionY" = "SHIFT+J";
          "DisplaySettings.previousScale" = "SHIFT+S";
          "DisplaySettings.orientation" = "T";
          "DisplaySettings.moveLeft" = "H";
          "DisplaySettings.moveDown" = "J";
          "DisplaySettings.moveUp" = "K";
          "DisplaySettings.moveRight" = "L";
          "DisplaySettings.apply" = "ENTER";
          "DisplaySettings.cancel" = "X";
          "DisplaySettings.saveProfile" = "V";
          "DisplaySettings.nextProfile" = "P";
          "DisplaySettings.previewProfile" = "F";
          "DisplaySettings.deleteProfile" = "SHIFT+X";
          "DisplaySettings.confirmDelete" = "ENTER";
          "DisplaySettings.cancelDelete" = "ESC";
          "DisplaySettings.colorSrgb" = "SHIFT+C";
          "DisplaySettings.colorWide" = "SHIFT+W";
          "DisplaySettings.colorHdr" = "SHIFT+Y";
          "DisplaySettings.vrrMode" = "SHIFT+R";
          "InputSettings.refresh" = "R";
          "InputSettings.zoomReset" = "SHIFT+Z";
          "InputSettings.zoomEdit" = "Z";
          "InputSettings.speed" = "S";
          "InputSettings.acceleration" = "A";
          "InputSettings.repeatRate" = "SHIFT+K";
          "InputSettings.repeatDelay" = "D";
          "InputSettings.naturalScroll" = "N";
          "InputSettings.tapToClick" = "T";
          "InputSettings.scrollFactor" = "F";
          "InputSettings.gestureDistance" = "G";
          "InputSettings.defaults" = "SHIFT+D";
          "DisplaySettings.externalBrightnessEdit" = "SHIFT+B";
          "DisplaySettings.externalBrightnessDown" = "SHIFT+K";
          "DisplaySettings.externalBrightnessUp" = "SHIFT+L";
          "ResourceDashboard.refresh" = "R";
          "ResourceDashboard.interval" = "T";
          "ResourceDashboard.history" = "H";
          "ResourceDashboard.editInterval" = "SHIFT+T";
          "ResourceDashboard.editHistory" = "SHIFT+H";
          "ResourceDashboard.disk" = "F";
          "ResourceDashboard.health" = "SHIFT+G";
          "ResourceDashboard.processes" = "P";
          "ResourceDashboard.sort" = "S";
          "ResourceDashboard.defaults" = "SHIFT+D";
          "ResourceDashboard.toggleCores" = "C";
          "ResourceDashboard.pause" = "SHIFT+P";
          "ResourceDashboard.resume" = "SHIFT+U";
          "ResourceDashboard.terminate" = "SHIFT+X";
          "ResourceDashboard.priority" = "SHIFT+N";
          "ResourceDashboard.confirmProcess" = "ENTER";
          "ResourceDashboard.cancelProcess" = "ESC";
          "SessionPanel.confirm" = "ENTER";
          "SessionPanel.cancel" = "ESC";
          "SessionPanel.defaults" = "R";
          "ScenePanel.save" = "S";
          "ScenePanel.stop" = "X";
          "ScenePanel.remove" = "SHIFT+X";
          "ScenePanel.confirmRemove" = "ENTER";
          "ScenePanel.cancelRemove" = "ESC";
          "ScenePanel.apply" = "ENTER";
          "ScenePanel.cancel" = "ESC";
          "ScenePanel.select" = "NAV_VERTICAL";
          "SessionPanel.lock" = "Q";
          "SessionPanel.logout" = "E";
          "SessionPanel.move" = "NAV_ALL";
          "SessionPanel.reboot" = "A";
          "SessionPanel.restoreWindows" = "D";
          "SessionPanel.shutdown" = "S";
          "SessionPanel.suspend" = "W";
          "LyricsDetail.online" = "P";
          "LyricsDetail.refresh" = "F";
          "LyricsDetail.sources" = "S";
          "LyricsDetail.highlightMode" = "M";
          "LyricsDetail.colorMode" = "C";
          "LyricsDetail.pickColor" = "SHIFT+C";
          "LyricsDetail.applyColor" = "ENTER";
          "LyricsDetail.cancelColor" = "ESC";
          "LyricsDetail.position" = "V";
          "LyricsDetail.alignment" = "A";
          "LyricsDetail.translation" = "SHIFT+G";
          "LyricsDetail.romanization" = "SHIFT+J";
          "LyricsDetail.background" = "SHIFT+B";
          "LyricsDetail.duet" = "SHIFT+D";
          "SettingsDetail.toggle" = "T";
          "SettingsDetail.labelsMinimal" = "M";
          "SettingsDetail.labelsNamed" = "N";
          "SpectrumDetail.off" = "Q";
          "SpectrumDetail.bars" = "W";
          "SpectrumDetail.curve" = "E";
          "SpectrumDetail.radial" = "V";
          "SettingsDetail.inhibitorsRefresh" = "F";
          "SettingsDetail.blur" = "B";
          "SettingsDetail.reset" = "R";
          "ResetList.open" = "SHIFT+R";
          "ResetList.close" = "ESC";
          "ResetList.field1" = "1";
          "ResetList.field2" = "2";
          "ResetList.field3" = "3";
          "ResetList.field4" = "4";
          "ResetList.field5" = "5";
          "ResetList.field6" = "6";
          "ResetList.field7" = "7";
          "ResetList.field8" = "8";
          "ResetList.field9" = "9";
          "ResetList.field10" = "0";
          "ResetList.field11" = "SHIFT+1";
          "ResetList.field12" = "SHIFT+2";
          "ResetList.field13" = "SHIFT+3";
          "ResetList.field14" = "SHIFT+4";
          "ResetList.field15" = "SHIFT+5";
          "ResetList.field16" = "SHIFT+6";
          "ResetList.field17" = "SHIFT+7";
          "ResetList.field18" = "SHIFT+8";
          "ResetList.field19" = "SHIFT+9";
          "ResetList.field20" = "SHIFT+0";
          "ResetList.field21" = "Q";
          "ResetList.field22" = "W";
          "ResetList.field23" = "E";
          "ResetList.field24" = "A";
          "ResetList.field25" = "S";
          "ResetList.field26" = "D";
          "ResetList.field27" = "Z";
          "ResetList.field28" = "X";
          "ResetList.field29" = "C";
          "ResetList.field30" = "V";
          "SettingsDetail.adjust" = "NAV_HORIZONTAL";
          "SettingsDetail.editDuration" = "G";
          "SettingsDetail.select" = "NAV_VERTICAL";
          "SettingsDetail.presentation" = "P";
          "SettingsDetail.history" = "Y";
          "SettingsDetail.quietHours" = "Q";
          "SettingsDetail.nightResume" = "N";
          "SettingsDetail.nightPauseUntil" = "SHIFT+U";
          "SystemContent.alerts" = "A";
          "SystemContent.audioAdjust" = "NAV_HORIZONTAL";
          "SystemContent.audioLevel" = "NAV_HORIZONTAL";
          "SystemContent.audioSelect" = "NAV_VERTICAL";
          "SystemContent.bluetooth" = "G";
          "SystemContent.captures" = "C";
          "SystemContent.displays" = "SHIFT+Y";
          "SystemContent.legend.activate_confirm" = "ENTER";
          "SystemContent.legend.activate_open_submenu" = "ENTER / →";
          "SystemContent.legend.activate_selected_setting_exit_parameter_focus" = "ENTER / ESC";
          "SystemContent.legend.adjust_selected_level" = "NAV_HORIZONTAL";
          "SystemContent.legend.advanced_network_editor" = {
            actions = [ "NetworkPanel.advanced" ];
          };
          "SystemContent.legend.apply_selected_theme_cancel_applying" = {
            actions = [
              "ThemePanel.apply"
              "ThemePanel.cancel"
            ];
          };
          "SystemContent.legend.apply_to_selected_output" = {
            actions = [ "WallpaperPanel.set" ];
          };
          "SystemContent.legend.audio_selection" = {
            actions = [ "SystemContent.audioSelect" ];
          };
          "SystemContent.legend.back" = "← / ESC";
          "SystemContent.legend.bluetooth_radio_discovery" = {
            actions = [
              "BluetoothPanel.radio"
              "BluetoothPanel.scan"
            ];
          };
          "SystemContent.legend.cancel_deletion_back_to_controls" = "ESC";
          "SystemContent.legend.choose_audio_device_mute_microphone" = {
            actions = [
              "AudioDeviceControl.chooser"
              "AudioDeviceControl.muteMicrophone"
            ];
          };
          "SystemContent.legend.choose_monitor_all_outputs" = {
            actions = [ "WallpaperPanel.display" ];
          };
          "SystemContent.legend.choose_theme_in_the_grid" = "NAV_ALL";
          "SystemContent.legend.choose_thumbnail" = "NAV_ALL";
          "SystemContent.legend.close" = "ESC";
          "SystemContent.legend.confirm_move_to_trash" = {
            actions = [
              "RecordingLibrary.delete"
              "RecordingLibrary.confirmDelete"
            ];
            separator = " · ";
          };
          "SystemContent.legend.connect_disconnect" = {
            actions = [ "BluetoothPanel.activate" ];
          };
          "SystemContent.legend.details_refresh_current_view" = {
            actions = [
              "NetworkPanel.detail"
              "NetworkPanel.refresh"
            ];
          };
          "SystemContent.legend.edit_or_copy_selected_image" = {
            actions = [
              "RecordingLibrary.edit"
              "RecordingLibrary.copy"
            ];
          };
          "SystemContent.legend.esc" = "ESC";
          "SystemContent.legend.fit_fill_reset" = {
            actions = [
              "WallpaperPanel.fit"
              "WallpaperPanel.default"
            ];
          };
          "SystemContent.legend.h_l" = "NAV_HORIZONTAL";
          "SystemContent.legend.hardware_display_brightness_and_volume_style_osd" = {
            template = "BRIGHTNESS UP/DOWN";
            literal = true;
          };
          "SystemContent.legend.join_disconnect" = {
            actions = [ "NetworkPanel.connect" ];
          };
          "SystemContent.legend.move_half_a_page" = "U/D · PGUP/PGDN";
          "SystemContent.legend.mute_selected_output_input_or_stream" = "M / ENTER";
          "SystemContent.legend.mute_stream_mute_mic_choose_device" = {
            actions = [
              "AudioDeviceControl.mute"
              "AudioDeviceControl.muteMicrophone"
              "AudioDeviceControl.chooser"
            ];
          };
          "SystemContent.legend.navigate_actions" = "NAV_ALL";
          "SystemContent.legend.open_corresponding_system_control" = {
            actions = [
              "SystemContent.themes"
              "SystemContent.wallpaper"
              "SystemContent.session"
              "SystemContent.network"
              "SystemContent.bluetooth"
              "SystemContent.resources"
              "SystemContent.captures"
              "SystemContent.displays"
              "SystemContent.statusInspection"
            ];
          };
          "SystemContent.legend.open_selected_capture" = {
            actions = [ "RecordingLibrary.open" ];
          };
          "SystemContent.legend.page_selection" = "U/D · PGUP/PGDN";
          "SystemContent.legend.pair_trust_forget" = {
            actions = [
              "BluetoothPanel.pair"
              "BluetoothPanel.trust"
              "BluetoothPanel.forget"
            ];
          };
          "SystemContent.legend.refresh_captures" = {
            actions = [ "RecordingLibrary.refresh" ];
          };
          "SystemContent.legend.refresh_now" = {
            actions = [ "ResourceDashboard.refresh" ];
          };
          "SystemContent.legend.scroll_controls" = "U/D · PGUP/PGDN";
          "SystemContent.legend.search_themes" = {
            actions = [ "ThemePanel.search" ];
          };
          "SystemContent.legend.search_wallpapers" = {
            actions = [ "WallpaperPanel.search" ];
          };
          "SystemContent.legend.select_activate_tray_app" = "[ / ] · ENTER";
          "SystemContent.legend.select_clip_half_page" = "NAV_VERTICAL · U/D · PGUP/PGDN";
          "SystemContent.legend.select_device" = "NAV_VERTICAL · U/D · PGUP/PGDN";
          "SystemContent.legend.select_item" = "NAV_VERTICAL · U/D · PGUP/PGDN";
          "SystemContent.legend.select_network" = "NAV_VERTICAL · U/D · PGUP/PGDN";
          "SystemContent.legend.select_output_input_or_stream_half_page" =
            "NAV_VERTICAL · TAB/SHIFT+TAB · U/D · PGUP/PGDN";
          "SystemContent.legend.slider_selection" = "NAV_VERTICAL · TAB/SHIFT+TAB";
          "SystemContent.legend.switch_between_sampled_resource_history_and_per_core_cpu_activity" = {
            actions = [ "ResourceDashboard.toggleCores" ];
          };
          "SystemContent.legend.toggle_wi_fi_saved_connections" = {
            actions = [
              "NetworkPanel.toggleWifi"
              "NetworkPanel.saved"
            ];
          };
          "SystemContent.motion" = "-";
          "SystemContent.network" = "F";
          "SystemContent.powerProfile" = "V";
          "SystemContent.reset" = "SHIFT+P";
          "SystemContent.resetCancel" = "ESC";
          "SystemContent.resetConfirm" = "ENTER";
          "SystemContent.resources" = "R";
          "SystemContent.session" = "E";
          "SystemContent.statusInspection" = "SHIFT+K";
          "SystemContent.stayAwake" = "S";
          "SystemContent.tabSelect" = "TAB";
          "SystemContent.themes" = "Q";
          "SystemContent.trayNavigate" = "[ / ]";
          "SystemContent.trayOpen" = "ENTER";
          "TrayMenuView.select" = "NAV_VERTICAL";
          "TrayMenuView.open" = "ENTER";
          "TrayMenuView.back" = "BACKSPACE";
          "TrayMenuView.close" = "ESC";
          "SystemContent.wallpaper" = "W";
          "VhsPanel.adjust" = "NAV_HORIZONTAL";
          "VhsPanel.toggle" = "T";
          "VhsPanel.defaults" = "R";
          "VhsPanel.select" = "NAV_VERTICAL · TAB/SHIFT+TAB";
          "SystemContent.windowTransparency" = "6";
          "ThemePanel.apply" = "ENTER";
          "ThemePanel.cancel" = "X";
          "ThemePanel.logs" = "G";
          "ThemePanel.columns" = "NAV_HORIZONTAL";
          "ThemePanel.rows" = "NAV_VERTICAL";
          "ThemePanel.search" = "/";
          "ThemePanel.favorite" = "V";
          "ThemePanel.favorites" = "B";
          "ThemePanel.polarity" = "C";
          "ThemePanel.previous" = "R";
          "ThemePanel.defaults" = "SHIFT+R";
          "WallpaperPanel.favorite" = "V";
          "WallpaperPanel.favorites" = "B";
          "WallpaperPanel.collection" = "C";
          "WallpaperPanel.rotation" = "S";
          "WallpaperPanel.atmosphere" = "A";
          "WallpaperAtmosphere.toggle" = "T";
          "WallpaperAtmosphere.audio" = "B";
          "WallpaperAtmosphere.audioDetails" = "A";
          "WallpaperAtmosphere.backdrop" = "G";
          "WallpaperAtmosphere.reset" = "R";
          "WallpaperAtmosphere.adjust" = "NAV_HORIZONTAL";
          "WallpaperAtmosphere.select" = "NAV_VERTICAL";
          "WallpaperPolicy.mode.off" = "1";
          "WallpaperPolicy.mode.interval" = "2";
          "WallpaperPolicy.mode.dayNight" = "3";
          "WallpaperPolicy.target" = "G";
          "WallpaperPolicy.period" = "P";
          "WallpaperPolicy.editPeriod" = "SHIFT+P";
          "WallpaperPolicy.favorites" = "B";
          "WallpaperPolicy.collection" = "C";
          "WallpaperPolicy.day" = "SHIFT+D";
          "WallpaperPolicy.night" = "N";
          "WallpaperPolicy.dayEarlier" = "Q";
          "WallpaperPolicy.dayLater" = "E";
          "WallpaperPolicy.nightEarlier" = "A";
          "WallpaperPolicy.nightLater" = "Z";
          "WallpaperPolicy.next" = "ENTER";
          "WallpaperPolicy.defaults" = "R";
          "WallpaperPanel.columns" = "NAV_HORIZONTAL";
          "WallpaperPanel.default" = "R";
          "WallpaperPanel.display" = "M";
          "WallpaperPanel.fit" = "F";
          "WallpaperPanel.rows" = "NAV_VERTICAL";
          "WallpaperPanel.search" = "/";
          "WallpaperPanel.set" = "ENTER";
        };
        help = {
          "ShortcutCheatsheet.board" = "B";
          "ShortcutCheatsheet.layerSet" = "G";
          "ShortcutCheatsheet.zoomEdit" = "Z";
          "ShortcutCheatsheet.zoomFit" = "F";
          "ShortcutCheatsheet.zoomIn" = "=";
          "ShortcutCheatsheet.zoomOut" = "-";
          "ShortcutCheatsheet.panLeft" = "SHIFT+H";
          "ShortcutCheatsheet.panDown" = "SHIFT+J";
          "ShortcutCheatsheet.panUp" = "SHIFT+K";
          "ShortcutCheatsheet.panRight" = "SHIFT+L";
          "ShortcutCheatsheet.viewList" = "1";
          "ShortcutCheatsheet.viewKeyboard" = "2";
          "ShortcutCheatsheet.modifiers" = "M";
          "ShortcutCheatsheet.layerPrevious" = "[";
          "ShortcutCheatsheet.layerNext" = "]";
          "ShortcutCheatsheet.legend.keys" = "NAV_ALL";
          "ShortcutCheatsheet.legend.pan" = {
            actions = [
              "ShortcutCheatsheet.legend.panActions"
              "ShortcutCheatsheet.legend.panArrows"
            ];
            separator = " · ";
          };
          "ShortcutCheatsheet.legend.panActions" = {
            actions = [
              "ShortcutCheatsheet.panLeft"
              "ShortcutCheatsheet.panDown"
              "ShortcutCheatsheet.panUp"
              "ShortcutCheatsheet.panRight"
            ];
            compactModifiers = true;
            separator = "/";
          };
          "ShortcutCheatsheet.legend.panArrows" = {
            actions = [
              "ShortcutCheatsheet.panArrowLeft"
              "ShortcutCheatsheet.panArrowDown"
              "ShortcutCheatsheet.panArrowUp"
              "ShortcutCheatsheet.panArrowRight"
            ];
            compactModifiers = true;
            separator = "/";
          };
          "ShortcutCheatsheet.panArrowLeft" = "NAV_KEY_LEFT_ARROW_SHIFT";
          "ShortcutCheatsheet.panArrowDown" = "NAV_KEY_DOWN_ARROW_SHIFT";
          "ShortcutCheatsheet.panArrowUp" = "NAV_KEY_UP_ARROW_SHIFT";
          "ShortcutCheatsheet.panArrowRight" = "NAV_KEY_RIGHT_ARROW_SHIFT";
          "ShortcutCheatsheet.back" = "ESC";
          "ShortcutCheatsheet.close" = "ESC";
          "ShortcutCheatsheet.halfPageDown" = "D";
          "ShortcutCheatsheet.halfPageUp" = "U";
          "ShortcutCheatsheet.legend.half_page_up_down" = {
            actions = [
              "ShortcutCheatsheet.halfPageUp"
              "ShortcutCheatsheet.halfPageDown"
            ];
          };
          "ShortcutCheatsheet.locate" = "ENTER";
          "ShortcutCheatsheet.navigate" = "TAB";
          "ShortcutCheatsheet.pageDown" = "PGDN";
          "ShortcutCheatsheet.pageUp" = "PGUP";
          "ShortcutCheatsheet.page" = {
            actions = [
              "ShortcutCheatsheet.pageUp"
              "ShortcutCheatsheet.pageDown"
            ];
          };
          "ShortcutCheatsheet.scroll" = "NAV_VERTICAL";
          "ShortcutCheatsheet.scrollSearch" = "NAV_VERTICAL_ARROWS";
          "ShortcutCheatsheet.search" = "/";
        };
        hub = {
          "HubTabs.help" = "?";
          "ShellExpansionHost.back" = "ESC";
          "ShellExpansionHost.closeAll" = "SHIFT+ESC";
          "ShellExpansionHost.controlsPageDown" = "D";
          "ShellExpansionHost.controlsPageUp" = "U";
          "ShellExpansionHost.helpArrowDown" = "NAV_KEY_DOWN_ARROW";
          "ShellExpansionHost.helpArrowUp" = "NAV_KEY_UP_ARROW";
          "ShellExpansionHost.helpClose" = "Esc";
          "ShellExpansionHost.helpDown" = "NAV_KEY_DOWN_PRIMARY";
          "ShellExpansionHost.helpOpen" = "?";
          "ShellExpansionHost.labels" = ";";
          "ShellExpansionHost.helpPage" = "U/D · PGUP/PGDN";
          "ShellExpansionHost.helpPageDown" = "D";
          "ShellExpansionHost.helpPageUp" = "U";
          "ShellExpansionHost.helpPgDown" = "PgDown";
          "ShellExpansionHost.helpPgUp" = "PgUp";
          "ShellExpansionHost.helpScroll" = "NAV_VERTICAL";
          "ShellExpansionHost.helpUp" = "NAV_KEY_UP_PRIMARY";
          "ShellExpansionHost.legend.choose_visible_calendars" = {
            actions = [ "CalendarContent.calendars" ];
          };
          "ShellExpansionHost.legend.close_home" = "ESC";
          "ShellExpansionHost.legend.close_weather" = "ESC";
          "ShellExpansionHost.legend.dismiss_selected_notification" = {
            actions = [ "NotificationCard.dismiss" ];
          };
          "ShellExpansionHost.legend.esc" = "ESC";
          "ShellExpansionHost.legend.expand_group_or_open_selected_notification" = {
            actions = [ "NotificationContent.expand" ];
          };
          "ShellExpansionHost.legend.go_to_today" = {
            actions = [ "CalendarContent.today" ];
          };
          "ShellExpansionHost.legend.navigate_notifications" = "NAV_VERTICAL";
          "ShellExpansionHost.legend.open_forecast" = {
            actions = [ "WeatherSummary.forecast" ];
          };
          "ShellExpansionHost.legend.previous_next_day" = "NAV_HORIZONTAL";
          "ShellExpansionHost.legend.previous_next_month" = "NAV_VERTICAL";
          "ShellExpansionHost.legend.refresh_agenda" = {
            actions = [ "CalendarContent.refresh" ];
          };
          "ShellExpansionHost.legend.select_a_notification_group" = "NAV_HORIZONTAL";
          "ShellExpansionHost.legend.toggle_read_mark_all_read" = {
            actions = [
              "NotificationCard.mark"
              "NotificationContent.markAllRead"
            ];
          };
          "ShellExpansionHost.legend.toggle_silence_clear_history" = {
            actions = [
              "NotificationContent.silent"
              "NotificationContent.clearAll"
            ];
          };
          "ShellExpansionHost.page" = "PGUP/PGDN";
          "ShellExpansionHost.pageDown" = "PgDown";
          "ShellExpansionHost.pageUp" = "PgUp";
          "ShellExpansionHost.scroll" = "U/D";
          "ShellExpansionHost.stopRecording" = "Shift+Q";
        };
        media = {
          "MediaContent.close" = "ESC";
          "MediaContent.longer" = "=";
          "MediaContent.lyrics" = "Y";
          "MediaContent.player" = "P";
          "MediaContent.raise" = "E";
          "MediaContent.prefer" = "F";
          "MediaContent.preferReset" = "SHIFT+F";
          "MediaContent.rateDown" = "SHIFT+A";
          "MediaContent.rateUp" = "SHIFT+D";
          "MediaContent.editSeek" = "T";
          "MediaContent.editRate" = "SHIFT+T";
          "MediaContent.repeat" = "R";
          "MediaContent.shorter" = "-";
          "MediaContent.shuffle" = "S";
          "MediaContent.visualizer" = "V";
          "MediaTransport.back" = "NAV_KEY_LEFT_PRIMARY";
          "MediaTransport.backArrow" = "NAV_KEY_LEFT_ARROW";
          "MediaTransport.forward" = "NAV_KEY_RIGHT_PRIMARY";
          "MediaTransport.forwardArrow" = "NAV_KEY_RIGHT_ARROW";
          "MediaTransport.next" = ".";
          "MediaTransport.play" = "SPACE";
          "MediaTransport.previous" = ",";
        };
        mixer = {
          "AudioMixerContent.effectsToggle" = "B";
          "AudioMixerContent.hardware" = "G";
          "AudioHardwareSettings.refresh" = "R";
          "AudioHardwareSettings.select" = "NAV_VERTICAL";
          "AudioHardwareSettings.device" = "NAV_HORIZONTAL";
          "AudioHardwareSettings.devicePicker" = "SHIFT+D";
          "AudioHardwareSettings.apply" = "ENTER";
          "AudioMixerContent.balanceLeft" = "NAV_KEY_LEFT_PRIMARY_SHIFT";
          "AudioMixerContent.balanceRight" = "NAV_KEY_RIGHT_PRIMARY_SHIFT";
          "AudioMixerContent.balanceReset" = "C";
          "AudioMixerContent.effectsOpen" = "E";
          "AudioMixerContent.effectsRefresh" = "R";
          "AudioMixerContent.effectsPresets" = "F";
          "AudioMixerContent.level" = "NAV_HORIZONTAL";
          "AudioMixerContent.select" = "NAV_VERTICAL";
          "AudioStreamControl.mute" = "M";
        };
        overview = {
          "OverviewPanel.all" = "A";
          "OverviewPanel.close" = "ESC";
          "OverviewPanel.destination" = "1–0";
          "OverviewPanel.move" = "M";
          "OverviewPanel.moveCancel" = "ESC";
          "OverviewPanel.moveConfirm" = "ENTER";
          "OverviewPanel.navigate" = "NAV_ALL";
          "OverviewPanel.open" = "ENTER";
          "OverviewPanel.target" = "NAV_HORIZONTAL";
          "OverviewPanel.toggleFloating" = "F";
          "OverviewPanel.togglePin" = "P";
          "OverviewPanel.toggleGroup" = "G";
          "OverviewPanel.groupPrevious" = "SHIFT+H";
          "OverviewPanel.groupNext" = "SHIFT+L";
          "OverviewPanel.joinGroupLeft" = "SHIFT+J";
          "OverviewPanel.joinGroupRight" = "SHIFT+K";
          "OverviewPanel.appRules" = "SHIFT+W";
          "OverviewPanel.ruleFloat" = "SHIFT+F";
          "OverviewPanel.rulePrivate" = "SHIFT+P";
          "OverviewPanel.ruleWorkspace" = "SHIFT+S";
          "OverviewPanel.ruleOpacity" = "SHIFT+T";
          "OverviewPanel.ruleSizeWidth" = "SHIFT+Y";
          "OverviewPanel.ruleSizeHeight" = "SHIFT+U";
          "OverviewPanel.ruleSizeApply" = "SHIFT+A";
          "OverviewPanel.ruleReset" = "SHIFT+R";
          "OverviewPanel.layoutDwindle" = "SHIFT+D";
          "OverviewPanel.layoutMaster" = "SHIFT+M";
          "OverviewPanel.layoutScrolling" = "SHIFT+S";
          "OverviewPanel.layoutMonocle" = "SHIFT+O";
          "OverviewPanel.layoutDefault" = "SHIFT+R";
          "OverviewPanel.workspace" = "1–0";
        };
        palette = {
          "BitwardenDetails.copy" = "ENTER";
          "BitwardenDetails.copyAlternate" = "C";
          "BitwardenDetails.reveal" = "R";
          "BitwardenDetails.open" = "O";
          "BitwardenDetails.select" = "NAV_VERTICAL";
          "BitwardenDetails.page" = "U/D · PGUP/PGDN";
          "BitwardenView.sync" = "Q";
          "BitwardenView.lock" = "W";
          "BitwardenView.logout" = "E";
          "BitwardenView.timeout" = "R";
          "BitwardenView.generate" = "T";
          "BitwardenGenerator.select" = "NAV_VERTICAL";
          "BitwardenGenerator.adjust" = "NAV_HORIZONTAL";
          "BitwardenGenerator.activate" = "SPACE";
          "BitwardenGenerator.generate" = "G";
          "BitwardenGenerator.copy" = "C";
          "BitwardenGenerator.reveal" = "V";
          "BitwardenGenerator.mode" = "T";
          "ClipboardPaletteView.all" = "Q";
          "ClipboardPaletteView.text" = "W";
          "ClipboardPaletteView.images" = "E";
          "ClipboardPaletteView.pinned" = "R";
          "ClipboardPaletteView.clear" = "BACKSPACE";
          "CommandPalette.actionMenu" = "ALT+ENTER";
          "CommandPalette.detailAdjust" = "NAV_HORIZONTAL";
          "CommandPalette.detailPage" = "U/D · PGUP/PGDN";
          "CommandPalette.actions" = "ALT+3";
          "CommandPalette.apps" = "ALT+2";
          "CommandPalette.back" = "ESC";
          "CommandPalette.closeAll" = "SHIFT+ESC";
          "CommandPalette.confirm" = "ENTER";
          "CommandPalette.emoji" = "ALT+4";
          "CommandPalette.execute" = "ENTER";
          "CommandPalette.help" = "?";
          "CommandPalette.legendEnter" = "ENTER";
          "CommandPalette.legendModes" = "ALT+1–4";
          "CommandPalette.legendPage" = "U/D · PGUP/PGDN";
          "CommandPalette.legendSelect" = "NAV_VERTICAL";
          "CommandPalette.legendShiftEnter" = "SHIFT+ENTER";
          "CommandPalette.legendTab" = "TAB";
          "CommandPalette.navigate" = "TAB";
          "CommandPalette.navigateSearch" = "NAV_VERTICAL_ARROWS";
          "CommandPalette.pageResults" = "U/D · PGUP/PGDN";
          "CommandPalette.promptCancel" = "ESC";
          "CommandPalette.promptConfirm" = "ENTER";
          "CommandPalette.resultActions" = "ALT+ENTER";
          "CommandPalette.resultBack" = "ESC";
          "CommandPalette.select" = "NAV_VERTICAL";
          "CommandPalette.selectResults" = "NAV_VERTICAL";
          "CommandPalette.unified" = "ALT+1";
        };
        polkit = {
          "PolkitDialog.authorize" = "ENTER";
          "PolkitDialog.cancel" = "ESC";
          "PolkitDialog.identity" = "CTRL+I";
        };
        resize = {
          "ResizeOverlay.balance" = "B";
          "ResizeOverlay.done" = "ESC";
          "ResizeOverlay.doneAlternate" = "R";
          "ResizeOverlay.inspect" = "S";
          "ResizeOverlay.legend.move" = "NAV_KEY_RIGHT_PRIMARY";
          "ResizeOverlay.legend.move_left" = "NAV_KEY_LEFT_PRIMARY";
          "ResizeOverlay.legend.move_down" = "NAV_KEY_DOWN_PRIMARY";
          "ResizeOverlay.legend.move_up" = "NAV_KEY_UP_PRIMARY";
          "ResizeOverlay.reverse" = "SHIFT";
        };
        status = {
          "StatusContent.close" = "ESC";
          "StatusContent.refresh" = "R";
          "StatusContent.copy" = "C";
          "StatusContent.permissions" = "SHIFT+P";
          "StatusContent.revoke" = "SHIFT+X";
          "StatusContent.confirmRevoke" = "ENTER";
          "StatusContent.cancelRevoke" = "ESC";
        };
        weather = {
          "WeatherContent.refresh" = "R";
          "WeatherContent.location" = "C";
          "WeatherContent.applyLocation" = "ENTER";
          "WeatherContent.units" = "SHIFT+U";
          "WeatherContent.reset" = "SHIFT+D";
        };
      };
    in
    assert
      byScope.palette."CommandPalette.promptConfirm" == "ENTER"
      && byScope.palette."CommandPalette.promptCancel" == "ESC"
      && !(builtins.hasAttr "CommandPalette.promptConfirm" actions)
      && !(builtins.hasAttr "CommandPalette.promptCancel" actions)
      && !(builtins.hasAttr "Return" (overrides.palette or { }))
      && !(builtins.hasAttr "Escape" (overrides.palette or { }))
      || builtins.throw "Credential prompts reserve Enter to confirm and Escape to cancel; printable action bindings cannot override text entry.";
    builtins.listToAttrs (
      builtins.concatMap (
        scope:
        map (
          action:
          let
            binding = byScope.${scope}.${action};
          in
          {
            name = action;
            value = {
              inherit scope;
            }
            // (if builtins.isAttrs binding then binding else { template = binding; });
          }
        ) (builtins.attrNames byScope.${scope})
      ) (builtins.attrNames byScope)
    );
}
