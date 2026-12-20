{ stdenv, php }:

# PHP's standard CLI links PHP_GLOBAL_OBJS into the executable. Build just
# the CLI SAPI against the headers and libphp.so used by FrankenPHP instead.
stdenv.mkDerivation {
  pname = "php-zts-cli";
  inherit (php) version src;
  buildInputs = [ php ] ++ php.buildInputs;
  dontConfigure = true;

  # Leave ZEND_ENABLE_STATIC_TSRMLS_CACHE unset. The static thread-local
  # cache is private to libphp, so the CLI must use the exported accessors.
  buildPhase = ''
    runHook preBuild
    $CC $(${php.dev}/bin/php-config --includes) -I. -Imain -Isapi/cli \
      -D_GNU_SOURCE -pthread -fvisibility=hidden -rdynamic \
      sapi/cli/{php_cli,php_cli_server,php_cli_process_title,php_http_parser,ps_title}.c \
      -L${php}/lib -lphp -lm -o php
    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    ./php -n -d memory_limit=321M -r '
      exit(PHP_ZTS && PHP_SAPI === "cli" && ini_get("memory_limit") === "321M" ? 0 : 1);
    '
  '';

  installPhase = ''
    install -Dm755 php "$out/bin/php"
  '';

  meta.mainProgram = "php";
}
