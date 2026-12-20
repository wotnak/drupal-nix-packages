{ pkgs }:

let
  inherit (pkgs) lib;
  defaultPhp = pkgs.php85.withExtensions (
    { all, enabled }:
    enabled ++ (with all; [ bcmath exif pdo_pgsql simplexml ])
  );

  # Both dependency resolution and installation use isolated Composer state.
  # Only fixed-output derivations fetch distributions from the network.
  mkComposerProject =
    {
      src,
      pname,
      version,
      outputHash,
      composerPhp ? defaultPhp,
      buildCommands,
      installCommands,
    }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit src pname version;
      nativeBuildInputs = [
        composerPhp
        composerPhp.packages.composer
        pkgs.cacert
        pkgs.git
        pkgs.patch
        pkgs.unzip
      ];
      impureEnvVars = lib.fetchers.proxyImpureEnvVars;
      outputHashMode = "recursive";
      outputHashAlgo = "sha256";
      outputHash = if outputHash == "" then lib.fakeHash else outputHash;
      dontPatchShebangs = true;
      dontFixup = true;

      buildPhase = ''
        runHook preBuild
        export HOME=$TMPDIR/home
        export COMPOSER_HOME=$TMPDIR/composer-home
        export COMPOSER_CACHE_DIR=$TMPDIR/composer-cache
        export COMPOSER_MEMORY_LIMIT=-1
        export COMPOSER_ALLOW_SUPERUSER=1
        mkdir -p "$HOME" "$COMPOSER_HOME" "$COMPOSER_CACHE_DIR"

        ${buildCommands composerPhp}
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out
        ${installCommands}
        runHook postInstall
      '';
    };

  mkDrupalApp =
    {
      src,
      version,
      outputHash,
      pname ? "drupal",
      composerPhp ? defaultPhp,
      composerSnapshot ? src,
    }:
    mkComposerProject {
      inherit src pname version outputHash composerPhp;
      buildCommands = _: ''
        ${lib.optionalString (composerSnapshot != src) ''
          cp ${composerSnapshot}/composer.json composer.json
          cp ${composerSnapshot}/composer.lock composer.lock
        ''}
        chmod u+w composer.json composer.lock
        composer install --no-interaction --no-progress --prefer-dist --no-dev
        cmp ${composerSnapshot}/composer.json composer.json
        cmp ${composerSnapshot}/composer.lock composer.lock
      '';
      installCommands = ''
        cp -a ./. $out/
        # Composer --no-dev still installs dependencies' own tests. Match
        # tests/ exactly so farmOS keeps its quantity/test lab measurement module.
        find "$out" \( -name .git -o -type d -name tests \) -prune -exec rm -rf {} +
      '';
    };
in
{
  inherit mkComposerProject mkDrupalApp;
}
