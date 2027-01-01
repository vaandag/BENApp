import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../core/theme/app_tokens.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../features/identity/domain/ben_user.dart';
import '../services/auth_service.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_surface.dart';

class CoinWalletScreen extends StatefulWidget {
  final EconomyRepositoryContract economyRepository;

  const CoinWalletScreen({
    super.key,
    required this.economyRepository,
  });

  @override
  State<CoinWalletScreen> createState() => _CoinWalletScreenState();
}

class _CoinWalletScreenState extends State<CoinWalletScreen> {
  final InAppPurchase _store = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;

  bool _loading = true;
  bool _storeAvailable = false;
  bool _purchasesEnabled = false;
  bool _buying = false;
  int _balance = 0;
  String? _message;
  List<Map<String, dynamic>> _packages = const [];
  List<Map<String, dynamic>> _purchases = const [];
  Map<String, ProductDetails> _products = const {};

  @override
  void initState() {
    super.initState();
    _purchaseSubscription = _store.purchaseStream.listen(
      _handlePurchaseUpdates,
      onError: (Object error) {
        if (mounted) {
          setState(() => _message = 'Mağaza bağlantısı hatası: $error');
        }
      },
    );
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.economyRepository.getCoinPackages(),
        widget.economyRepository.getCoinWallet(),
        _store.isAvailable(),
      ]);

      final catalog = results[0] as Map<String, dynamic>;
      final wallet = results[1] as Map<String, dynamic>;
      final available = results[2] as bool;
      final packages = (catalog['packages'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);

      final products = <String, ProductDetails>{};
      var productMessage = '';
      if (available && packages.isNotEmpty) {
        final ids = packages
            .map((row) => row['product_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet();
        if (ids.isNotEmpty) {
          final response = await _store.queryProductDetails(ids);
          for (final product in response.productDetails) {
            products[product.id] = product;
          }
          if (response.error != null) {
            productMessage = response.error!.message;
          } else if (response.notFoundIDs.isNotEmpty) {
            productMessage =
                'Bazı jeton paketleri App Store veya Google Play tarafında henüz tanımlı değil.';
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _balance = _readInt(wallet['available_coins']);
        _purchases = (wallet['purchases'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
        _packages = packages;
        _products = products;
        _storeAvailable = available;
        _purchasesEnabled = catalog['purchases_enabled'] == true;
        _message = (catalog['message']?.toString().trim().isNotEmpty ?? false)
            ? catalog['message'].toString()
            : productMessage.isNotEmpty
                ? productMessage
                : null;
      });
      _syncCurrentUserBalance(_balance);
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = 'Cüzdan bilgileri alınamadı: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _readInt(Object? value) => int.tryParse('${value ?? ''}') ?? 0;

  void _syncCurrentUserBalance(int balance) {
    final current = AuthService.currentUser;
    if (current == null) return;
    AuthService.currentUser = BenUser.fromJson({
      ...current.toJson(),
      'coins': balance,
    });
    unawaited(AuthService.persistCurrentUser().catchError((_) {}));
  }

  Future<void> _buy(ProductDetails product) async {
    if (!_purchasesEnabled || !_storeAvailable || _buying) return;
    setState(() {
      _buying = true;
      _message = 'Mağaza satın alma ekranı açılıyor…';
    });
    try {
      await _store.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
        autoConsume: true,
      );
    } catch (error) {
      if (mounted) setState(() => _message = 'Satın alma başlatılamadı: $error');
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  Future<void> _handlePurchaseUpdates(List<PurchaseDetails> updates) async {
    for (final purchase in updates) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          if (mounted) {
            setState(() => _message = 'Ödeme mağaza tarafından beklemede.');
          }
          break;
        case PurchaseStatus.error:
          if (mounted) {
            setState(() {
              _message = purchase.error?.message ?? 'Satın alma tamamlanamadı.';
            });
          }
          break;
        case PurchaseStatus.canceled:
          if (mounted) setState(() => _message = 'Satın alma iptal edildi.');
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          try {
            final store = Platform.isIOS ? 'apple' : 'google';
            final proof = purchase.verificationData.serverVerificationData;
            final result = await widget.economyRepository.verifyCoinPurchase(
              store: store,
              productId: purchase.productID,
              verificationData: proof,
              transactionId: purchase.purchaseID,
            );
            final balance = _readInt(result['available_coins']);
            _balance = balance;
            _syncCurrentUserBalance(balance);
            if (purchase.pendingCompletePurchase) {
              await _store.completePurchase(purchase);
            }
            if (mounted) {
              setState(() {
                _message = 'Jetonlar cüzdanına eklendi.';
              });
              await _load();
            }
          } catch (error) {
            // Do not finish a transaction until the trusted backend confirms it.
            // Unfinished transactions can be delivered again on the next launch.
            if (mounted) {
              setState(() {
                _message =
                    'Satın alma doğrulaması tamamlanmadı. Jeton eklenmedi; işlem doğrulama için beklemede. $error';
              });
            }
          }
          break;
      }
    }
  }

  @override
  void dispose() {
    _purchaseSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
        backgroundColor: BenTokens.night,
        foregroundColor: Colors.white,
        title: const Text(
          'JETON CÜZDANI',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading && _packages.isEmpty
          ? const Center(
              child: CircularProgressIndicator(color: BenTokens.cyan),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _walletBalanceCard(),
                  const SizedBox(height: 18),
                  const Text(
                    'JETON PAKETLERİ',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .8,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (!_storeAvailable)
                    _statusCard(
                      'App Store / Google Play mağaza bağlantısına şu anda ulaşılamıyor.',
                      warning: true,
                    )
                  else if (_packages.isEmpty)
                    _statusCard(
                      'Jeton paketleri henüz mağaza sunucusunda tanımlanmadı.',
                      warning: true,
                    ),
                  if (_message != null && _message!.isNotEmpty) ...[
                    _statusCard(
                      _message!,
                      warning: !_purchasesEnabled,
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final package in _packages) _packageTile(package),
                  if (_packages.isEmpty)
                    const SizedBox(height: 72),
                  const SizedBox(height: 20),
                  const Text(
                    'SON SATIN ALMALAR',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .8,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_purchases.isEmpty)
                    const Text(
                      'Henüz jeton satın alma işlemi bulunmuyor.',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  for (final purchase in _purchases.take(10))
                    _purchaseRow(purchase),
                  const SizedBox(height: 16),
                  const Text(
                    'Jetonlar BEN içindeki sanal hediyeler için kullanılır. Mağaza fiyatı ve ödeme, satın alma sırasında ilgili mağazada gösterilir.',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _walletBalanceCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            BenTokens.panel,
            BenTokens.cyan.withValues(alpha: .14),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.account_balance_wallet_rounded,
            color: BenTokens.cyan,
            size: 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'KULLANILABİLİR JETON',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .7,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$_balance',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.toll_rounded, color: BenTokens.gold, size: 27),
        ],
      ),
    );
  }

  Widget _packageTile(Map<String, dynamic> package) {
    final productId = package['product_id']?.toString() ?? '';
    final coins = _readInt(package['coins']);
    final product = _products[productId];
    final canBuy = _purchasesEnabled &&
        _storeAvailable &&
        product != null &&
        !_buying;
    return Padding(
      padding: const EdgeInsets.only(bottom: BenTokens.space2),
      child: BenSurface(
        padding: const EdgeInsets.symmetric(
          horizontal: BenTokens.space3,
          vertical: BenTokens.space3,
        ),
        radius: const BorderRadius.all(
          Radius.circular(BenTokens.radiusMd),
        ),
        child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: BenTokens.gold.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.toll_rounded, color: BenTokens.gold),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$coins JETON',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  product?.price ??
                      (_storeAvailable
                          ? 'Mağaza ürünü bulunamadı'
                          : 'Mağaza bağlantısı yok'),
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: canBuy ? () => _buy(product) : null,
            style: FilledButton.styleFrom(
              backgroundColor: BenTokens.cyan,
              foregroundColor: BenTokens.ink,
              disabledBackgroundColor: Colors.white12,
              disabledForegroundColor: Colors.white38,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            child: Text(_purchasesEnabled ? 'YÜKLE' : 'KAPALI'),
          ),
        ],
      ),
      ),
    );
  }

  Widget _purchaseRow(Map<String, dynamic> purchase) {
    final status = purchase['status']?.toString() ?? 'pending';
    final label = switch (status) {
      'credited' => 'Tamamlandı',
      'refunded' => 'İade edildi',
      'revoked' => 'Geri alındı',
      _ => status,
    };
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 2),
      leading: const Icon(Icons.receipt_long_rounded, color: BenTokens.cyan),
      title: Text(
        '${_readInt(purchase['coin_amount'])} jeton',
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        purchase['product_id']?.toString() ?? '',
        style: const TextStyle(color: Colors.white54, fontSize: 10),
      ),
      trailing: Text(
        label,
        style: const TextStyle(color: Colors.white60, fontSize: 10),
      ),
    );
  }

  Widget _statusCard(String message, {required bool warning}) => Container(
        margin: const EdgeInsets.only(bottom: BenTokens.space3),
        padding: const EdgeInsets.all(BenTokens.space3),
        decoration: BoxDecoration(
          color: (warning ? BenTokens.gold : BenTokens.cyan)
              .withValues(alpha: .10),
          borderRadius: BorderRadius.circular(BenTokens.radiusMd),
          border: Border.all(
            color: (warning ? BenTokens.gold : BenTokens.cyan)
                .withValues(alpha: .24),
          ),
        ),
        child: Text(
          message,
          style: const TextStyle(
            color: BenTokens.muted,
            fontSize: 11,
            height: 1.4,
          ),
        ),
      );
}
