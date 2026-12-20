{
  pkgs,
  profile,
  composerSnapshot,
  mkComposerProject,
  mkDrupalApp,
}:

let
  inherit (pkgs) lib;
  template = builtins.fromJSON (builtins.readFile ./composer/project/composer.json);
  repository = if profile.repository == null then null
    else builtins.fromJSON profile.repository;
  manifest = pkgs.writeText "farmos-composer.json" (builtins.toJSON (template // {
    require = template.require // { "farmos/farmos" = profile."farmos-version"; };
    repositories = lib.optional (repository != null) repository ++ template.repositories;
  }));
  version = lib.strings.sanitizeDerivationName (profile.resolved.version or "unresolved");

  allowComposerPlugins = ''
    for plugin in \
      composer/installers \
      cweagans/composer-patches \
      dealerdirect/phpcodesniffer-composer-installer \
      drupal/core-composer-scaffold \
      oomphinc/composer-installers-extender \
      phpstan/extension-installer \
      symfony/runtime \
      wikimedia/composer-merge-plugin; do
      composer config --no-plugins "allow-plugins.$plugin" true
    done
  '';

  resolveDependencies = mkComposerProject {
    pname = "farmos";
    inherit version;
    src = ./composer/project;
    outputHash = lib.fakeHash;
    buildCommands = composerPhp: ''
      cp ${manifest} composer.json
      chmod u+w composer.json
      rm -f composer.lock
      composer config policy.advisories.block false
      composer config platform.ext-geos 1.0.0
      ${allowComposerPlugins}
      composer update --no-audit --no-interaction --no-progress --prefer-dist --with-all-dependencies
      php ${./save-composer-lock.php} ${composerPhp.packages.composer}
    '';
    installCommands = "cp composer.json composer.lock $out/";
  };
in
{
  farmosProduction = (mkDrupalApp {
    pname = "farmos";
    inherit version composerSnapshot;
    src = ./composer/project;
    outputHash = profile.prodHash;
  }).overrideAttrs (_: {
    passthru = { inherit resolveDependencies; };
  });
  inherit composerSnapshot;
}
