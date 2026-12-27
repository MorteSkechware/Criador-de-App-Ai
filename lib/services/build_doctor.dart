import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:xml/xml.dart';

import 'apk_workbench.dart';

/// "Médico da build" (ideias do ApkCraft, reescritas no Criador):
/// - [SourceCheck]: checagem rápida do código gerado ANTES do aapt2/ECJ/D8 (acha o erro em segundos);
/// - [InstallDoctor]: nota "vai instalar?" de 0 a 100 para um APK pronto, com o motivo de cada problema;
/// - [PermissionInfo]: explica cada permissão do manifesto;
/// - [BuildFingerprint]: impressão digital do projeto para reaproveitar o APK quando nada mudou.

/// Nível de cada checagem.
enum CheckLevel { ok, warning, error }

class BuildIssue {
  const BuildIssue(this.level, this.title, {this.path = '', this.line = 0, this.detail = '', this.tip = ''});

  final CheckLevel level;
  final String title;

  /// Arquivo (no projeto gerado ou no APK) e linha, quando se sabe.
  final String path;
  final int line;
  final String detail;

  /// O que fazer para resolver.
  final String tip;

  bool get isError => level == CheckLevel.error;

  String get where => path.isEmpty ? '' : (line > 0 ? '$path:$line' : path);

  @override
  String toString() => [title, if (where.isNotEmpty) '($where)', if (detail.isNotEmpty) '- $detail'].join(' ');
}

// ============================================================================
// Checagem antes de compilar
// ============================================================================
class SourceCheck {
  SourceCheck._();

  static final packageName = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$');

  /// Confere os arquivos de texto do projeto gerado (o mesmo mapa do CodeGen.generate).
  /// Só devolve problemas que com certeza quebram a compilação ou a instalação.
  static List<BuildIssue> check(Map<String, Object> files) {
    final out = <BuildIssue>[];
    for (final e in files.entries) {
      final v = e.value;
      if (v is! String) continue;
      out.addAll(checkFile(e.key, v));
    }
    return out;
  }

  /// Confere um arquivo só (também usado nos passos da IA da Oficina).
  static List<BuildIssue> checkFile(String path, String text) {
    final lower = path.toLowerCase();
    final out = <BuildIssue>[];
    if (lower.endsWith('.xml')) {
      final err = xmlError(text);
      if (err != null) {
        out.add(
          BuildIssue(
            CheckLevel.error,
            'XML com erro',
            path: path,
            line: err.$1,
            detail: err.$2,
            tip: 'Confira as tags abertas/fechadas e as aspas dos atributos.',
          ),
        );
      } else if (lower.endsWith('androidmanifest.xml')) {
        out.addAll(manifestIssues(text, path: path));
      }
    } else if (lower.endsWith('.json')) {
      try {
        jsonDecode(text);
      } on FormatException catch (e) {
        out.add(BuildIssue(CheckLevel.error, 'JSON com erro', path: path, detail: e.message));
      }
    } else if (lower.endsWith('.java') || lower.endsWith('.kt') || lower.endsWith('.gradle') || lower.endsWith('.kts')) {
      final b = braceError(text);
      if (b != null) {
        out.add(
          BuildIssue(
            CheckLevel.error,
            'Chaves ou parênteses sem par',
            path: path,
            line: b.$1,
            detail: b.$2,
            tip: 'Algum bloco de código ficou com { ou ( sem fechar (ou fechado a mais).',
          ),
        );
      }
    }
    return out;
  }

  /// (linha, mensagem) do primeiro erro de XML, ou null quando está bem formado.
  static (int, String)? xmlError(String text) {
    try {
      XmlDocument.parse(text);
      return null;
    } on XmlParserException catch (e) {
      return (e.line, e.message);
    } on XmlTagException catch (e) {
      return (e.line, e.message);
    } on XmlException catch (e) {
      return (0, e.message);
    }
  }

