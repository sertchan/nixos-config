{
  osConfig,
  lib,
  ...
}: let
  inherit (lib.attrsets) optionalAttrs;
  inherit (lib.lists) optionals;

  dev = osConfig.modules.device;
  sys = osConfig.modules.system;

  hasWireless = dev.wirelessInterface != null;
  hasWired = dev.wiredInterface != null;
  hasCpuThermal = dev.cpuThermal.hwmonPath != null;
  pollingInterval = 1;
  outerGap = 8;
  warningThreshold = 80;
  criticalThreshold = 95;

  horizontalGroup = modules: {
    orientation = "horizontal";
    inherit modules;
  };

  networkDefaults = {
    interval = pollingInterval;
    format-disconnected = "";
    format-disabled = "";
    tooltip = false;
  };
in {
  programs.waybar = {
    enable = true;

    settings.mainBar =
      {
        layer = "bottom";
        position = "top";
        no-center = true;
        height = 28;
        spacing = 4;
        margin-top = outerGap;
        margin-left = outerGap;
        margin-right = outerGap;

        modules-left = [
          "niri/workspaces"
          "niri/window"
        ];
        modules-right = [
          "group/connectivity"
          "group/system"
          "group/io"
          "group/time"
        ];

        "niri/workspaces" = {
          format = "{icon}";
          format-icons = {
            "1" = "I";
            "2" = "II";
            "3" = "III";
            "4" = "IV";
            "5" = "V";
            "6" = "VI";
            "7" = "VII";
            "8" = "VIII";
            "9" = "IX";
            "10" = "X";
          };
        };

        "niri/window" = {
          format = "{}";
          max-length = 300;
        };

        "group/connectivity" = horizontalGroup (
          ["tray"]
          ++ optionals hasWired ["network#2"]
          ++ optionals hasWireless ["network"]
          ++ optionals sys.bluetooth.enable ["bluetooth"]
        );

        tray = {
          tooltip = false;
          icon-size = 14;
          spacing = 2;
        };

        "group/system" = horizontalGroup (
          optionals hasCpuThermal ["temperature"]
          ++ [
            "cpu"
            "memory"
          ]
        );

        cpu = {
          interval = pollingInterval;
          tooltip = false;
          format = "  {usage}%";
          states = {
            warning = warningThreshold;
            critical = criticalThreshold;
          };
        };

        memory = {
          interval = pollingInterval;
          format = "  {used:0.1f}G";
        };

        "group/io" = horizontalGroup (
          ["niri/language"]
          ++ optionals sys.audio.enable ["wireplumber"]
        );

        "niri/language" = {
          format = "  {}";
          format-en = "EN";
          format-tr = "TR";
        };

        "group/time" = horizontalGroup [
          "clock"
          "clock#2"
        ];

        clock.format = "{:%d/%m/%Y}";
        "clock#2".format = "{:%H:%M}";
      }
      // optionalAttrs hasCpuThermal {
        temperature = {
          interval = pollingInterval;
          hwmon-path-abs = dev.cpuThermal.hwmonPath;
          input-filename = dev.cpuThermal.inputFilename;
          tooltip = false;
          warning-threshold = warningThreshold;
          critical-threshold = criticalThreshold;
          format = "󰏈  {temperatureC}°C";
        };
      }
      // optionalAttrs hasWireless {
        network =
          networkDefaults
          // {
            interface = dev.wirelessInterface;
            format = "{icon}  {essid}";
            format-linked = "󰤩  Connecting";
            format-icons = [
              "󰤯"
              "󰤟"
              "󰤢"
              "󰤥"
              "󰤨"
            ];
          };
      }
      // optionalAttrs hasWired {
        "network#2" =
          networkDefaults
          // {
            interface = dev.wiredInterface;
            format = "󰈀  Connected";
            format-linked = "󰈀  Connecting";
          };
      }
      // optionalAttrs sys.bluetooth.enable {
        bluetooth = {
          tooltip = false;
          format-on = "";
          format-no-controller = "";
          format-connected = "󰂯 {device_alias}";
          format-off = "󰂯 Down";
          format-disabled = "󰂯 Disabled";
        };
      }
      // optionalAttrs sys.audio.enable {
        wireplumber = {
          tooltip = false;
          format = "{icon}  {volume}%";
          format-muted = "  Muted";
          format-icons = [
            ""
            ""
            ""
          ];
        };
      };
  };
}
