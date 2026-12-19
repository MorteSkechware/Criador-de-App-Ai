import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';

import '../services/apk_workbench.dart';
import '../services/build_doctor.dart';

/// Lê um APK fora da tela e diz se ele vai instalar (nota de 0 a 100).
Future<(InstallReport, ApkOverview)> checkApkFile(File apk) async {
  final bytes = await apk.readAsBytes();
  return Isolate.run(() {
    final o = ApkOverview.read(bytes);
    return (InstallDoctor.analyze(bytes, o), o);
  });
}

/// Cartão "Vai instalar?": nota, resumo e cada checagem com o motivo e a dica.
class InstallReportCard extends StatelessWidget {
  const InstallReportCard({super.key, required this.report, this.onAskAi, this.permissions = const []});

  final InstallReport report;

  /// Mostra "Pedir à IA para corrigir" quando há problemas.
  final VoidCallback? onAskAi;
  final List<PermissionInfo> permissions;

  static (IconData, Color) look(CheckLevel l) => switch (l) {
    CheckLevel.ok => (Icons.check_circle, Colors.green),
    CheckLevel.warning => (Icons.warning_amber_rounded, Colors.orange),
    CheckLevel.error => (Icons.cancel, Colors.red),
  };

  @override
  Widget build(BuildContext context) {
    final r = report;
    final color = r.errors > 0 ? Colors.red : (r.warnings > 0 ? Colors.orange : Colors.green);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: r.score / 100,
                        strokeWidth: 5,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.15),
                      ),
                      Text(
                        '${r.score}',
                        style: TextStyle(fontWeight: FontWeight.bold, color: color),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Vai instalar?', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(r.summary),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final c in r.checks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(look(c.level).$1, color: look(c.level).$2, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          if (c.detail.isNotEmpty) Text(c.detail, style: const TextStyle(fontSize: 12)),
                          if (c.tip.isNotEmpty && c.level != CheckLevel.ok)
                            Text('Como resolver: ${c.tip}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (permissions.isNotEmpty) ...[
              const Divider(),
              Text('Permissões (${permissions.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final pm in permissions)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(pm.asksUser ? Icons.front_hand_outlined : Icons.lock_open_outlined, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: pm.label,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              TextSpan(text: pm.asksUser ? ' · pede ao usuário' : ''),
                              TextSpan(text: '\n${pm.explain}', style: const TextStyle(fontSize: 12)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (onAskAi != null && (r.errors > 0 || r.warnings > 0))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onAskAi,
                  icon: const Icon(Icons.auto_fix_high, size: 18),
                  label: const Text('Pedir à IA para corrigir'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
