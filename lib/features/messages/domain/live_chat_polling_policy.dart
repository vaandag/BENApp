/// Polling budget for live chat reads.
///
/// The API allows 900 chat reads per user per hour. A six-second interval
/// schedules 600 reads per hour, leaving headroom for manual refreshes and
/// another active live-chat surface. HTTP 429 responses use a slower retry.
abstract final class LiveChatPollingPolicy {
  static const int serverReadsPerHour = 900;
  static const Duration normalInterval = Duration(seconds: 6);
  static const Duration rateLimitedInterval = Duration(seconds: 20);

  static int get scheduledReadsPerHour =>
      const Duration(hours: 1).inSeconds ~/ normalInterval.inSeconds;

  static bool get keepsRateLimitHeadroom =>
      scheduledReadsPerHour < serverReadsPerHour;
}
