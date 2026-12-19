{lib, ...}: let
  inherit (lib.modules) mkRemovedOptionModule;
  inherit (lib.options) mkOption;
  inherit (lib.types) bool lines nullOr str;
in {
  imports = [
    (mkRemovedOptionModule ["modules" "device" "type"] ''
      Removed, because nothing read it. Use the exact fact a module needs,
      such as modules.device.hasBluetooth, and declare a new one next to the
      module that reads it
    '')
  ];

  options.modules.device = {
    hasBluetooth = mkOption {
      type = bool;
      default = false;
      description = ''
        Whether the machine has a bluetooth radio

        This describes the hardware only. Set modules.system.bluetooth.enable
        to run the stack
      '';
    };

    hasSound = mkOption {
      type = bool;
      default = true;
      description = ''
        Whether the machine has an audio device

        True by default, because almost every machine has one. Set
        modules.system.audio.enable to run pipewire on it
      '';
    };

    wirelessInterface = mkOption {
      type = nullOr str;
      default = null;
      example = "wlp0s20f3";
      description = ''
        Name of the wireless interface under
        networking.usePredictableInterfaceNames

        The name comes from where the card sits on the bus, so it survives a
        reboot. DPI bypass rules and the bar both read it. Use null on a
        machine with no wireless radio
      '';
    };

    wiredInterface = mkOption {
      type = nullOr str;
      default = null;
      example = "enp6s0";
      description = ''
        Name of the ethernet interface under
        networking.usePredictableInterfaceNames

        DPI bypass rules cover it as well as the wireless interface. A host
        with a port that leaves this unset has no protection over a cable.
        Use null on a machine with no ethernet port
      '';
    };

    cpuThermal = {
      hwmonPath = mkOption {
        type = nullOr str;
        default = null;
        example = "/sys/devices/platform/coretemp.0/hwmon";
        description = ''
          Absolute hwmon directory exposing the CPU package temperature sensor

          Waybar omits the temperature widget when this is null, so machines
          with a different thermal driver do not fail on a missing path
        '';
      };

      inputFilename = mkOption {
        type = str;
        default = "temp1_input";
        description = "Sensor filename inside modules.device.cpuThermal.hwmonPath";
      };
    };

    outputs = mkOption {
      type = lines;
      default = "";
      description = ''
        Niri output blocks in KDL syntax for the monitors attached to this machine

        Kept per host so another machine never inherits display modes or
        disabled internal panels from this host
      '';
    };
  };
}
