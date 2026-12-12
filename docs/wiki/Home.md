# Criador de Apps IA

Bem-vindo à Wiki do **Criador de Apps IA**, um app Android para **criar apps Android de verdade direto no celular**. Você monta as telas arrastando widgets, programa com blocos de encaixar no estilo do Sketchware Pro e gera o APK no próprio aparelho. Uma IA opcional ajuda a criar e corrigir o app.

<p align="center">
  <img src="https://raw.githubusercontent.com/MorteSkechware/Criador-de-App-Ai/main/docs/screenshots/inicio.png" width="200" alt="Início">
  <img src="https://raw.githubusercontent.com/MorteSkechware/Criador-de-App-Ai/main/docs/screenshots/editor-tela.png" width="200" alt="Editor de telas">
  <img src="https://raw.githubusercontent.com/MorteSkechware/Criador-de-App-Ai/main/docs/screenshots/blocos.png" width="200" alt="Blocos">
</p>

## Visão geral

| Parte | O que faz |
|---|---|
| **Editor de telas** | Você arrasta widgets (TextView, Button, EditText, ImageView, ListView, RecyclerView, ViewPager, CardView, include...) para um celular desenhado na tela e ajusta as propriedades. |
| **Blocos** | A lógica é montada com peças de encaixar, numa área livre: segurar e arrastar leva a peça junto com as de baixo, o encaixe é por proximidade e as peças podem ficar soltas. Tem lixeira, desfazer e refazer. |
| **Código** | Tudo vira um projeto Android em Java e XML, e você pode ver o código gerado. |
| **Compilador no aparelho** | aapt2 → ECJ (Java) → D8 (dex) → apksig (assinatura), tudo offline. |
| **Sketchware / Sketchware Pro** | Importa `.swb` e as pastas do app, com um diagnóstico do que vai funcionar antes de importar, e exporta de volta para `.swb`. |
| **IA (opcional)** | Claude, ChatGPT, Gemini, DeepSeek, Groq, OpenRouter ou Ollama/LM Studio, com a sua própria chave. Ela cria apps a partir de uma descrição, corrige erros e monta blocos, e nada é aplicado sem você revisar. |

## Páginas

- **[Instalação](Instalacao):** baixar o APK, instalar e atualizar, e compilar a partir do código.
- **[Guia de uso](Guia-de-uso):** do primeiro projeto até o APK, passando por blocos, IA e Sketchware.
- **[Perguntas frequentes](Perguntas-frequentes):** assinatura, erros comuns, internet e licença.

## Links

- [Baixar o APK mais recente](https://github.com/MorteSkechware/Criador-de-App-Ai/releases/latest/download/CriadorDeAppsIA.apk)
- [Código-fonte](https://github.com/MorteSkechware/Criador-de-App-Ai)
- [Licença GPL-3.0](https://github.com/MorteSkechware/Criador-de-App-Ai/blob/main/LICENSE)
