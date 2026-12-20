{lib, ...}: let
  inherit (lib.modules) mkRemovedOptionModule;
  inherit (lib.options) mkOption;
  inherit (lib.types) bool lines nullOr str;
in {
  imports = [
    (mkRemovedOptionModule ["modules" "device" "type"] ''
      Removed because nothing read it. Use a specific hardware flag like modules.device.hasBluetooth instead
    '')
  ];

  options.modules.device = {
    hasBluetooth = mkOption {
      type = bool;
      default = false;
      description = "Whether this machine has bluetooth hardware (enable the stack via modules.system.bluetooth.enable)";
    };

    hasSound = mkOption {
      type = bool;
      default = true;
      description = "Whether this machine has audio hardware (enable pipewire via modules.system.audio.enable)";
    };

    wirelessInterface = mkOption {
      type = nullOr str;
      default = null;
      example = "wlp0s20f3";
      description = "Wireless interface name used by zapret and waybar, or null if there is no wifi";
    };

    wiredInterface = mkOption {
      type = nullOr str;
      default = null;
      example = "enp6s0";
      description = "Ethernet interface name used by zapret, or null if there is no wired port";
    };

    cpuThermal = {
      hwmonPath = mkOption {
        type = nullOr str;
        default = null;
        example = "/sys/devices/platform/coretemp.0/hwmon";
        description = "hwmon directory for CPU package temperature, or null to hide the waybar widget";
      };

      inputFilename = mkOption {
        type = str;
        default = "temp1_input";
        description = "Temperature file inside modules.device.cpuThermal.hwmonPath";
      };
    };

    outputs = mkOption {
      type = lines;
      default = "";
      description = "Per-host niri output blocks in KDL syntax";
    };
  };
}
