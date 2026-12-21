import 'package:benapp/features/memories/domain/memory_content_spec.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemoryContentSpec', () {
    test('defines a unique content experience for all five memory types', () {
      final specs = MemoryType.values
          .map(MemoryContentSpec.forType)
          .toList(growable: false);

      expect(specs, hasLength(5));
      expect(specs.map((spec) => spec.type).toSet(), MemoryType.values.toSet());
      expect(specs.map((spec) => spec.composerHeading).toSet(), hasLength(5));
      expect(specs.every((spec) => spec.bodyHint.trim().isNotEmpty), isTrue);
    });

    test('requires a selected photo, video or audio file', () {
      for (final type in [
        MemoryType.photo,
        MemoryType.video,
        MemoryType.music,
      ]) {
        final spec = MemoryContentSpec.forType(type);
        expect(spec.requiresMedia, isTrue);
        expect(
          spec.validate(body: '', hasMedia: false, hasLocation: true),
          isNotNull,
        );
        expect(
          spec.validate(body: '', hasMedia: true, hasLocation: true),
          isNull,
        );
      }
    });

    test('requires non-empty writing for text memories', () {
      final spec = MemoryContentSpec.forType(MemoryType.text);
      expect(spec.requiresBody, isTrue);
      expect(
        spec.validate(body: '  ', hasMedia: false, hasLocation: false),
        'Anını yazmadan yayınlayamazsın.',
      );
      expect(
        spec.validate(body: 'Bugün güzel bir gündü.', hasMedia: false, hasLocation: false),
        'Konum alınamadı. Konum hizmetini açıp tekrar dene.',
      );
      expect(
        spec.validate(body: 'Bugün güzel bir gündü.', hasMedia: false, hasLocation: true),
        isNull,
      );
    });

    test('requires a real location for location memories', () {
      final spec = MemoryContentSpec.forType(MemoryType.location);
      expect(spec.requiresLocation, isTrue);
      expect(
        spec.validate(body: '', hasMedia: false, hasLocation: false),
        'Konum alınamadı. Konum hizmetini açıp tekrar dene.',
      );
      expect(
        spec.validate(body: '', hasMedia: false, hasLocation: true),
        isNull,
      );
    });

    test('requires a real current location for every shared content type', () {
      for (final type in MemoryType.values) {
        final spec = MemoryContentSpec.forType(type);
        expect(spec.requiresLocation, isTrue);
        expect(
          spec.validate(
            body: type == MemoryType.text ? 'Bir anı.' : '',
            hasMedia: spec.requiresMedia,
            hasLocation: false,
          ),
          'Konum alınamadı. Konum hizmetini açıp tekrar dene.',
        );
        expect(
          spec.validate(
            body: type == MemoryType.text ? 'Bir anı.' : '',
            hasMedia: spec.requiresMedia,
            hasLocation: true,
          ),
          isNull,
        );
        expect(spec.supportsOptionalLocation, isFalse);
      }
    });
  });
}
