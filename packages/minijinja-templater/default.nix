# See https://numtide.github.io/blueprint/main/getting-started/folder_structure/#per-system
{
  pkgs, # equivalent to 'perSystem.nixpkgs'
  #perSystem,
  ...
}:
pkgs.rustPlatform.buildRustPackage {
  pname = "minijinja-templater";
  version = "0.1.0";

  src = ./.;

  cargoLock = {
    lockFile = ./Cargo.lock;
  };

  meta = with pkgs.lib; {
    description = "Render MiniJinja templates with a shell command function";
    license = licenses.mit;
    mainProgram = "minijinja-templater";
  };
}
