{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.agents;
in
{
  imports = [ ./agents.nix ];

  config = lib.mkIf cfg.enable {
    # Runs on every switch and boot, after the user and its home exist.
    system.activationScripts.agents = {
      deps = [ "users" ];
      text = ''
        echo "linking agent config..."
        ${pkgs.util-linux}/bin/runuser -l ${cfg.user} -c '${cfg.linkCommand}'
      '';
    };
  };
}
