<?php
declare(strict_types=1);

/**
 * Remove an account and all records owned by it or attached to its content.
 *
 * The caller must authenticate the user and verify the current password
 * before invoking this function. File removal happens after the database
 * transaction commits so a rollback never leaves a live account without
 * its database records.
 */
function ben_delete_account_data(
  PDO $pdo,
  int $userId,
  string $avatarDirectory,
  string $mediaDirectory
): void {
  if ($userId <= 0) {
    throw new InvalidArgumentException('A positive user ID is required.');
  }

  $pdo->beginTransaction();
  try {
    // Remove signaling and peer rows while the account's live IDs still exist.
    $pdo->prepare(
      'DELETE FROM live_signals
       WHERE live_id IN (SELECT id FROM lives WHERE user_id=?)
          OR from_peer IN (SELECT peer_id FROM live_peers WHERE user_id=?)
          OR to_peer IN (SELECT peer_id FROM live_peers WHERE user_id=?)'
    )->execute([$userId, $userId, $userId]);

    $pdo->prepare(
      'DELETE FROM live_peers
       WHERE user_id=? OR live_id IN (SELECT id FROM lives WHERE user_id=?)'
    )->execute([$userId, $userId]);

    // Remove both reports filed by the account and reports about its content.
    $pdo->prepare(
      "DELETE FROM content_reports
       WHERE reporter_id=?
          OR (target_type='user' AND target_id=?)
          OR (target_type='memory' AND target_id IN (SELECT id FROM memories WHERE user_id=?))
          OR (target_type='comment' AND target_id IN (
                SELECT id FROM comments
                WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)
             ))
          OR (target_type='live' AND target_id IN (SELECT id FROM lives WHERE user_id=?))"
    )->execute([$userId, $userId, $userId, $userId, $userId, $userId]);

    // Reports that remain valid after an administrator leaves retain their
    // moderation outcome, but no longer point to the deleted reviewer account.
    $pdo->prepare(
      'UPDATE content_reports SET reviewed_by=NULL WHERE reviewed_by=?'
    )->execute([$userId]);

    // Notifications are private records for recipients as well as references
    // to actors/content. Remove references to the deleted account and its data
    // before deleting memories, comments, live rooms or the account itself.
    $pdo->prepare(
      "DELETE FROM notifications
       WHERE user_id=? OR actor_user_id=?
          OR (target_type='user' AND target_id=?)
          OR (target_type='memory' AND target_id IN (
                SELECT id FROM memories WHERE user_id=?
             ))
          OR (target_type='comment' AND target_id IN (
                SELECT id FROM comments
                WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)
             ))
          OR target_comment_id IN (
                SELECT id FROM comments
                WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)
             )
          OR (target_type='live' AND target_id IN (SELECT id FROM lives WHERE user_id=?))"
    )->execute([
      $userId, $userId, $userId,
      $userId, $userId, $userId, $userId, $userId, $userId,
    ]);

    // Creator reward records are private financial history tied to both sides
    // of the gift and the live room; remove every reference to deleted content.
    $pdo->prepare(
      'DELETE FROM creator_earnings_ledger
       WHERE creator_user_id=? OR sender_user_id=?
          OR live_id IN (SELECT id FROM lives WHERE user_id=?)'
    )->execute([$userId, $userId, $userId]);

    // Remove account-owned and account-referencing live chat/gift history.
    $pdo->prepare(
      'DELETE FROM live_chat_messages
       WHERE user_id=? OR live_id IN (SELECT id FROM lives WHERE user_id=?)'
    )->execute([$userId, $userId]);
    $pdo->prepare(
      'DELETE FROM live_gifts
       WHERE sender_id=? OR receiver_id=?
          OR live_id IN (SELECT id FROM lives WHERE user_id=?)'
    )->execute([$userId, $userId, $userId]);

    $pdo->prepare('DELETE FROM notification_devices WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM user_privacy_settings WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM password_recovery_codes WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM account_deletion_codes WHERE user_id=?')->execute([$userId]);
    $pdo->prepare(
      'DELETE FROM admin_announcements WHERE admin_user_id=? OR target_user_id=?'
    )->execute([$userId, $userId]);

    $pdo->prepare(
      'DELETE FROM comment_likes
       WHERE user_id=? OR comment_id IN (
         SELECT id FROM comments
         WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)
       )'
    )->execute([$userId, $userId, $userId]);

    $pdo->prepare(
      'DELETE FROM comments
       WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)'
    )->execute([$userId, $userId]);

    $pdo->prepare(
      'DELETE FROM memory_likes
       WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)'
    )->execute([$userId, $userId]);

    $pdo->prepare(
      'DELETE FROM memory_saves
       WHERE user_id=? OR memory_id IN (SELECT id FROM memories WHERE user_id=?)'
    )->execute([$userId, $userId]);

    $pdo->prepare('DELETE FROM memories WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM messages WHERE sender_id=? OR receiver_id=?')->execute([$userId, $userId]);
    $pdo->prepare('DELETE FROM follows WHERE follower_id=? OR following_id=?')->execute([$userId, $userId]);
    // Remove account-owned event and mission records, and participation in
    // activities belonging to other clans, before deleting clan membership.
    $pdo->prepare(
      'DELETE FROM clan_event_attendees
       WHERE user_id=?
          OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)
          OR event_id IN (SELECT id FROM clan_events WHERE created_by=?)'
    )->execute([$userId, $userId, $userId]);
    $pdo->prepare(
      'DELETE FROM clan_events
       WHERE created_by=? OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)'
    )->execute([$userId, $userId]);
    $pdo->prepare(
      'DELETE FROM clan_mission_contributions
       WHERE user_id=? OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)
          OR mission_id IN (SELECT id FROM clan_missions WHERE created_by=?)'
    )->execute([$userId, $userId, $userId]);
    $pdo->prepare(
      'DELETE FROM clan_missions
       WHERE created_by=? OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)'
    )->execute([$userId, $userId]);

    // Remove clan-owned records and conversations before deleting the account.
    $pdo->prepare('DELETE FROM clan_messages WHERE user_id=? OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)')->execute([$userId, $userId]);
    $pdo->prepare('DELETE FROM clan_members WHERE user_id=? OR clan_id IN (SELECT id FROM clans WHERE owner_id=?)')->execute([$userId, $userId]);
    $pdo->prepare('DELETE FROM clans WHERE owner_id=?')->execute([$userId]);

    $pdo->prepare('DELETE FROM regional_messages WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM lives WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM coin_purchases WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM coin_ledger WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM coin_transactions WHERE from_user=? OR to_user=?')->execute([$userId, $userId]);
    $pdo->prepare('DELETE FROM user_blocks WHERE blocker_id=? OR blocked_id=?')->execute([$userId, $userId]);
    $pdo->prepare('DELETE FROM sessions WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM users WHERE id=?')->execute([$userId]);

    $pdo->commit();
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) {
      $pdo->rollBack();
    }
    throw $error;
  }

  foreach ([
    [$avatarDirectory, 'u_' . $userId . '_*'],
    [$mediaDirectory, 'u_' . $userId . '_*'],
  ] as [$directory, $pattern]) {
    if (!is_dir($directory)) {
      continue;
    }
    foreach (glob(rtrim($directory, DIRECTORY_SEPARATOR) . DIRECTORY_SEPARATOR . $pattern) ?: [] as $file) {
      if (is_file($file)) {
        @unlink($file);
      }
    }
  }
}
