{ pkgs }:

let
  inherit (pkgs) lib;

  # Reuse libtiff's WebP build for both GD and AVIF. The TIFF option controls
  # the WebP command-line converters. GD links libtiff directly.
  libwebp = pkgs.libwebp.override { tiffSupport = false; };

  # GD needs the AVIF codec, not the thumbnailer and its desktop dependencies.
  # Keep codec tools available in a separate output so upstream tests can still
  # exercise them without putting them in the image's runtime closure.
  libavif = (pkgs.libavif.override { inherit libwebp; }).overrideAttrs (previous: {
    outputs = previous.outputs ++ [ "tools" ];
    cmakeFlags = map (
      flag: if flag == "-DAVIF_BUILD_GDK_PIXBUF=ON"
      then "-DAVIF_BUILD_GDK_PIXBUF=OFF" else flag
    ) previous.cmakeFlags;
    nativeBuildInputs = builtins.filter (
      input: input != pkgs.gdk-pixbuf && input != pkgs.makeWrapper
    ) previous.nativeBuildInputs;
    buildInputs = builtins.filter (input: input != pkgs.gdk-pixbuf) previous.buildInputs;
    env = builtins.removeAttrs previous.env [ "PKG_CONFIG_GDK_PIXBUF_2_0_GDK_PIXBUF_MODULEDIR" ];
    postInstall = ''
      mkdir -p $tools
      mv $out/bin $tools/bin
    '';
  });
  gd = pkgs.gd.override { inherit libavif libwebp; };

  # PHP needs the connection library, not PostgreSQL server tools, OAuth/Curl,
  # Kerberos, or translated messages. Retain TLS and password authentication.
  libpq = pkgs.libpq.override {
    curlSupport = false;
    gssSupport = false;
    nlsSupport = false;
  };

  phpBase = pkgs.php85.override {
    cgiSupport = false;
    cliSupport = false;
    fpmSupport = false;
    pearSupport = false;
    phpdbgSupport = false;
    systemdSupport = false;
    valgrindSupport = false;
    phpAttrsOverrides = final: previous: {
      buildInputs = previous.buildInputs ++ [ pkgs.libxml2.dev ];
      configureFlags = previous.configureFlags ++ [
        "--with-libxml=${pkgs.libxml2.dev}"
        "--enable-xml"
      ];
    };
  };

  frankenphpRaw = (pkgs.frankenphp.override { php = phpBase; }).overrideAttrs (_: {
    # The wrapper below selects the PHP environment.
    preFixup = "";
  });

  php = frankenphpRaw.php;
  phpCli = pkgs.callPackage ./php-cli.nix { php = php.unwrapped; };

  # Use nixpkgs' Composer bootstrap PHAR without its PHP/tool wrapper closure.
  composer = pkgs.php85.packages.composer;
  composerPhar = pkgs.fetchurl {
    passthru.version = composer.version;
    url = "https://github.com/composer/composer/releases/download/${composer.version}/composer.phar";
    hash = composer.pharHash;
  };

  runtimeExtensionNames = [
    "ctype"
    "curl"
    "dom"
    "fileinfo"
    "filter"
    "gd"
    "iconv"
    "intl"
    "mbstring"
    "openssl"
    "pdo"
    "pdo_pgsql"
    "pdo_sqlite"
    "session"
    "simplexml"
    "sodium"
    "tokenizer"
    "xmlreader"
    "xmlwriter"
    "zip"
    "zlib"
  ];

  developmentExtensionNames = [
    "pcntl"
    "posix"
    "soap"
  ];

  mkFrankenphp = name: scanPath:
    pkgs.runCommand name {
      nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
      meta.mainProgram = "frankenphp";
    } ''
      mkdir -p $out/bin
      makeWrapper ${lib.getExe frankenphpRaw} $out/bin/frankenphp \
        --set PHP_INI_SCAN_DIR ${lib.escapeShellArg scanPath}
    '';

  xdebug = php.extensions.xdebug.overrideAttrs (_: {
    # The CLI is packaged separately. Exercise Xdebug in the runtime checks.
    doCheck = false;
  });
  xdebugModule = "${xdebug}/lib/php/extensions/xdebug.so";
  developmentIni = ./config/dev/99-dev.ini;
  developmentConfig = pkgs.writeTextDir "99-xdebug.ini" ''
    zend_extension=${xdebugModule}
    ${builtins.readFile developmentIni}
  '';

  mkRuntime =
    {
      name ? "drupal",
      extraExtensionNames ? [ ],
      extraExtensions ? php: [ ],
      extraConfig ? "",
      extraIniDir ? null,
    }@args:
    let
      phpProduction = php.buildEnv {
        extensions = { all, ... }:
          map (extension:
            if extension == "gd" then all.gd.overrideAttrs (old: {
              buildInputs = map (input: if input == pkgs.gd then gd else input) old.buildInputs;
              configureFlags = map (
                flag: lib.replaceStrings [ "${pkgs.gd.dev}" ] [ "${gd.dev}" ] flag
              ) old.configureFlags;
            }) else if extension == "pdo_pgsql" then all.pdo_pgsql.overrideAttrs (old: {
              configureFlags = map (
                flag: lib.replaceStrings [ "${pkgs.libpq.pg_config}" ] [ "${libpq.pg_config}" ] flag
              ) old.configureFlags;
            }) else all.${extension}
          ) (runtimeExtensionNames ++ extraExtensionNames) ++ extraExtensions php;
        extraConfig = builtins.readFile ./config/php.ini + "\n" + extraConfig;
      };

      # Only add CLI modules here. A second buildEnv would load SOAP's
      # session dependency again after the common php.ini already loaded it.
      cliExtensions = pkgs.writeTextDir "cli.ini" (lib.concatMapStringsSep "\n"
        (ext: "extension=${php.extensions.${ext}}/lib/php/extensions/${ext}.so")
        developmentExtensionNames);

      # Use a store-backed Xdebug configuration by default. A deployment can
      # instead provide one directory to both the web server and development CLI.
      webScanPath = "${phpProduction}/lib" + lib.optionalString (extraIniDir != null) ":${extraIniDir}";
      devConfig = if extraIniDir == null then developmentConfig else extraIniDir;

      # PHP_BINARY points at the native CLI. Child processes inherit its scan path.
      mkCli = development:
        let
          scanPath = "${phpProduction}/lib" + lib.optionalString development
            ":${cliExtensions}:${devConfig}";
        in
        pkgs.runCommand "php-cli-${name}" {
          nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
          meta.mainProgram = "php";
        } ''
          mkdir -p $out/bin
          makeWrapper ${lib.getExe phpCli} $out/bin/php --set-default PHP_INI_SCAN_DIR ${lib.escapeShellArg scanPath}
        '';
    in
    {
      inherit composerPhar phpProduction xdebugModule developmentIni;
      withExtraIniDir = dir: mkRuntime (args // { extraIniDir = dir; });

      frankenphpProduction = mkFrankenphp "frankenphp-${name}" webScanPath;
      phpCliProduction = mkCli false;
      phpCliDevelopment = mkCli true;
    };
in
(mkRuntime { }) // { inherit mkRuntime; }
