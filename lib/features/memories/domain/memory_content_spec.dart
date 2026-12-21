import '../../../models/memory.dart';

/// Product rules and copy for each first-class BEN content type.
///
/// Every shared World publication requires a current location; the private
/// journal is exempted by its composer. This descriptor owns per-type content requirements. This descriptor owns only the
/// behavior that differs by content type.
final class MemoryContentSpec {
  const MemoryContentSpec({
    required this.type,
    required this.name,
    required this.composerHeading,
    required this.composerDescription,
    required this.titleHint,
    required this.bodyLabel,
    required this.bodyHint,
    required this.mediaPrompt,
    required this.requiresMedia,
    required this.requiresBody,
    required this.requiresLocation,
  });

  final MemoryType type;
  final String name;
  final String composerHeading;
  final String composerDescription;
  final String titleHint;
  final String bodyLabel;
  final String bodyHint;
  final String mediaPrompt;
  final bool requiresMedia;
  final bool requiresBody;
  final bool requiresLocation;

  bool get supportsOptionalLocation => false;

  String? validate({
    required String body,
    required bool hasMedia,
    required bool hasLocation,
  }) {
    if (requiresMedia && !hasMedia) {
      return '$mediaPrompt seçmeden yayınlayamazsın.';
    }
    if (requiresBody && body.trim().isEmpty) {
      return 'Anını yazmadan yayınlayamazsın.';
    }
    if (requiresLocation && !hasLocation) {
      return 'Konum alınamadı. Konum hizmetini açıp tekrar dene.';
    }
    return null;
  }

  static MemoryContentSpec forType(MemoryType type) => switch (type) {
        MemoryType.photo => const MemoryContentSpec(
            type: MemoryType.photo,
            name: 'Fotoğraf',
            composerHeading: 'Fotoğraf anısı oluştur',
            composerDescription: 'Bir kare seç ve o anın hikâyesini bırak.',
            titleHint: 'Fotoğrafına bir başlık ver',
            bodyLabel: 'Fotoğrafın hikâyesi',
            bodyHint: 'Bu fotoğrafın arkasındaki anı anlat…',
            mediaPrompt: 'Fotoğraf',
            requiresMedia: true,
            requiresBody: false,
            requiresLocation: true,
          ),
        MemoryType.video => const MemoryContentSpec(
            type: MemoryType.video,
            name: 'Video',
            composerHeading: 'Video anısı oluştur',
            composerDescription: 'Bir hareketi, sesi veya hikâyeyi kaydet.',
            titleHint: 'Videona bir başlık ver',
            bodyLabel: 'Video açıklaması',
            bodyHint: 'Bu videoda neler oluyor?',
            mediaPrompt: 'Video',
            requiresMedia: true,
            requiresBody: false,
            requiresLocation: true,
          ),
        MemoryType.music => const MemoryContentSpec(
            type: MemoryType.music,
            name: 'Müzik',
            composerHeading: 'Müzik anısı oluştur',
            composerDescription: 'Bir sesi veya şarkıyı anınla ilişkilendir.',
            titleHint: 'Parçaya veya ana bir isim ver',
            bodyLabel: 'Müziğin hikâyesi',
            bodyHint: 'Bu müzik sana neyi veya kimi hatırlatıyor?',
            mediaPrompt: 'Ses dosyası',
            requiresMedia: true,
            requiresBody: false,
            requiresLocation: true,
          ),
        MemoryType.location => const MemoryContentSpec(
            type: MemoryType.location,
            name: 'Konum',
            composerHeading: 'Konum anısı oluştur',
            composerDescription: 'Bir yeri seç ve neden önemli olduğunu kaydet.',
            titleHint: 'Bu yere bir isim ver',
            bodyLabel: 'Bu yer hakkında',
            bodyHint: 'Burayı neden hatırlamak veya keşfetmek istiyorsun?',
            mediaPrompt: 'Medya',
            requiresMedia: false,
            requiresBody: false,
            requiresLocation: true,
          ),
        MemoryType.text => const MemoryContentSpec(
            type: MemoryType.text,
            name: 'Yazı',
            composerHeading: 'Yazı anısı oluştur',
            composerDescription: 'Düşüncelerini, hikâyeni veya günlüğünü yaz.',
            titleHint: 'Yazına bir başlık ver',
            bodyLabel: 'Anını yaz',
            bodyHint: 'Aklından geçenleri burada anlat…',
            mediaPrompt: 'Medya',
            requiresMedia: false,
            requiresBody: true,
            requiresLocation: true,
          ),
      };
}
