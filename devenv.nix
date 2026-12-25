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
    # Both run from node_modules so package.json pins one version for hooks, scripts and editors.
    # oxlint must be the npm build: the Cloudflare preset loads JS plugins and the tsrs type-aware backend.
    oxfmt = {
      enable = true;
      settings.binPath = "./node_modules/.bin/oxfmt";
      excludes = [ "^tools/oxlint/anti-slop/" "^\\.agents/" ];
    };
    oxlint = {
      enable = true;
      after = [ "oxfmt" ];
      settings.binPath = "./node_modules/.bin/oxlint";
      excludes = [ "^tools/oxlint/anti-slop/" "^\\.agents/" ];
    };
  };
}
