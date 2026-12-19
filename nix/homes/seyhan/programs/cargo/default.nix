{pkgs, ...}: {
  home.packages = [
    pkgs.cargo-sweep
    pkgs.mold
  ];

  programs.cargo = {
    enable = true;
    package = null;
    settings.target.x86_64-unknown-linux-gnu.rustflags = [
      "-C"
      "link-arg=-B${pkgs.mold}/bin"
      "-C"
      "link-arg=-fuse-ld=mold"
    ];
  };
}
