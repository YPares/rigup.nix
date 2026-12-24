self:
{
  pkgs,
  riglib,
  ...
}:
let
  inherit (pkgs) lib;
in
{
  config.entrypoint =
    rig:
    let
      # MCP servers configuration
      mcpConfigJson = riglib.toJSON {
        mcpServers = lib.mapAttrs (
          name: def:
          if def ? command then
            {
              type = "stdio";
              command = lib.getExe def.command;
            }
          else
            {
              type = if def.useSSE then "sse" else "http";
              inherit (def) url;
            }
            // lib.optionalAttrs (def.headers != { }) { inherit (def) headers; }
        ) rig.mcpServers;
      };
    in
    # Return a folder derivation with bin/ subfolder
    pkgs.writeShellScriptBin "cursor-setup" ''
      set -euo pipefail

      info() {
        printf "> \033[0;36m%s\033[0m\n" "$1" >&2
      }

      warn() {
        printf "> \033[0;33m%s\033[0m\n" "$1" >&2
      }

      err() {
        printf "> \033[0;31m%s\033[0m\n" "$1" >&2
      }

      is-ignored () {
        ${lib.getExe pkgs.git} check-ignore "$1" > /dev/null
      }

      cp-if-ignored() {
        src="$1"
        dest="$2"
        if is-ignored "$dest"; then
          cp "$src" "$dest"
          chmod +w "$dest"
          info "Overwrote $dest"
        else
          err "$dest is not gitignored. Will not write it"
          exit 1
        fi
      }

      CURSOR_CONFIG_DIR=".cursor"

      if [ ! -d "$CURSOR_CONFIG_DIR" ]; then
        err "$CURSOR_CONFIG_DIR folder does not exist. Create it first"
        exit 1
      fi

      mkdir -p "$CURSOR_CONFIG_DIR/rules"

      cp-if-ignored "${pkgs.writeText "rig-activate.sh" ''
        export PATH="${rig.toolRoot}/bin:$PATH"
      ''}" "$CURSOR_CONFIG_DIR/rig-activate.sh"

      cp-if-ignored "${mcpConfigJson}" "$CURSOR_CONFIG_DIR/mcp.json"

      ${lib.optionalString (rig.promptCommands != { }) ''
        mkdir -p "$CURSOR_CONFIG_DIR/commands"
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (cmdName: cmd: ''
            ${lib.optionalString cmd.useSubAgent ''
              warn "Ignoring useSubAgent in ${cmdName} (cursor does not support running commands in subagents)"
            ''}
            cmdPath="$CURSOR_CONFIG_DIR/commands/rig:${cmdName}.md"
            cp-if-ignored "${pkgs.writeText "cursor-command.md" ''
              <!-- ${cmd.description} -->

              ${cmd.template}
            ''}" "$cmdPath"
          '') rig.promptCommands
        )}
      ''}

      cp-if-ignored "${pkgs.writeText "rig-manifest.mdc" ''
        ---
        alwaysApply: true
        ---

        ${
          builtins.readFile (
            rig.manifest.override {
              manifestFileName = "rig-manifest.mdc";
              shownActivationScript = ".cursor/rig-activate.sh";
            }
          )
        }        
      ''}" "$CURSOR_CONFIG_DIR/rules/rig-manifest.mdc"

      info "Project set up for use with Cursor"
    '';

  config.riglets.cursor = {
    meta = {
      description = "Set up a project for use with Cursor IDE";
      intent = "base";
      disclosure = "none";
      status = "stable";
      version = "0.2.0";
    };
  };
}
