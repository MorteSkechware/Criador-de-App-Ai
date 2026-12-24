import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ads_service.dart';

/// Faixa de anúncio no pé da tela inicial. Sem anúncio carregado, não ocupa espaço.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key, this.make = _admob});

  /// Cria e começa a carregar a faixa (trocado nos testes).
  final BannerAd Function(String unit, BannerAdListener listener) make;

  static BannerAd _admob(String unit, BannerAdListener listener) => BannerAd(
        adUnitId: unit,
        size: AdSize.banner,
        // sem usar dados pessoais: ninguém deu permissão para isso
        request: const AdRequest(nonPersonalizedAds: true),
        listener: listener,
      );

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AdsService.instance.ready.addListener(_begin);
    _begin();
  }

  void _begin() {
    final c = AdsService.instance.ready.value;
    if (c == null || _ad != null) return;
    _ad = widget.make(
      c.banner,
      BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (_ad == ad) _ad = null;
          if (mounted) setState(() => _loaded = false);
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    AdsService.instance.ready.removeListener(_begin);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    return Material(
      key: const ValueKey('adBanner'),
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: SizedBox(width: ad.size.width.toDouble(), height: ad.size.height.toDouble(), child: AdWidget(ad: ad)),
        ),
      ),
    );
  }
}
