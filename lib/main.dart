import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/ai_service.dart';
import 'services/storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Storage.instance.init();
  await AiService.instance.load();
  runApp(const CriadorApp());
}

class CriadorApp extends StatelessWidget {
  const CriadorApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Storage.instance.settingsRevision,
        builder: (context, _, _) => MaterialApp(
          title: 'Criador de Apps IA Prime',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: switch (Storage.instance.theme) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          home: const HomeScreen(),
        ),
      );
}
