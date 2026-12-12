import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('número do projeto: começa em 601 e segue o maior, como no Sketchware', () {
    expect(Storage.nextNumber([]), 601);
    expect(Storage.nextNumber([AppProject(id: 'a', name: 'a', number: 601), AppProject(id: 'b', name: 'b', number: 605)]), 606);
    expect(Storage.nextNumber([AppProject(id: 'a', name: 'a')]), 601);
    final p = AppProject(id: 'x', name: 'compartilhar texto', number: 601);
    expect(AppProject.fromJson(p.toJson()).number, 601);
    expect(AppProject.fromJson(AppProject(id: 'y', name: 'y').toJson()).number, 0);
  });

  test('nome do backup com o número do projeto', () {
    final st = Storage.instance;
    final p = AppProject(id: 'x', name: 'compartilhar texto', number: 601, packageName: 'com.my.newproject');
    final n = st.backupFileName(p, DateTime(2026, 12, 12, 2, 40, 5));
    expect(n, startsWith('601 - compartilhar texto v1.0'));
    p.number = 0;
    expect(st.backupFileName(p, DateTime(2026, 12, 12)), startsWith('compartilhar texto v1.0'));
  });
}
