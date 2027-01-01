import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';

import '../core/theme/app_tokens.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class CreatorEarningsScreen extends StatefulWidget {
  final EconomyRepositoryContract economyRepository;

  const CreatorEarningsScreen({
    super.key,
    required this.economyRepository,
  });

  @override
  State<CreatorEarningsScreen> createState() => _CreatorEarningsScreenState();
}

class _CreatorEarningsScreenState extends State<CreatorEarningsScreen> {
  Map<String, dynamic>? _summary;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _number(String key) =>
      int.tryParse('${_summary?[key] ?? ''}') ?? 0;

  List<Map<String, dynamic>> get _items =>
      (_summary?['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result =
          await widget.economyRepository.getCreatorEarnings(limit: 50);
      if (!mounted) return;
      setState(() => _summary = result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Yayıncı kazançları alınamadı: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: BenTokens.night,
      appBar: BENAppBar(
        backgroundColor: BenTokens.night,
        foregroundColor: Colors.white,
        title: const Text(
          'YAYINCI KAZANÇLARI',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: _loading && _summary == null
          ? const Center(
              child: CircularProgressIndicator(color: BenTokens.cyan),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                children: [
                  if (_error != null) _errorCard(_error!),
                  _totalCard(),
                  const SizedBox(height: 13),
                  Row(
                    children: [
                      Expanded(
                        child: _metricCard(
                          'Bekleyen',
                          _number('pending_gift_coins'),
                          Icons.hourglass_top_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricCard(
                          'Onaylanan',
                          _number('settled_gift_coins'),
                          Icons.verified_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _metricCard(
                    'Eski dönem hediye jetonları',
                    _number('legacy_gift_coins'),
                    Icons.history_rounded,
                    fullWidth: true,
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: BenTokens.panel2,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: BenTokens.gold.withValues(alpha: .24),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: BenTokens.gold,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Bu değerler canlı yayın hediyelerinden kazanılan sanal hediye jetonlarıdır. Nakit para değildir; şu anda çekim veya nakde dönüştürme yapılamaz.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'SON HEDİYE KAYITLARI',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .7,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (items.isEmpty)
                    _emptyState()
                  else
                    for (final item in items) _giftRow(item),
                  const SizedBox(height: 12),
                  Text(
                    '${_number('gift_count')} toplam hediye kaydı',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _totalCard() {
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            BenTokens.panel,
            BenTokens.cyan.withValues(alpha: .13),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .32)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.auto_graph_rounded,
            color: BenTokens.cyan,
            size: 30,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TOPLAM HEDİYE JETONU',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .6,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${_number('total_gift_coins')}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 29,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricCard(
    String title,
    int amount,
    IconData icon, {
    bool fullWidth = false,
  }) {
    final child = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: BenTokens.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: BenTokens.cyan, size: 19),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                ),
                const SizedBox(height: 3),
                Text(
                  '$amount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return fullWidth ? SizedBox(width: double.infinity, child: child) : child;
  }

  Widget _giftRow(Map<String, dynamic> item) {
    final key = item['gift_key']?.toString() ?? 'gift';
    final name = _giftName(key);
    final quantity = int.tryParse('${item['quantity'] ?? 1}') ?? 1;
    final amount =
        int.tryParse('${item['gross_coin_amount'] ?? 0}') ?? 0;
    final sender = item['sender_username']?.toString().trim();
    final status = _statusName(item['status']?.toString() ?? '');
    final date = _formatDate(item['created_at']?.toString());
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: BenTokens.line),
      ),
      child: Row(
        children: [
          Container(
            width: 39,
            height: 39,
            decoration: BoxDecoration(
              color: BenTokens.cyan.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              color: BenTokens.cyan,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name × $quantity',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${sender == null || sender.isEmpty ? 'Bir kullanıcı' : sender} • $status',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                ),
                if (date.isNotEmpty)
                  Text(
                    date,
                    style: const TextStyle(color: Colors.white38, fontSize: 9),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '+$amount',
            style: const TextStyle(
              color: BenTokens.cyanBright,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: BenTokens.line),
        ),
        child: const Column(
          children: [
            Icon(Icons.card_giftcard_rounded, color: BenTokens.cyan, size: 30),
            SizedBox(height: 8),
            Text(
              'Henüz hediye kaydın yok',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Canlı yayınlarında aldığın hediyeler burada listelenir.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _errorCard(String message) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: BenTokens.panel2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: BenTokens.danger.withValues(alpha: .45)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
            IconButton(
              tooltip: 'Tekrar dene',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded, color: BenTokens.cyan),
            ),
          ],
        ),
      );

  String _giftName(String key) => switch (key) {
        'rose' => 'Gül',
        'heart' => 'Kalp',
        'star' => 'Yıldız',
        'coffee' => 'Kahve',
        'crown' => 'Taç',
        'diamond' => 'Elmas',
        'rocket' => 'Roket',
        'fireworks' => 'Havai fişek',
        'galaxy' => 'Galaksi',
        _ => 'Hediye',
      };

  String _statusName(String status) => switch (status) {
        'pending' => 'Bekliyor',
        'settled' => 'Onaylandı',
        'legacy' => 'Eski kayıt',
        'reversed' => 'Geri alındı',
        _ => 'İşleniyor',
      };

  String _formatDate(String? value) {
    final date = DateTime.tryParse(value ?? '')?.toLocal();
    if (date == null) return '';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day.$month.${date.year} • $hour:$minute';
  }
}
