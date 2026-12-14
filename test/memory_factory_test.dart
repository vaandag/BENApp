import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:benapp/models/memory.dart';

void main() {
  group('Memory factory publication metadata', () {
    final expiry = DateTime.utc(2026, 12, 2, 12);

    test('video preserves story type, expiry and privacy', () {
      final memory = Memory.video(
        video: File('fixture.mp4'),
        location: LatLng(41.0082, 28.9784),
        privacy: 'followers',
        postType: 'story',
        expiresAt: expiry,
      );

      expect(memory.type, MemoryType.video);
      expect(memory.privacy, 'followers');
      expect(memory.postType, 'story');
      expect(memory.expiresAt, expiry);
      expect(memory.hasLocation, isTrue);
    });

    test('music preserves story type, expiry, privacy and audio source', () {
      final memory = Memory.music(
        music: 'audio_fixture.mp3',
        location: LatLng(41.0082, 28.9784),
        privacy: 'followers',
        postType: 'story',
        expiresAt: expiry,
      );

      expect(memory.type, MemoryType.music);
      expect(memory.music, 'audio_fixture.mp3');
      expect(memory.privacy, 'followers');
      expect(memory.postType, 'story');
      expect(memory.expiresAt, expiry);
      expect(memory.hasLocation, isTrue);
    });

    test('location preserves story type, expiry and privacy', () {
      final memory = Memory.location(
        latitude: 41.0082,
        longitude: 28.9784,
        privacy: 'private',
        postType: 'story',
        expiresAt: expiry,
      );

      expect(memory.type, MemoryType.location);
      expect(memory.privacy, 'private');
      expect(memory.postType, 'story');
      expect(memory.expiresAt, expiry);
      expect(memory.hasLocation, isTrue);
    });

    test('text memory preserves its card theme through copyWith', () {
      final memory = Memory.text(text: 'Bir anı', title: 'Başlık', textCardStyle: 'midnight');
      expect(memory.textCardStyle, 'midnight');
      expect(memory.copyWith(title: 'Düzenlendi').textCardStyle, 'midnight');
    });

    test('Journal is a private long-form text format, not a shareable card', () {
      final entry = Memory.text(text: 'Bugün kendime ayırdığım zaman.', title: 'Günlük kaydı', privacy: 'private', entryFormat: 'journal');
      expect(entry.isJournalEntry, isTrue);
      expect(entry.privacy, 'private');
      expect(entry.copyWith(title: 'Düzenlendi').entryFormat, 'journal');
    });
  });
}
