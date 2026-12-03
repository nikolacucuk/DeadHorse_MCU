let
  # Resolve tools exclusively from the ASIC flake's checked-in flake.lock.
  asic = builtins.getFlake "path:${toString ../../../asic}";
  pkgs = asic.legacyPackages.x86_64-linux;
  yosysWithSlang = pkgs.writeShellScriptBin "yosys" (
    builtins.replaceStrings [ "\r" ] [ "" ] ''
      exec ${pkgs.yosys}/bin/yosys \
        -m ${pkgs.yosys-slang}/share/yosys/plugins/slang.so "$@"
    ''
  );
in
pkgs.mkShell {
  packages = [
    yosysWithSlang
    pkgs.yosys-slang
    pkgs.bitwuzla
  ];
}