  /// Problemas do AndroidManifest.xml (texto).
  static List<BuildIssue> manifestIssues(String xml, {String path = 'AndroidManifest.xml', int? targetSdk}) {
    final out = <BuildIssue>[];
    if (!xml.contains('<manifest')) out.add(BuildIssue(CheckLevel.error, 'Falta a tag <manifest>', path: path));
    if (!xml.contains('<application')) out.add(BuildIssue(CheckLevel.error, 'Falta a tag <application>', path: path));
    final pkg = RegExp(r'<manifest\b[^>]*\bpackage="([^"]*)"').firstMatch(xml)?.group(1);
    if (pkg != null && !packageName.hasMatch(pkg)) {
      out.add(
        BuildIssue(
          CheckLevel.error,
          'Nome do pacote inválido',
          path: path,
          detail: '"$pkg" não segue o padrão com.empresa.app.',
          tip: 'Troque em Configurações do app.',
        ),
      );
    }
    final noExported = componentsWithoutExported(xml);
    if (noExported.isNotEmpty && (targetSdk == null || targetSdk >= 31)) {
      out.add(
        BuildIssue(
          targetSdk == null ? CheckLevel.warning : CheckLevel.error,
          'android:exported faltando',
          path: path,
          detail: '${noExported.take(3).join(', ')}${noExported.length > 3 ? '…' : ''} têm <intent-filter> sem android:exported.',
          tip: 'No Android 12+ o celular recusa instalar. Ponha android:exported="true" (ou "false").',
        ),
      );
    }
    return out;
  }

  /// Activities/services/receivers que têm intent-filter mas não dizem android:exported.
  static List<String> componentsWithoutExported(String xml) {
    final out = <String>[];
    final re = RegExp(r'<(activity|activity-alias|service|receiver)\b([^>]*?)(/?)>', dotAll: true);
    for (final m in re.allMatches(xml)) {
      if (m.group(3) == '/') continue; // sem corpo: não tem intent-filter
      final tag = m.group(1)!;
      final close = xml.indexOf('</$tag>', m.end);
      if (close < 0) continue;
      final body = xml.substring(m.end, close);
      if (!body.contains('<intent-filter')) continue;
      if (m.group(2)!.contains('android:exported=')) continue;
      out.add(RegExp(r'android:name="([^"]*)"').firstMatch(m.group(2)!)?.group(1) ?? tag);
    }
    return out;
  }

  /// (linha, mensagem) quando { } ou ( ) não fecham; ignora textos, caracteres e comentários.
  static (int, String)? braceError(String code) {
    final stack = <(String, int)>[];
    var line = 1;
    var i = 0;
    final n = code.length;
    while (i < n) {
      final c = code[i];
      final next = i + 1 < n ? code[i + 1] : '';
      if (c == '\n') {
        line++;
        i++;
        continue;
      }
      if (c == '/' && next == '/') {
        while (i < n && code[i] != '\n') {
          i++;
        }
        continue;
      }
      if (c == '/' && next == '*') {
        i += 2;
        while (i < n && !(code[i] == '*' && i + 1 < n && code[i + 1] == '/')) {
          if (code[i] == '\n') line++;
          i++;
        }
        i += 2;
        continue;
      }
      if (c == '"' && code.startsWith('"""', i)) {
        // text block (Java 15+) / string bruta do Kotlin
        i += 3;
        while (i < n && !code.startsWith('"""', i)) {
          if (code[i] == '\n') line++;
          i++;
        }
        i += 3;
        continue;
      }
      if (c == '"' || c == "'") {
        i++;
        while (i < n && code[i] != c && code[i] != '\n') {
          if (code[i] == '\\') i++;
          i++;
        }
        i++;
        continue;
      }
      if (c == '{' || c == '(') {
        stack.add((c, line));
      } else if (c == '}' || c == ')') {
        final want = c == '}' ? '{' : '(';
        if (stack.isEmpty) return (line, "'$c' a mais, sem '$want' antes.");
        final top = stack.removeLast();
        if (top.$1 != want) return (line, "'$c' fecha um '${top.$1}' aberto na linha ${top.$2}.");
      }
      i++;
    }
    if (stack.isNotEmpty) {
      final top = stack.last;
      return (top.$2, "'${top.$1}' aberto aqui e nunca fechado.");
    }
    return null;
  }
}

