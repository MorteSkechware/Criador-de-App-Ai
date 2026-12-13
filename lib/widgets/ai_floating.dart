import 'package:material_ui/material_ui.dart';

import '../services/storage.dart';
import '../services/voice_input.dart';

/// IA em modo flutuante no editor (como um mod menu): um botão redondo que se arrasta
/// para qualquer canto e abre uma janelinha para escrever ou falar o pedido.
/// Tocar no microfone usa o comando de voz; segurar o botão também começa a ouvir.
class AiFloating extends StatefulWidget {
  const AiFloating({super.key, required this.child, required this.onRequest, this.onOpenFull});

  final Widget child;

  /// Pedido pronto (escrito ou falado) para a IA do projeto.
  final Future<void> Function(String request) onRequest;

  /// Abre o assistente completo sem pedido.
  final VoidCallback? onOpenFull;

  static bool get enabled => Storage.instance.settings['aiFloating'] != false;

  @override
  State<AiFloating> createState() => _AiFloatingState();
}

class _AiFloatingState extends State<AiFloating> {
  static Offset? _lastPos; // a posição fica entre telas do editor
  Offset? _pos;
  bool _open = false;
  bool _listening = false;
  String? _error;
  final _text = TextEditingController();

  static const _size = 52.0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Offset _clamp(Offset o, Size area) => Offset(
        o.dx.clamp(4.0, (area.width - _size - 4).clamp(4.0, double.infinity)),
        o.dy.clamp(4.0, (area.height - _size - 4).clamp(4.0, double.infinity)),
      );

  Future<void> _voice({bool sendNow = false}) async {
    setState(() {
      _listening = true;
      _error = null;
    });
    try {
      final t = await VoiceInput.listen(prompt: 'Diga o que a IA deve fazer no app');
      if (!mounted) return;
      if (t != null) {
        _text.text = _text.text.trim().isEmpty ? t : '${_text.text.trim()} $t';
        if (sendNow) {
          await _send();
          return;
        }
        setState(() => _open = true);
      }
    } on VoiceError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) {
      setState(() => _error = 'Escreva ou fale o pedido.');
      return;
    }
    setState(() {
      _open = false;
      _error = null;
    });
    _text.clear();
    await widget.onRequest(t);
  }

  @override
  Widget build(BuildContext context) {
    if (!AiFloating.enabled) return widget.child;
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final area = Size(box.maxWidth, box.maxHeight);
      final pos = _clamp(_pos ?? _lastPos ?? Offset(area.width - _size - 12, area.height * 0.45), area);
      final panelW = (area.width - 24).clamp(200.0, 340.0);
      // a janela abre do lado em que há mais espaço
      final left = (pos.dx + _size / 2 - panelW / 2).clamp(12.0, (area.width - panelW - 12).clamp(12.0, double.infinity));
      final below = pos.dy < area.height / 2;
      return Stack(children: [
        Positioned.fill(child: widget.child),
        if (_open)
          Positioned(
            left: left,
            width: panelW,
            top: below ? pos.dy + _size + 8 : null,
            bottom: below ? null : area.height - pos.dy + 8,
            child: Material(
              key: const ValueKey('aiFloatingPanel'),
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              color: cs.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    const Expanded(child: Text('IA do projeto', style: TextStyle(fontWeight: FontWeight.w600))),
                    if (widget.onOpenFull != null)
                      IconButton(
                        tooltip: 'Abrir assistente completo',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.open_in_full, size: 18),
                        onPressed: () {
                          setState(() => _open = false);
                          widget.onOpenFull!();
                        },
                      ),
                    IconButton(
                      tooltip: 'Fechar',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _open = false),
                    ),
                  ]),
                  TextField(
                    key: const ValueKey('aiFloatingText'),
                    controller: _text,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Ex.: coloque um botão Entrar embaixo',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        key: const ValueKey('aiFloatingMic'),
                        tooltip: 'Falar (comando de voz)',
                        icon: Icon(_listening ? Icons.graphic_eq : Icons.mic, color: cs.primary),
                        onPressed: _listening ? null : () => _voice(),
                      ),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_error!, style: TextStyle(color: cs.error, fontSize: 12)),
                    ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const ValueKey('aiFloatingSend'),
                      onPressed: _send,
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Pedir à IA'),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        Positioned(
          left: pos.dx,
          top: pos.dy,
          child: GestureDetector(
            key: const ValueKey('aiFloatingButton'),
            onTap: () => setState(() {
              _open = !_open;
              _error = null;
            }),
            // segurar: já começa a ouvir e manda o pedido falado direto para a IA
            onLongPress: _listening ? null : () => _voice(sendNow: true),
            onPanUpdate: (d) => setState(() => _pos = _lastPos = _clamp(pos + d.delta, area)),
            child: Material(
              elevation: 6,
              shape: const CircleBorder(),
              color: _listening ? cs.tertiary : cs.primary,
              child: SizedBox(
                width: _size,
                height: _size,
                child: Icon(_listening ? Icons.mic : Icons.auto_awesome, color: _listening ? cs.onTertiary : cs.onPrimary),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}
