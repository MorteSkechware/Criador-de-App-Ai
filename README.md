# Criador de Apps IA Prime

[![Build APK](https://github.com/MorteSkechware/Criador-de-App-Ai/actions/workflows/build-apk.yml/badge.svg)](https://github.com/MorteSkechware/Criador-de-App-Ai/actions/workflows/build-apk.yml)
[![Licença: GPL v3](https://img.shields.io/badge/licen%C3%A7a-GPL%20v3-blue.svg)](LICENSE)
![Flutter](https://img.shields.io/badge/Flutter-stable-02569B?logo=flutter)
![Android](https://img.shields.io/badge/Android-app-3DDC84?logo=android&logoColor=white)

**Crie apps Android de verdade direto no celular**, montando as telas com arrastar e soltar e programando com blocos de encaixar, no estilo do Sketchware Pro. O app gera o código Java e XML, compila e assina o APK no próprio aparelho, e ainda tem uma IA que ajuda a criar e corrigir o seu app.

**[⬇️ Baixar o APK mais recente](https://github.com/MorteSkechware/Criador-de-App-Ai/releases/latest/download/CriadorDeAppsIA.apk)**

## Fotos

| Início | Editor de telas | Blocos |
|:---:|:---:|:---:|
| <img src="docs/screenshots/inicio.png" width="240" alt="Tela inicial com os projetos"> | <img src="docs/screenshots/editor-tela.png" width="240" alt="Editor visual de telas"> | <img src="docs/screenshots/blocos.png" width="240" alt="Área de blocos livre"> |
| **Projeto** | **Criar com IA** | |
| <img src="docs/screenshots/projeto.png" width="240" alt="Tela do projeto com recursos"> | <img src="docs/screenshots/criar-com-ia.png" width="240" alt="Criar um app descrevendo com IA"> | <img src="docs/screenshots/menu.png" width="240" alt="Menu lateral"> |

## O que ele faz

- **Editor visual de telas:** arraste widgets (TextView, Button, EditText, ImageView, ListView, RecyclerView, ViewPager, CardView, include e muito mais) para um celular desenhado na tela e ajuste as propriedades.
- **Blocos de lógica como no Sketchware Pro:** área livre, onde você segura uma peça e arrasta ela com as de baixo, o encaixe é por proximidade, e as peças podem ficar soltas. Tem lixeira, desfazer e refazer, e blocos personalizados ("Meus blocos").
- **Código de verdade:** gera um projeto Android em Java e XML, com o código visível para quem quer aprender.
- **APK no aparelho:** aapt2 → ECJ (Java) → D8 (dex) → apksig (assinatura), tudo offline no celular.
- **Compatível com o Sketchware / Sketchware Pro:** importa `.swb` e as pastas do app, com um diagnóstico do que vai funcionar antes de importar, e exporta de volta para o Sketchware.
- **IA monta o app inteiro:** a tela principal, as telas que os botões abrem e os blocos de cada uma (eventos e navegação por Intent).
- **Gerenciador de bibliotecas (como o Library Manager do Pro):** AppCompat, Material 3, Firebase (Auth e Realtime Database), AdMob e Google Maps num lugar só. Cada tela pode ter StatusBar, Toolbar, Drawer e FAB, com a prévia animada igual à do Pro.
- **Paleta completa do Pro:** CardView, CollapsingToolbar, Lottie, PatternLock, WaveSideBar, CodeView, OTP, AdView, MapView, CircleImageView, RadioGroup e mais. Seletor de cor de tela inteira (grupos, colors.xml, Nova cor) e coleção de blocos, como no Pro.
- **Ferramentas extras:** Oficina de APK (manifesto, DEX, assinaturas e reassinar), Analisar pacote (ZIP/APK), Dividir e juntar arquivos e Laboratório de API (testar APIs e gerar servidor Node.js).
- **Exportar blocos:** os blocos que você ou a IA criam em "Meus blocos" vão direto para a pasta do Sketchware Pro (`.sketchware/resources/block/My Block`) ou viram um arquivo `.json` para compartilhar.
- **Assistente de IA:** funciona com Claude, ChatGPT, Gemini, DeepSeek, Groq, OpenRouter ou Ollama/LM Studio, usando a sua própria chave. Ele cria apps a partir de uma descrição, corrige erros e monta blocos. Nada é aplicado sem você revisar.
- **Recursos do projeto:** fontes, assets, imagens, sons, classes Java extras, permissões e AndroidManifest.
- Modelos prontos e testes automáticos.

## Assinatura dos APKs

São duas assinaturas diferentes:

- **Apps que você cria no Criador:** quem assina é o próprio Criador, no celular, com uma chave só sua criada no aparelho (apksig). O Flutter não participa disso.
- **O APK do Criador:** é feito pelo Flutter no GitHub Actions e, desde 21/12/2026, sai assinado com uma chave fixa guardada nos segredos do repositório (`CRIADOR_KEYSTORE_BASE64` e `CRIADOR_KEY_PASSWORD`). Por isso as versões novas instalam por cima. Quem tinha uma versão anterior precisa desinstalar uma única vez. Em forks, sem esses segredos, a build usa a chave de debug.

### Como testar a assinatura no Criador

1. **Veja a chave:** menu (☰) → **Criar chave de assinatura**. Lá aparecem o dono, a validade e o SHA-256 do certificado. Se ainda não houver chave, ela é criada no primeiro APK.
2. **Gere e instale:** abra um projeto (ex.: Contador de Água) → **Gerar APK** → instale.
3. **Teste a atualização:** mude um texto, aumente a versão nas configurações do projeto (ex.: 1.0 (1) → 1.1 (2)), gere de novo e instale. O app deve **atualizar por cima**, sem pedir para desinstalar, o que mostra que a assinatura é a mesma.
4. **Faça backup:** na mesma tela, toque em **Fazer backup (.p12)**. Sem essa chave você não consegue atualizar os apps já instalados.

📖 **Documentação completa na [Wiki](docs/wiki/README.md)**: instalação, guia de uso e perguntas frequentes.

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

- **Assinatura do Criador:** o release usa a chave fixa dos segredos do GitHub quando eles existem, e a de debug quando não (`android/app/build.gradle.kts`). A keystore **nunca** vai para o repositório (`key.properties`, `*.jks` e `*.keystore` estão no `.gitignore`).
- **Chave dos apps criados:** a chave que assina os apps gerados (`lvl_key.pk8`) é criada dentro do aparelho e não faz parte do código. Faça backup pela tela de assinatura (exportar `.p12`); sem ela você não consegue atualizar os apps já instalados.
- **HTTP sem HTTPS** fica liberado porque o Ollama/LM Studio roda na rede local, num IP que você escolhe, e o Android não permite liberar uma faixa de IPs.
- **aapt2 só para ARM:** gerar APK num emulador x86 de PC não funciona; use um celular de verdade.

## Licença

© 2026 Daniel (MorteSkechware). Código aberto sob a licença **GNU GPL v3.0**. Você pode usar, estudar, modificar e distribuir o código, desde que versões modificadas continuem abertas sob a mesma licença e mantenham os créditos. Os apps que você cria com o Criador pertencem a você e podem ter a licença que você quiser. Veja o arquivo [LICENSE](LICENSE).

### Créditos

O visual do Criador (abas View / Evento / Componente, categorias de eventos na lateral, componentes, menu do editor, cores, formato dos blocos), a lista de blocos extras, a ordem da paleta e a organização das telas seguem o [Sketchware Pro](https://github.com/Sketchware-Pro/Sketchware-Pro), que também é código aberto sob a GPL v3.0. Obrigado a toda a equipe e aos colaboradores do Sketchware Pro (Hilal Saif, Agus/JCoderz, Hey! Studios, Alucard, Bobur, JBK, Khaled, Pranav, Remaker, Tyron e muitos outros) e ao Sketchware original, da Besome. Os créditos também aparecem no app, em ☰ → Sobre a equipe e em Informações do app → Licenças. O Criador não é um produto oficial do Sketchware nem do Sketchware Pro.

Quer contribuir? Faça um fork, mexa à vontade e abra um Pull Request. Só o autor envia código para este repositório.
