# The tools to build the iPhone app with a real Xcode, which `xcodes` installs. Nix's own Apple SDK sets DEVELOPER_DIR and
# SDKROOT, which hide it. mkShellNoCC leaves that SDK out, but a shell around this one, as from direnv, may have set them.
{ pkgs }:
let
  # Ahead of whatever an outer shell has under the same names, such as Nix's own xcrun.
  apple = pkgs.runCommandLocal "apple-tools" { } ''
    mkdir -p $out/bin
    for tool in clang codesign swift swiftc xcode-select xcodebuild xcrun; do ln -s /usr/bin/$tool $out/bin/$tool; done
  '';
in
pkgs.mkShellNoCC {
  packages = [ apple ] ++ (with pkgs; [ go just libwebp nodejs swiftformat xcbeautify xcodegen xcodes ]);
  shellHook = ''
    unset DEVELOPER_DIR SDKROOT
    # xcodebuild takes build settings from the environment too, so an outer shell's compiler would get into the build.
    unset AR AS CC CXX LD NM OBJCOPY OBJDUMP RANLIB SIZE STRINGS STRIP MACOSX_DEPLOYMENT_TARGET
    unset ''${!NIX_CFLAGS_COMPILE@} ''${!NIX_LDFLAGS@} ''${!NIX_CC@}
  '';
}
