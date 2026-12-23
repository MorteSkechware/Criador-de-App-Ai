import 'package:material_ui/material_ui.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

import '../services/unity_ads_service.dart';

/// Faixa de anúncio no pé da tela inicial. Sem anúncio carregado, não ocupa espaço.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AdConfig?>(
        valueListenable: UnityAdsService.instance.ready,
        builder: (context, ad, _) {
          if (ad == null || ad.banner.isEmpty || _failed) return const SizedBox.shrink();
          return Material(
            key: const ValueKey('adBanner'),
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: UnityBannerAd(
                  placementId: ad.banner,
                  onFailed: (_, _, _) {
                    if (mounted) setState(() => _failed = true);
                  },
                ),
              ),
            ),
          );
        },
      );
}
