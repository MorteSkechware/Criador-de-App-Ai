import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/templates.dart';

/// Projeto em branco com um título (o modelo "Em branco" agora vem vazio, como no Sketchware Pro).
AppProject blankWithTitle(String name) {
  final p = appTemplates.first.build(name);
  p.screens.first.components.add(AppComponent(id: 'titulo', type: CompType.text, text: name, textSize: 24, bold: true));
  return p;
}
