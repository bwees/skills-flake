{ config, lib, ... }:

let
  cfg = config.programs.agents;
in
{
  imports = [ ./agents.nix ];

  config = lib.mkIf cfg.enable {
    programs.agents.user = lib.mkDefault config.system.primaryUser;

    system.activationScripts.postActivation.text = lib.mkAfter ''
      echo "linking agent config..."
      su -l ${cfg.user} -c '${cfg.linkCommand}'
    '';
  };
}