// ============================================================================
// Vai instalar? (APK pronto)
// ============================================================================
class ZipEntryInfo {
  const ZipEntryInfo(this.name, this.method, this.dataOffset);
  final String name;

  /// 0 = guardado (sem compressão), 8 = comprimido.
  final int method;
  final int dataOffset;

  bool get stored => method == 0;
}

class InstallReport {
  InstallReport(this.checks);

  final List<BuildIssue> checks;

  int get errors => checks.where((c) => c.level == CheckLevel.error).length;
  int get warnings => checks.where((c) => c.level == CheckLevel.warning).length;

  /// 0 a 100 (cada erro tira 22, cada aviso tira 8, como no ApkCraft).
  int get score => (100 - errors * 22 - warnings * 8).clamp(0, 100);
  bool get canInstall => errors == 0;

  String get summary => errors > 0
      ? '$errors erro(s) impedem instalar${warnings > 0 ? ' · $warnings aviso(s)' : ''}'
      : warnings > 0
      ? 'Instala · $warnings aviso(s) para melhorar'
      : 'Pronto para instalar';

  /// Texto para pedir à IA uma correção.
  String aiPrompt() {
    final bad = checks.where((c) => c.level != CheckLevel.ok).toList();
    if (bad.isEmpty) return 'O APK está pronto para instalar. Sugira melhorias.';
    return 'Corrija estes problemas para o APK instalar:\n'
        '${bad.map((c) => '- ${c.title}${c.where.isEmpty ? '' : ' (${c.where})'}${c.detail.isEmpty ? '' : ': ${c.detail}'}').join('\n')}';
  }
}

class InstallDoctor {
  InstallDoctor._();

  /// Lê o diretório central do ZIP: nome, compressão e onde começam os dados de cada arquivo.
  static List<ZipEntryInfo> zipEntries(Uint8List z) {
    final bd = ByteData.sublistView(z);
    var eocd = -1;
    for (var i = z.length - 22; i >= 0 && i >= z.length - 22 - 65535; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) return const [];
    final count = bd.getUint16(eocd + 10, Endian.little);
    var p = bd.getUint32(eocd + 16, Endian.little);
    final out = <ZipEntryInfo>[];
    for (var k = 0; k < count && p + 46 <= z.length; k++) {
      if (bd.getUint32(p, Endian.little) != 0x02014b50) break;
      final method = bd.getUint16(p + 10, Endian.little);
      final nLen = bd.getUint16(p + 28, Endian.little);
      final xLen = bd.getUint16(p + 30, Endian.little);
      final cLen = bd.getUint16(p + 32, Endian.little);
      final lho = bd.getUint32(p + 42, Endian.little);
      final name = utf8.decode(z.sublist(p + 46, p + 46 + nLen), allowMalformed: true);
      var data = -1;
      if (lho + 30 <= z.length && bd.getUint32(lho, Endian.little) == 0x04034b50) {
        data = lho + 30 + bd.getUint16(lho + 26, Endian.little) + bd.getUint16(lho + 28, Endian.little);
      }
      out.add(ZipEntryInfo(name, method, data));
      p += 46 + nLen + xLen + cLen;
    }
    return out;
  }

