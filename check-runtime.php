<?php

declare(strict_types=1);

[, $profile, $mode] = $argv;
if (!PHP_ZTS || PHP_MAJOR_VERSION !== 8 || PHP_MINOR_VERSION !== 5) {
    throw new RuntimeException('Expected thread-safe PHP 8.5');
}

foreach (['pdo_pgsql', 'pdo_sqlite', 'intl', 'gd', 'xml', 'simplexml', 'mbstring'] as $name) {
    if (!extension_loaded($name)) {
        throw new RuntimeException("Missing $name in $profile $mode");
    }
}
if (extension_loaded('geos') !== ($profile === 'farmos')) {
    throw new RuntimeException("Unexpected GEOS configuration in $profile $mode");
}
foreach (['pcntl', 'posix', 'soap', 'xdebug'] as $name) {
    if (extension_loaded($name) !== ($mode === 'dev')) {
        throw new RuntimeException("Unexpected $name configuration in $profile $mode");
    }
}
