<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/memories/collections.php';

function collection_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
$pdo->exec('PRAGMA foreign_keys = ON');
ben_migrate($pdo);

$insertUser = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
$insertUser->execute([1, 'owner', 'owner@example.test', password_hash('pass', PASSWORD_DEFAULT)]);
$insertUser->execute([2, 'other', 'other@example.test', password_hash('pass', PASSWORD_DEFAULT)]);

$pdo->prepare(
  'INSERT INTO memories(id,user_id,client_id,title,body,entry_format) VALUES(?,?,?,?,?,?)'
)->execute([101, 1, 'legacy-local-memory', 'Owned memory', '', 'post']);
$pdo->prepare(
  'INSERT INTO memories(id,user_id,title,body,entry_format) VALUES(?,?,?,?,?)'
)->execute([202, 2, 'Other account memory', '', 'post']);
$pdo->prepare(
  'INSERT INTO memories(id,user_id,title,body,entry_format) VALUES(?,?,?,?,?)'
)->execute([303, 1, 'Private journal', '', 'journal']);

$legacy = [[
  'legacy_id' => 'local-collection-1',
  'name' => 'İstanbul anıları',
  'description' => 'Şehirde biriken anılar',
  'is_favorite' => true,
  'memory_ids' => ['legacy-local-memory', '202', '303'],
]];
$firstImport = ben_collection_import_legacy($pdo, 1, $legacy);
$secondImport = ben_collection_import_legacy($pdo, 1, $legacy);
collection_expect($firstImport['collections_created'] === 1, 'Legacy collection was not created.');
collection_expect($secondImport['collections_created'] === 0, 'Repeated import created a duplicate collection.');
collection_expect((int)$pdo->query('SELECT COUNT(*) FROM memory_collections')->fetchColumn() === 1, 'Collection count is not idempotent.');
collection_expect((int)$pdo->query('SELECT COUNT(*) FROM memory_collection_items')->fetchColumn() === 1, 'Import attached another account or journal memory.');
collection_expect((int)$pdo->query('SELECT memory_id FROM memory_collection_items')->fetchColumn() === 101, 'Legacy client ID did not resolve to the synchronized memory.');

$list = ben_collection_list($pdo, 1);
collection_expect(count($list) === 1 && $list[0]['item_count'] === 1, 'Collection list or item count is incorrect.');
collection_expect(ben_collection_list($pdo, 2) === [], 'A collection leaked across accounts.');

$created = ben_collection_create($pdo, 1, ['name' => 'Favoriler', 'description' => 'Seçtiklerim']);
$collectionId = (int)$created['id'];
collection_expect($created['item_count'] === 0, 'A new collection should be empty.');

ben_collection_add_memory($pdo, 1, $collectionId, '101');
ben_collection_add_memory($pdo, 1, $collectionId, '101');
collection_expect((int)$pdo->query(
  'SELECT COUNT(*) FROM memory_collection_items WHERE collection_id=' . $collectionId
)->fetchColumn() === 1, 'Adding the same memory twice created duplicate membership.');

$updated = ben_collection_update($pdo, 1, $collectionId, [
  'name' => 'Favorilerim',
  'description' => '',
  'is_favorite' => true,
]);
collection_expect($updated['name'] === 'Favorilerim' && $updated['is_favorite'] === true, 'Collection update failed.');

$items = ben_collection_list_memories($pdo, 1, $collectionId);
collection_expect(count($items) === 1 && (int)$items[0]['id'] === 101, 'Collection memory listing is incorrect.');

ben_collection_remove_memory($pdo, 1, $collectionId, 101);
collection_expect((int)$pdo->query(
  'SELECT COUNT(*) FROM memory_collection_items WHERE collection_id=' . $collectionId
)->fetchColumn() === 0, 'Collection membership could not be removed.');

try {
  ben_collection_add_memory($pdo, 1, $collectionId, '202');
  throw new RuntimeException('Another account memory was accepted.');
} catch (DomainException $error) {
  collection_expect((int)$error->getCode() === 404, 'Unexpected ownership error code.');
}

ben_collection_delete($pdo, 1, $collectionId);
collection_expect(ben_collection_fetch($pdo, 1, $collectionId) === null, 'Collection delete failed.');

$pdo->prepare('DELETE FROM users WHERE id=?')->execute([1]);
collection_expect((int)$pdo->query('SELECT COUNT(*) FROM memory_collections WHERE user_id=1')->fetchColumn() === 0, 'Account deletion left owned collections.');
collection_expect((int)$pdo->query('SELECT COUNT(*) FROM memory_collection_items')->fetchColumn() === 0, 'Account deletion left collection memberships.');

echo "Collections are account-scoped, ownership-checked, idempotently imported and deletable.\n";