  /// Analisa um APK já lido pela Oficina ([ApkOverview.read]).
  static InstallReport analyze(Uint8List apk, ApkOverview o) {
    final checks = <BuildIssue>[];
    final entries = zipEntries(apk);
    final byName = {for (final e in entries) e.name: e};
    final target = int.tryParse(o.targetSdk ?? '');

    // 1. manifesto
    final m = byName['AndroidManifest.xml'];
    if (m == null || o.manifest == null) {
      checks.add(
        const BuildIssue(CheckLevel.error, 'AndroidManifest.xml faltando', tip: 'Todo APK precisa do manifesto compilado (AXML) na raiz.'),
      );
    } else {
      final raw = _manifestBytes(apk);
      if (raw != null && !AxmlText.isBinary(raw)) {
        checks.add(
          const BuildIssue(
            CheckLevel.error,
            'Manifesto em texto puro',
            path: 'AndroidManifest.xml',
            detail: 'O Android só instala o manifesto compilado (AXML).',
            tip: 'Gere o APK pelo Criador para compilar com o aapt2.',
          ),
        );
      } else {
        final pkg = o.packageId ?? '';
        if (!SourceCheck.packageName.hasMatch(pkg)) {
          checks.add(BuildIssue(CheckLevel.error, 'Nome do pacote inválido', path: 'AndroidManifest.xml', detail: '"$pkg"'));
        } else {
          checks.add(
            BuildIssue(CheckLevel.ok, 'Manifesto compilado', detail: '$pkg · versão ${o.versionName ?? '?'} (${o.versionCode ?? '?'})'),
          );
        }
        checks.addAll(SourceCheck.manifestIssues(o.manifest!, targetSdk: target ?? 1).where((i) => i.title.startsWith('android:exported')));
      }
    }

    // 2. resources.arsc
    final arsc = byName['resources.arsc'];
    if (arsc == null) {
      checks.add(
        const BuildIssue(CheckLevel.warning, 'Sem resources.arsc', detail: 'Os recursos (@string, @layout…) não foram compilados.'),
      );
    } else if (!arsc.stored || arsc.dataOffset % 4 != 0) {
      final hard = (target ?? 0) >= 30;
      checks.add(
        BuildIssue(
          hard ? CheckLevel.error : CheckLevel.warning,
          'resources.arsc ${arsc.stored ? 'desalinhado' : 'comprimido'}',
          path: 'resources.arsc',
          detail: 'Apps para Android 11+ precisam dele sem compressão e alinhado em 4 bytes.',
          tip: 'Gere o APK de novo na Oficina (ela realinha ao assinar).',
        ),
      );
    } else {
      checks.add(const BuildIssue(CheckLevel.ok, 'resources.arsc sem compressão e alinhado'));
    }

    // 3. DEX
    final dexNames = entries.where((e) => RegExp(r'^classes\d*\.dex$').hasMatch(e.name)).toList();
    if (dexNames.isEmpty) {
      checks.add(const BuildIssue(CheckLevel.error, 'Nenhum classes.dex', detail: 'Sem código compilado o app não abre.'));
    } else if (o.dex.length < dexNames.length) {
      checks.add(
        BuildIssue(
          CheckLevel.error,
          'DEX inválido',
          detail: '${dexNames.length - o.dex.length} de ${dexNames.length} arquivo(s) DEX não puderam ser lidos.',
        ),
      );
    } else {
      checks.add(BuildIssue(CheckLevel.ok, '${o.dex.length} DEX válido(s)', detail: '${o.totalClasses} classes'));
    }

    // 4. assinatura
    final sig = o.signature;
    if (!sig.signed) {
      checks.add(
        const BuildIssue(
          CheckLevel.error,
          'Sem assinatura',
          detail: 'O Android não instala APK sem assinatura.',
          tip: 'Gere o APK pela Oficina: ele sai assinado com a sua chave do Criador.',
        ),
      );
    } else if (!sig.intact) {
      checks.add(
        BuildIssue(
          CheckLevel.error,
          'Arquivos mexidos depois da assinatura',
          detail: [...sig.broken, ...sig.notListed].take(3).join(', '),
          tip: 'Assine de novo (Gerar APK na Oficina).',
        ),
      );
    } else if ((target ?? 0) >= 30 && !sig.v2 && !sig.v3) {
      checks.add(
        const BuildIssue(
          CheckLevel.error,
          'Falta a assinatura v2',
          detail: 'Apps para Android 11+ precisam do esquema v2 ou v3.',
          tip: 'Gere o APK pela Oficina (assina v1+v2).',
        ),
      );
    } else {
      checks.add(BuildIssue(CheckLevel.ok, 'Assinado com ${sig.schemes}'));
    }

    // 5. bibliotecas nativas
    final so = entries.where((e) => e.name.startsWith('lib/') && e.name.endsWith('.so')).toList();
    if (so.isNotEmpty) {
      final bad = so.where((e) => e.stored && e.dataOffset % 4096 != 0).toList();
      if (bad.isNotEmpty) {
        checks.add(
          BuildIssue(
            CheckLevel.warning,
            'Bibliotecas .so sem alinhamento de página',
            detail: '${so.length - bad.length}/${so.length} alinhada(s) em 4 KB.',
            tip: 'Gere o APK de novo na Oficina (realinha).',
          ),
        );
      } else {
        checks.add(BuildIssue(CheckLevel.ok, 'Bibliotecas nativas OK', detail: o.nativeAbis.join(', ')));
      }
    }

    // 6. versão do Android
    final min = int.tryParse(o.minSdk ?? '');
    if (min != null && min > 26) {
      checks.add(BuildIssue(CheckLevel.warning, 'Android mínimo alto', detail: 'API $min: celulares mais antigos não instalam.'));
    }
    return InstallReport(checks);
  }

