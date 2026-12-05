{ lib, system, ... }:

lib.optionalAttrs (lib.systems.elaborate system).isDarwin {
  system.defaults = {
    dock = {
      autohide = true;
      mineffect = "scale";
      mru-spaces = false;
      orientation = "bottom";
      show-recents = false;
      tilesize = 47;
    };
    finder = {
      FXPreferredViewStyle = "Nlsv";
      ShowPathbar = true;
      ShowStatusBar = true;
    };
    screencapture = {
      show-thumbnail = false;
      target = "clipboard";
    };
    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
    };
    WindowManager = {
      EnableStandardClickToShowDesktop = false;
      GloballyEnabled = false;
    };
    spaces.spans-displays = false;
    NSGlobalDomain = {
      AppleKeyboardUIMode = 3;
      ApplePressAndHoldEnabled = false;
      AppleShowScrollBars = "Always";
      InitialKeyRepeat = 15;
      KeyRepeat = 2;
      NSAutomaticPeriodSubstitutionEnabled = false;
    };
  };
}
