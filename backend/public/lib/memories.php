<?php
declare(strict_types=1);

// Compatibility bridge: the public API entry point and existing tests keep
// loading the historical include path while the implementation lives in its
// domain module.
require_once __DIR__ . '/../../modules/memories/memory_update.php';
require_once __DIR__ . '/../../modules/memories/routes.php';
require_once __DIR__ . '/../../modules/memories/migrations.php';
