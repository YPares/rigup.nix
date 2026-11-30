self:
{
  pkgs,
  system,
  lib,
  config,
  riglib,
  ...
}:
let
  cfg = config.opencode;
  inherit (lib) mkOption types;
  llm-agents = self.inputs.llm-agents.packages.${system};
  opencodePkg =
    if cfg.useOpencode1 then llm-agents.opencode else llm-agents.opencode2;
in
{
  imports = [
    self.riglets.models
    self.riglets.lsp-servers
  ];

  options.opencode = {
    # See https://opencode.ai/docs/lsp/#built-in
    disableLspDownload = mkOption {
      type = types.bool;
      description = "Disable auto-downloads of LSP servers";
      default = false;
    };

    # See https://opencode.ai/config.json ("plugin" field)
    plugins = mkOption {
      type = types.listOf (types.either types.str (types.listOf types.anything));
      description = "A list of OpenCode plugins. Each entry is either a plugin name or a [name, config] tuple";
      default = [ ];
    };

    useOpencode1 = lib.mkEnableOption "Use Opencode1 instead of Opencode2";

    enableClaudeAuth = lib.mkEnableOption "Let Opencode use a claude-code subscription. Will check for claude auth status before running Opencode";
  };

  config.opencode.plugins = lib.mkIf cfg.enableClaudeAuth [
    "opencode-claude-auth@latest"
  ];

  # OpenCode supports using LSP servers.
  #
  # Riglets can test config.lspServersEnabled to know whether they can add lsp server config to the rig
  config.lspServersEnabled = lib.mkDefault true;

  # Define the entrypoint for this rig - launches OpenCode with rig context
  config.entrypoint =
    rig:
    let
      manifestPath = rig.manifest.override { shownDocRoot = "$RIG_DOCS"; };

      toModelId =
        x:
        if x.modelId != null && x.providerId == null then
          throw ''
            If modelId is set, then providerId must be set too
          ''
        else
          "${x.providerId}/${x.modelId}";

      # OpenCode config with permissions and MCP servers
      opencodeConfigJson = riglib.toJSON (
        {
          "$schema" = "https://opencode.ai/config.json";

          instructions = [
            manifestPath
          ];

          # Grant read access to specific Nix store paths that OpenCode needs
          permission = {
            # external_directory is needed for paths outside the working directory
            external_directory = {
              "${builtins.unsafeDiscardStringContext rig.docRoot}/**" = "allow";
              "${builtins.unsafeDiscardStringContext rig.toolRoot}/**" = "allow";
              "${builtins.unsafeDiscardStringContext rig.configRoot}/**" = "allow";
            };
            bash =
              lib.listToAttrs (
                map (cmd: {
                  name = "${cmd} *";
                  value = "allow";
                }) rig.allExeNames
              )
              # Add deny rules for specific tool subcommands
              # OpenCode uses wildcard patterns, so we add " *" suffix
              // lib.listToAttrs (
                lib.flatten (
                  lib.mapAttrsToList (
                    tool: patterns:
                    map (pattern: {
                      name = "${tool} ${pattern} *";
                      value = "deny";
                    }) patterns
                  ) rig.denyRules
                )
              );
          };

          mcp = lib.mapAttrs (
            name: def:
            if def ? command then
              {
                enabled = true;
                type = "local";
                command = [ (lib.getExe def.command) ];
              }
            else
              {
                enabled = true;
                type = "remote";
                inherit (def) url;
              }
              // lib.optionalAttrs (def.headers != { }) { inherit (def) headers; }
          ) rig.mcpServers;

          command = lib.mapAttrs (
            name: cmd:
            {
              template = cmd.template;
              description = cmd.description;
            }
            // lib.optionalAttrs cmd.useSubAgent { subtask = true; }
          ) (lib.concatMapAttrs (k: v: { "rig:${k}" = v; }) rig.promptCommands);

          agent = lib.mapAttrs (_agentName: mdl: { model = toModelId mdl; }) config.models.specialized;

          disabled_providers = config.models.providers.disabled;
        }
        // lib.optionalAttrs (config.models.providers.enabled != null) {
          enabled_providers = config.models.providers.enabled;
        }
        // lib.optionalAttrs (config.models.default.modelId != null) {
          model = toModelId config.models.default;
        }
        // lib.optionalAttrs (cfg.plugins != [ ]) (
          if cfg.useOpencode1 then
            { plugin = cfg.plugins; }
          else
            {
              plugins =
                with builtins;
                map (
                  p:
                  if isString p then
                    p
                  else
                    {
                      package = elemAt p 0;
                      options = elemAt p 1;
                    }
                ) cfg.plugins;
            }
        )
        // lib.optionalAttrs config.lspServersEnabled {
          lsp = lib.mapAttrs (
            _name: s:
            lib.filterAttrs (_: x: x != null) s
            // lib.optionalAttrs (s.command != null) {
              command = [ (lib.getExe s.command) ];
            }
          ) config.lspServers;
        }
      );
    in
    # Return a folder derivation with bin/ subfolder
    pkgs.writeShellScriptBin (if cfg.useOpencode1 then "opencode" else "opencode2") ''
      set -euo pipefail

      ${lib.optionalString cfg.enableClaudeAuth ''
        export PATH="${llm-agents.claude-code}/bin:$PATH"
        (claude auth status > /dev/null) || claude auth login || exit 1
      ''}

      export PATH="${rig.toolRoot}/bin:$PATH"
      export RIG_DOCS="${rig.docRoot}"
      # Exported for convenience
      export RIG_MANIFEST="${manifestPath}"

      export OPENCODE_CONFIG="${opencodeConfigJson}"

      ${lib.optionalString cfg.disableLspDownload "export OPENCODE_DISABLE_LSP_DOWNLOAD=true"}

      exec ${lib.getExe opencodePkg} ${lib.optionalString (!cfg.useOpencode1) "--standalone"} "$@"
    '';

  config.riglets.opencode = {
    meta = {
      description = "Launch OpenCode with rig context";
      intent = "base";
      disclosure = "none";
      status = "stable";
      version = "0.2.0";
    };
  };
}
