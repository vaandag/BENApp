import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../core/theme/app_tokens.dart';
import '../services/location_service.dart';
import '../features/world/domain/world_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'clan_hub_screen.dart';
class CommunityScreen extends StatefulWidget {
  final WorldRepositoryContract worldRepository;
  final ConnectRepositoryContract connectRepository;
  final SocialRepositoryContract socialRepository;

  const CommunityScreen({
    super.key,
    required this.worldRepository,
    required this.connectRepository,
    required this.socialRepository,
  });

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  final LocationService _location = LocationService();
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final TextEditingController _message = TextEditingController();
  int? _roomId;
  String _regionName = 'Bölgen hazırlanıyor…';
  List<Map<String, dynamic>> _messages = const [];
  bool _busy = true;
  bool _sending = false;
  bool _loadingMessages = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    try {
      final location = await _location.getCurrent(
        context,
        showFeedback: false,
      );
      if (location.snapshot == null) {
        _regionName = 'Konum olmadan bölgesel oda belirlenemiyor';
      } else {
        final point = location.snapshot!.latLng;
        final room = await widget.worldRepository.getOrCreateRegionalRoom(
          point.latitude,
          point.longitude,
        );
        _roomId = room.id;
        _regionName = room.name;
        await _loadMessages();
      }
    } catch (error) {
      _showFailure('Bölgesel oda hazırlanamadı', error);
    }

    if (mounted) setState(() => _busy = false);
  }

  void _showFailure(String label, Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$label: ${error.toString().replaceFirst('ApiException: ', '')}',
        ),
      ),
    );
  }

  Future<void> _loadMessages() async {
    final roomId = _roomId;
    if (roomId == null || _loadingMessages) return;
    _loadingMessages = true;
    try {
      final messages = await widget.connectRepository.listRegionalMessages(
        roomId,
      );
      if (mounted) {
        setState(() => _messages = messages);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Bölgesel mesajlar alınamadı: ${error.toString().replaceFirst('ApiException: ', '')}',
            ),
          ),
        );
      }
    } finally {
      _loadingMessages = false;
    }
  }

  Future<void> _send() async {
    final body = _message.text.trim();
    final roomId = _roomId;
    if (_sending || body.isEmpty || roomId == null) return;

    setState(() => _sending = true);
    try {
      await widget.connectRepository.sendRegionalMessage(
        roomId: roomId,
        body: body,
      );
      _message.clear();
      await _loadMessages();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.toString().replaceFirst('ApiException: ', ''),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      appBar: BENAppBar(title: const Text('BEN Topluluk', style: TextStyle(fontWeight: FontWeight.w900)), bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'Bölgesel Sohbet'), Tab(text: 'Klanlar')])),
      body: TabBarView(controller: _tabs, children: [_chat(), ClanHubScreen(repository: widget.socialRepository)]),
    );
  }

  Widget _chat() {
    return Column(children: [
      Container(
        margin: const EdgeInsets.all(14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: BenTokens.cyan.withValues(alpha: .07),
          border: Border.all(color: BenTokens.cyan.withValues(alpha: .15)),
        ),
        child: Row(
          children: [
            const Icon(Icons.location_city_rounded, color: BenTokens.cyan),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Otomatik bölgesel oda', style: TextStyle(fontWeight: FontWeight.w900)),
                  Text(_regionName, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            const Icon(Icons.public_rounded, color: BenTokens.cyan),
          ],
        ),
      ),
      Expanded(child: _busy ? const Center(child: CircularProgressIndicator()) : _roomId == null ? const Center(child: Text('Bölgesel oda için konum gerekli.')) : ListView.builder(reverse: true, padding: const EdgeInsets.fromLTRB(14, 4, 14, 12), itemCount: _messages.length, itemBuilder: (_, i) { final m = _messages[_messages.length - 1 - i]; return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Theme.of(context).colorScheme.surface), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('@${m['username'] ?? 'BEN'}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: BenTokens.cyan)), const SizedBox(height: 3), Text(m['body']?.toString() ?? '')])); })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), child: Row(children: [Expanded(child: TextField(controller: _message, textInputAction: TextInputAction.send, onSubmitted: (_) => _send(), decoration: const InputDecoration(hintText: 'Bölgenle paylaş…'))), const SizedBox(width: 8), IconButton.filled(
        onPressed: _sending ? null : _send,
        icon: _sending
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.send_rounded),
      )]))),
    ]);
  }

}