  static Uint8List? _manifestBytes(Uint8List apk) {
    try {
      final f = ZipDecoder().decodeBytes(apk).findFile('AndroidManifest.xml');
      return f == null ? null : Uint8List.fromList(f.content as List<int>);
    } catch (_) {
      return null;
    }
  }
}

// ============================================================================
// Permissões explicadas
// ============================================================================
class PermissionInfo {
  const PermissionInfo(this.name, this.label, this.explain, {this.asksUser = false});

  final String name;
  final String label;
  final String explain;

  /// Precisa pedir ao usuário com o app aberto (permissão "perigosa").
  final bool asksUser;

  static const _known = <String, (String, String, bool)>{
    'INTERNET': ('Internet', 'Acesso à rede: APIs, Firebase, imagens da web.', false),
    'ACCESS_NETWORK_STATE': ('Estado da rede', 'Ver se há Wi-Fi ou dados móveis.', false),
    'ACCESS_WIFI_STATE': ('Wi-Fi', 'Ver o Wi-Fi conectado.', false),
    'VIBRATE': ('Vibrar', 'Vibração em botões e alertas.', false),
    'WAKE_LOCK': ('Manter ligado', 'Deixa a tela/CPU ligada (áudio, downloads).', false),
    'RECEIVE_BOOT_COMPLETED': ('Iniciar com o celular', 'Reagenda alarmes e serviços depois de reiniciar.', false),
    'FOREGROUND_SERVICE': ('Serviço em primeiro plano', 'Tarefa longa com notificação fixa.', false),
    'SYSTEM_ALERT_WINDOW': ('Sobre outros apps', 'Janela flutuante; o usuário liga nas configurações.', true),
    'REQUEST_INSTALL_PACKAGES': ('Instalar APKs', 'O usuário precisa liberar "fontes desconhecidas".', true),
    'CAMERA': ('Câmera', 'Pede ao usuário com o app aberto.', true),
    'RECORD_AUDIO': ('Microfone', 'Pede ao usuário para gravar áudio.', true),
    'ACCESS_FINE_LOCATION': ('Localização precisa', 'Pede ao usuário; a Play Store pede justificativa.', true),
    'ACCESS_COARSE_LOCATION': ('Localização aproximada', 'Pede ao usuário.', true),
    'ACCESS_BACKGROUND_LOCATION': ('Localização em segundo plano', 'Pedido separado; a Play Store revisa.', true),
    'POST_NOTIFICATIONS': ('Notificações', 'Obrigatório pedir no Android 13+.', true),
    'READ_EXTERNAL_STORAGE': ('Ler arquivos', 'Até o Android 12; prefira o seletor de arquivos.', true),
    'WRITE_EXTERNAL_STORAGE': ('Gravar arquivos', 'Sem efeito no Android 11+ (use a pasta do app).', true),
    'MANAGE_EXTERNAL_STORAGE': ('Todos os arquivos', 'O usuário libera nas configurações; a Play Store restringe.', true),
    'READ_MEDIA_IMAGES': ('Fotos', 'Android 13+; o seletor de fotos não precisa dela.', true),
    'READ_MEDIA_VIDEO': ('Vídeos', 'Android 13+.', true),
    'READ_MEDIA_AUDIO': ('Músicas', 'Android 13+.', true),
    'READ_CONTACTS': ('Contatos', 'Pede ao usuário.', true),
    'CALL_PHONE': ('Fazer ligações', 'Pede ao usuário.', true),
    'SEND_SMS': ('Enviar SMS', 'Pede ao usuário; a Play Store restringe.', true),
    'BLUETOOTH': ('Bluetooth', 'Conexão Bluetooth (até o Android 11).', false),
    'BLUETOOTH_ADMIN': ('Bluetooth (busca)', 'Procurar aparelhos (até o Android 11).', false),
    'BLUETOOTH_CONNECT': ('Bluetooth conectar', 'Pede ao usuário no Android 12+.', true),
    'BLUETOOTH_SCAN': ('Bluetooth procurar', 'Pede ao usuário no Android 12+.', true),
    'SET_WALLPAPER': ('Papel de parede', 'Trocar o papel de parede.', false),
  };

