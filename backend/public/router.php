<?php
declare(strict_types=1);

/**
 * PHP built-in server router for local BEN API development.
 *
 * Existing public files are served directly. Virtual paths (including /api/*)
 * are forwarded to the API front controller so its route dispatchers can
 * resolve them consistently with the production web-server rewrite.
 */
$requestPath = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
$requestPath = is_string($requestPath) ? rawurldecode($requestPath) : '/';
$publicRoot = realpath(__DIR__);
$candidate = realpath(__DIR__ . DIRECTORY_SEPARATOR . ltrim($requestPath, '/\\'));

if (
    $publicRoot !== false
    && $candidate !== false
    && is_file($candidate)
    && str_starts_with($candidate, $publicRoot . DIRECTORY_SEPARATOR)
) {
    return false;
}

require __DIR__ . '/index.php';
