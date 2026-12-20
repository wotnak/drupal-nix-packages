# Drupal and farmOS Nix packages

This directory is a standalone Nix flake for Linux on x86-64 and ARM64.
Its only flake input is nixpkgs. Run these commands from the flake directory
with the Nix commands and flakes enabled.

```sh
nix run .#php-drupal -- -v
nix run .#composer -- --version
nix run .#php-farmos-dev -- --ri xdebug
nix build .#frankenphp-drupal
nix flake check
```

| Output | Use |
| --- | --- |
| `default`, `php-drupal` | Native PHP 8.5 CLI with Drupal extensions |
| `php-farmos` | Drupal CLI plus GEOS, BCMath, EXIF and farmOS settings |
| `php-drupal-dev`, `php-farmos-dev` | Development CLI with PCNTL, POSIX, SOAP and Xdebug |
| `frankenphp-drupal`, `frankenphp-farmos` | FrankenPHP with the corresponding production PHP configuration |
| `composer`, `composer-farmos` | Composer with the corresponding native PHP CLI, Git and unzip |
| `composerPhar` | The Composer PHAR file for custom wrappers |

The CLI and FrankenPHP use one thread-safe PHP engine. PostgreSQL and SQLite
drivers are enabled by default. The checks run each profile through the native
CLI, development CLI, FrankenPHP and Composer. They need no Drupal installation.

## Continuous integration

The [package workflow](.github/workflows/check.yaml) checks both profiles
on native AMD64 and ARM64 Linux runners for pushes, pull requests and manual
runs. Run the same checks locally for your architecture with
`nix flake check --no-update-lock-file --print-build-logs`.

## Run an existing Drupal project

Run these commands from a Composer project with a `web/` document root.

```sh
nix run github:wotnak/drupal-nix-packages#composer -- install
nix run github:wotnak/drupal-nix-packages#frankenphp-drupal -- php-server --root web --listen 127.0.0.1:8080
```

This starts a local server. Configure Drupal's own settings and database in
the project. The production server disables OPcache timestamp checks, so
restart the server after changing PHP code.

## Customize a runtime

Add `inputs.drupalPackages.url = "github:wotnak/drupal-nix-packages";`
to your flake. In your outputs, use the public constructor with your
nixpkgs instance `pkgs`.

```nix
let
  drupal = drupalPackages.lib.mkPackages { inherit pkgs; };
  site = drupal.mkRuntime {
    name = "my-site";
    extraExtensionNames = [ "pdo_mysql" ];
    extraConfig = "memory_limit = 512M";
  };
in {
  php = site.phpCliProduction;
  php-dev = site.phpCliDevelopment;
  composer = drupal.mkComposer site;
  server = site.frankenphpProduction;
}
```

`drupal.drupalRuntime` and `drupal.farmosRuntime` are ready-made runtimes.
`extraExtensions` accepts a function from the thread-safe PHP package to a list
of extension derivations. The development CLI loads Xdebug from the Nix store.
Use `site.withExtraIniDir "/path/to/ini"` to supply a directory of PHP settings
to both the web server and development CLI. This replaces the development
CLI's built-in Xdebug configuration, so the directory must provide its own
`zend_extension` directive if Xdebug is needed.

## Build a locked application

`mkDrupalApp` takes the source directory of a Composer project containing
`composer.json` and `composer.lock`. Use a clean source tree without secrets,
uploads or installed dependencies.

```nix
let
  drupal = drupalPackages.lib.mkPackages { inherit pkgs; };
in drupal.mkDrupalApp {
  src = ./my-project;
  pname = "my-site";
  version = "1.0.0";
  outputHash = pkgs.lib.fakeHash;
}
```

Build once and replace `pkgs.lib.fakeHash` with the reported SHA-256 hash.
Recalculate the hash whenever the project or its dependencies change. The
fixed-output build runs `composer install --no-dev`, verifies both Composer
files are unchanged and removes `.git` and lowercase `tests` directories.
The result is the installed application tree. Set `composerPhp` to a nixpkgs
PHP package with additional extensions if the build requires them.

For farmOS, `drupal.mkFarmOSApp { inherit profile composerSnapshot; }` returns
`farmosProduction` and `composerSnapshot`. The latter is a directory containing
the two Composer files. The profile includes `farmos-version` (constraint),
`repository` (null or a Composer repository encoded as JSON), `resolved.version`
and `prodHash` (the application output hash). Use
`farmosProduction.resolveDependencies` to generate the snapshot from the
farmOS project template before building `farmosProduction`. The resolver
also uses a fixed output hash, which can be set via `overrideAttrs`.
