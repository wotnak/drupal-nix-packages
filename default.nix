{ pkgs }:

let
  inherit (pkgs) lib;
  drupalRuntime = import ./drupal-runtime { inherit pkgs; };
  farmosRuntime = import ./farmos-runtime { inherit pkgs drupalRuntime; };
  inherit (import ./composer-project.nix { inherit pkgs; }) mkComposerProject mkDrupalApp;

  mkFarmOSApp = { profile, composerSnapshot }:
    import ./farmos { inherit pkgs profile composerSnapshot mkComposerProject mkDrupalApp; };

  # Make Composer's PHP subprocesses use the same CLI and extensions.
  mkComposer = runtime: pkgs.writeShellApplication {
    name = "composer";
    runtimeInputs = [ runtime.phpCliProduction pkgs.gitMinimal pkgs.unzip ];
    text = ''
      exec php ${runtime.composerPhar} "$@"
    '';
  };

  packages = rec {
    default = php-drupal;
    php-drupal = drupalRuntime.phpCliProduction;
    php-drupal-dev = drupalRuntime.phpCliDevelopment;
    php-farmos = farmosRuntime.phpCliProduction;
    php-farmos-dev = farmosRuntime.phpCliDevelopment;
    frankenphp-drupal = drupalRuntime.frankenphpProduction;
    frankenphp-farmos = farmosRuntime.frankenphpProduction;
    inherit (drupalRuntime) composerPhar;
    composer = mkComposer drupalRuntime;
    composer-farmos = mkComposer farmosRuntime;
  };

  checkRuntime = name: runtime: composer: pkgs.runCommand "check-${name}-runtime" { } ''
    export HOME="$TMPDIR"
    export XDEBUG_MODE=off
    ${lib.getExe runtime.phpCliProduction} ${./check-runtime.php} ${name} cli
    ${lib.getExe runtime.phpCliDevelopment} ${./check-runtime.php} ${name} dev
    ${lib.getExe runtime.frankenphpProduction} php-cli ${./check-runtime.php} ${name} web
    ${lib.getExe composer} --version
    touch "$out"
  '';
in
{
  inherit drupalRuntime farmosRuntime mkDrupalApp mkFarmOSApp mkComposer packages;
  inherit (drupalRuntime) mkRuntime;
  checks = {
    drupal = checkRuntime "drupal" drupalRuntime packages.composer;
    farmos = checkRuntime "farmos" farmosRuntime packages.composer-farmos;
  };
}