  static PermissionInfo describe(String permission) {
    final key = permission.split('.').last.toUpperCase();
    final k = _known[key];
    if (k != null) return PermissionInfo(permission, k.$1, k.$2, asksUser: k.$3);
    final label = key.toLowerCase().replaceAll('_', ' ');
    return PermissionInfo(permission, label.isEmpty ? permission : label[0].toUpperCase() + label.substring(1), 'Declarada no manifesto.');
  }

  /// Permissões declaradas num manifesto em texto.
  static List<PermissionInfo> fromManifest(String? xml) {
    if (xml == null) return const [];
    final names = {
      for (final m in RegExp(r'<uses-permission(?:-sdk-23)?\b[^>]*android:name="([^"]+)"').allMatches(xml)) m.group(1)!,
    }.toList()..sort();
    return names.map(describe).toList();
  }
}

// ============================================================================
// Reaproveitar o APK quando nada mudou
// ============================================================================
class BuildFingerprint {
  BuildFingerprint._();

  /// Impressão digital de tudo o que entra no APK: arquivos gerados + opções da build.
  static String of(Map<String, Object> files, Map<String, Object?> options) {
    final d = SHA256Digest();
    void add(List<int> b) {
      final u = b is Uint8List ? b : Uint8List.fromList(b);
      d.update(u, 0, u.length);
    }

    for (final k in files.keys.toList()..sort()) {
      add(utf8.encode('$k\u0000'));
      final v = files[k];
      add(v is String ? utf8.encode(v) : (v as List<int>));
      add(const [0]);
    }
    final keys = options.keys.toList()..sort();
    add(utf8.encode(jsonEncode({for (final k in keys) k: options[k]})));
    final out = Uint8List(d.digestSize);
    d.doFinal(out, 0);
    return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Lê um APK fora da tela e diz se ele vai instalar (nota de 0 a 100).
Future<(InstallReport, ApkOverview)> checkApkFile(File apk) async {
  final bytes = await apk.readAsBytes();
  return Isolate.run(() {
    final o = ApkOverview.read(bytes);
    return (InstallDoctor.analyze(bytes, o), o);
  });
}
