<?php
declare(strict_types=1);

/**
 * Build the canonical BEN progression snapshot from domain-owned activity.
 *
 * @return array<string, mixed>
 */
function ben_progression_summary(PDO $pdo, int $userId): array {
  if ($userId <= 0) {
    throw new InvalidArgumentException('A valid user is required for progression.');
  }

  $query = $pdo->prepare(
    "SELECT
      (SELECT COUNT(*) FROM memories WHERE user_id=? AND post_type!='story') memories,
      (SELECT COUNT(*) FROM memories WHERE user_id=? AND post_type='story') stories,
      (SELECT COUNT(DISTINCT strftime('%Y', created_at))
       FROM memories WHERE user_id=? AND post_type!='story') memory_years,
      (SELECT COUNT(DISTINCT printf('%.2f:%.2f', lat, lng))
       FROM memories
       WHERE user_id=? AND post_type!='story'
         AND lat BETWEEN -90 AND 90 AND lng BETWEEN -180 AND 180
      ) memory_places,
      (SELECT COUNT(*) FROM comments WHERE user_id=?) comments,
      (SELECT COUNT(*) FROM memory_likes WHERE user_id=?) likes,
      (SELECT COUNT(*) FROM follows WHERE follower_id=?) following,
      (SELECT COUNT(*) FROM regional_messages WHERE user_id=?) regional_messages,
      (SELECT COALESCE(SUM(xp_awarded),0) FROM world_discovery_task_completions WHERE user_id=?) discovery_task_xp,
      (SELECT COUNT(DISTINCT region_key) FROM world_region_visits WHERE user_id=?) regions_explored,
      (SELECT COUNT(*) FROM world_place_saves WHERE user_id=?) places_saved,
      (SELECT COUNT(*) FROM memory_collections WHERE user_id=? AND is_public=1) public_collections"
  );
  $query->execute(array_fill(0, 12, $userId));
  $counts = $query->fetch(PDO::FETCH_ASSOC) ?: [];
  foreach ($counts as $key => $value) {
    $counts[$key] = (int)$value;
  }

  $xp = $counts['memories'] * 100
    + $counts['stories'] * 40
    + $counts['comments'] * 15
    + $counts['likes'] * 5
    + $counts['following'] * 10
    + $counts['regional_messages'] * 8
    + $counts['discovery_task_xp'];
  $level = max(1, (int)floor($xp / 500) + 1);
  $baseXp = ($level - 1) * 500;
  $nextXp = $level * 500;

  $definitions = [
    ['id'=>'first_memory','name'=>'İlk Anı','description'=>'İlk kalıcı anını paylaş.','count'=>'memories','target'=>1],
    ['id'=>'memory_10','name'=>'Anı Avcısı','description'=>'10 anı oluştur.','count'=>'memories','target'=>10],
    ['id'=>'memory_50','name'=>'Anı Mimarı','description'=>'50 anı oluştur.','count'=>'memories','target'=>50],
    ['id'=>'time_keeper','name'=>'Zaman Yolcusu','description'=>'3 farklı yılda kalıcı anı biriktir.','count'=>'memory_years','target'=>3],
    ['id'=>'world_mapper','name'=>'Dünya Kaşifi','description'=>'5 farklı konumda kalıcı anı bırak.','count'=>'memory_places','target'=>5],
    ['id'=>'first_story','name'=>'İlk Story','description'=>'İlk Story paylaşımını yap.','count'=>'stories','target'=>1],
    ['id'=>'first_region','name'=>'Bölge Kaşifi','description'=>'İlk BEN bölgesini keşfet.','count'=>'regions_explored','target'=>1],
    ['id'=>'place_collector','name'=>'Mekân Avcısı','description'=>'5 mekânı kaydet.','count'=>'places_saved','target'=>5],
    ['id'=>'public_curator','name'=>'Şehir Küratörü','description'=>'İlk herkese açık koleksiyonunu paylaş.','count'=>'public_collections','target'=>1],
    ['id'=>'first_comment','name'=>'Sohbete Katıl','description'=>'İlk yorumunu yaz.','count'=>'comments','target'=>1],
    ['id'=>'comment_25','name'=>'Topluluk Sesi','description'=>'25 yorum yaz.','count'=>'comments','target'=>25],
    ['id'=>'local_voice','name'=>'Bölge Sesi','description'=>'10 bölgesel mesaj paylaş.','count'=>'regional_messages','target'=>10],
    ['id'=>'explorer_10','name'=>'Kaşif','description'=>'10 kullanıcıyı takip et.','count'=>'following','target'=>10],
  ];

  $badges = [];
  $earnedCount = 0;
  foreach ($definitions as $definition) {
    $current = (int)($counts[$definition['count']] ?? 0);
    $target = (int)$definition['target'];
    $earned = $current >= $target;
    if ($earned) $earnedCount++;
    $badges[] = $definition + [
      'current' => $current,
      'earned' => $earned,
      'progress' => min(1, max(0, $current / max(1, $target))),
    ];
  }

  return [
    'ok' => true,
    'xp' => $xp,
    'level' => $level,
    'base_xp' => $baseXp,
    'next_xp' => $nextXp,
    'progress' => min(1, max(0, ($xp - $baseXp) / 500)),
    'counts' => $counts,
    'badges' => $badges,
    'earned_badges' => $earnedCount,
    'total_badges' => count($badges),
    'xp_breakdown' => [
      'memories' => $counts['memories'] * 100,
      'stories' => $counts['stories'] * 40,
      'comments' => $counts['comments'] * 15,
      'likes' => $counts['likes'] * 5,
      'following' => $counts['following'] * 10,
      'regional_messages' => $counts['regional_messages'] * 8,
      'discovery_tasks' => $counts['discovery_task_xp'],
    ],
  ];
}
