{ pkgs, ... }:

{
  # https://devenv.sh/languages/elixir/
  languages.elixir = {
    enable = true;
    # nixpkgs' default `elixir` lags behind the latest release.
    package = pkgs.beamPackages.elixir_1_20;
    # The credo hook needs deps/ to be present.
    mix.deps.enable = true;
  };

  # https://devenv.sh/git-hooks/
  git-hooks.hooks = {
    mix-format.enable = true;
    credo = {
      enable = true;
      after = [ "mix-format" ];
    };
  };
}
