# Criador de Apps IA

App Android feito em Flutter para criar apps no próprio celular, no estilo do Sketchware, com ajuda de IA.

## Recursos

- **Editor visual de telas**, com componentes e pré-visualização num celular desenhado na tela
- **Blocos** em estilo quebra-cabeça para eventos e ações, além de blocos personalizados ("Meus blocos")
- **Geração de APK no aparelho**: aapt2 → ECJ (Java) → D8 (dex) → apksig (assinatura)
- **Importa e exporta projetos do Sketchware / Sketchware Pro** (`.swb` e pastas do app), além de imagens, sons e layouts XML
- **Assistente de IA** com Claude, ChatGPT, Gemini, DeepSeek, Groq, OpenRouter ou Ollama/LM Studio, usando a sua própria chave. Cria apps, corrige erros e monta blocos que faltam. Nada é aplicado sem você revisar
- Modelos prontos e testes automáticos

## Como compilar

Requisitos: Flutter (canal stable, Dart 3.14 ou mais novo), Android SDK e JDK 17.

```bash
flutter pub get
flutter test
flutter build apk --release
```

O APK sai em `build/app/outputs/flutter-apk/app-release.apk`.

### Pelo GitHub

O workflow `.github/workflows/build-apk.yml` roda os testes e gera o APK a cada push na `main` (ou manualmente em **Actions → Build APK → Run workflow**). O APK fica em **Artifacts** no resumo da execução e também é publicado na release **ultima-versao** (link fixo: `releases/latest/download/CriadorDeAppsIA.apk`). A página do app fica em `docs/` (GitHub Pages).

## Observações

- **Assinatura do Criador:** o release ainda usa a chave de debug (`android/app/build.gradle.kts`). Serve para uso pessoal e para distribuir o APK direto. Para a Play Store, crie uma keystore própria e **não** a envie para o repositório (`key.properties`, `*.jks` e `*.keystore` já estão no `.gitignore`).
- **Chave dos apps criados:** a chave que assina os apps gerados (`lvl_key.pk8`) é criada dentro do aparelho e não faz parte do código. Faça backup pela tela de assinatura (exportar `.p12`); sem ela você não consegue atualizar os apps já instalados.
- **HTTP sem HTTPS** fica liberado porque o Ollama/LM Studio roda na rede local, num IP que você escolhe, e o Android não permite liberar uma faixa de IPs.
- **aapt2 só para ARM:** gerar APK num emulador x86 de PC não funciona; use um celular de verdade.

## Licença

© 2026 Daniel (MorteSkechware). Código aberto sob a licença **GNU GPL v3.0**. Você pode usar, estudar, modificar e distribuir o código, desde que versões modificadas continuem abertas sob a mesma licença e mantenham os créditos. Os apps que você cria com o Criador pertencem a você e podem ter a licença que você quiser. Veja o arquivo [LICENSE](LICENSE).

Quer contribuir? Faça um fork, mexa à vontade e abra um Pull Request. Só o autor envia código para este repositório.
