# Arquitetura modular — Criador de Apps IA

Esta etapa é aditiva: os serviços e telas que já existiam foram mantidos. Os novos arquivos ficam em `lib/core/` e funcionam como uma camada de organização sobre a implementação atual.

## Dois caminhos de criação

1. **Sketchware / Sketchware Pro** — `SketchwareBridge` encaminha a leitura de backup `.swb` e a conversão para `AppProject` ao `SketchwareImport` existente. Não promete compatibilidade total: blocos, bibliotecas ou recursos não reconhecidos continuam sujeitos às notas do importador.
2. **Android nativo** — `NativeProjectPipeline` usa o `CodeGen` existente para produzir fontes e o `ApkBuilder` existente para solicitar a compilação no Android.
3. **Ambos** — `CreationProfile` e `CompilerFacade` deixam os dois caminhos habilitados por padrão e centralizam a seleção.

## Arquivos adicionados

- `lib/core/architecture/creation_target.dart`: seleção de destino e perfil.
- `lib/core/architecture/operation_result.dart`: retorno padronizado de sucesso/erro.
- `lib/core/sketchware/sketchware_bridge.dart`: adaptador do importador Sketchware existente.
- `lib/core/native_android/native_project_pipeline.dart`: adaptador do gerador e compilador Android existente.
- `lib/core/compiler/compiler_facade.dart`: ponto único de acesso aos módulos.
- `lib/core/compiler/compiler_modules.dart`: exports públicos.

## Diagnóstico antes de importar (v8)

`lib/core/sketchware/sketchware_diagnosis.dart` converte o backup sem salvar nada e diz se o Java gerado vai compilar. A tela "Projetos do Sketchware" mostra o resultado antes do botão Restaurar.

| Nível | O que procura |
|---|---|
| Impede compilar | bibliotecas locais (local_libs) usadas pelo código, bibliotecas externas citadas no Java, recursos `R.x.y` que não vieram, widgets convertidos para classes de biblioteca (convert), Fragments usados como Fragment, Firebase/AdMob/Maps ligados, blocos desconhecidos |
| Atenção | blocos de código desativados na importação, avisos do gerador, Fragments que viram telas comuns |
| Informação | bibliotecas locais que o código não usa |

```dart
final r = const CompilerFacade().sketchware.diagnoseBackup(bytes, sourcePath: caminho);
if (r.isSuccess && !r.value!.canCompile) mostrar(r.value!.blockers);
```

Conferido com os 15 backups de teste: o diagnóstico bateu com a compilação real (javac) em todos.

## Exemplo de uso

```dart
import 'package:criador_apps_ia/core/compiler/compiler_modules.dart';

const compiler = CompilerFacade();
final status = compiler.validateTarget(CreationTarget.both);
```

Para importar um backup, use `compiler.sketchware.importBackup(bytes, sourcePath: caminho)`. Para gerar fontes Android, use `compiler.nativeAndroid.generateSources(project)`. A compilação no próprio aparelho usa `buildOnDevice(project)` e depende do ambiente Android e dos assets/ferramentas já configurados no projeto.

## Próxima etapa recomendada

Conectar a seleção de destino às telas de criação e adicionar uma camada de diagnóstico de compatibilidade antes da importação/compilação. Depois, ampliar testes com backups reais do Sketchware 6.3 e 7.0. A compilação completa não foi executada nesta etapa; é necessário validar no Flutter/Android Studio.
