# Instalação

## Requisitos

- Celular Android **8.0 (API 26) ou mais novo**.
- Processador **ARM** (praticamente todos os celulares). Emuladores x86 de PC abrem o app, mas não geram APK.
- Uns 300 MB livres para o app e os arquivos de compilação.

## Baixar e instalar

1. No celular, baixe o **[APK mais recente](https://github.com/MorteSkechware/Criador-de-App-Ai/releases/latest/download/CriadorDeAppsIA.apk)**.
2. Abra o arquivo baixado. Se o Android pedir, permita **"Instalar apps desconhecidos"** para o navegador ou o gerenciador de arquivos.
3. Toque em **Instalar** e abra o **Criador de Apps IA**.

> O APK é gerado automaticamente pelo GitHub Actions a cada atualização do código. Também dá para baixar pela aba **Actions → (execução) → Artifacts**.

## Atualizar

Baixe o APK novo pelo mesmo link e instale **por cima**. Os projetos continuam salvos, porque todas as versões são assinadas com a mesma chave.

> Versões muito antigas (antes da assinatura fixa) podem pedir para desinstalar uma única vez. Antes disso, **exporte seus projetos** (menu do projeto → Exportar/compartilhar).

## Permissões

| Permissão | Para quê |
|---|---|
| Instalar apps | Instalar os APKs que você gera. |
| Acesso a todos os arquivos (opcional) | Achar sozinho as pastas `.sketchware` e os backups `.swb`. Sem ela, você escolhe o arquivo manualmente. |
| Internet (opcional) | Apenas para a IA, a tela "Equipe e novidades" e o download de bibliotecas. Criar e gerar APK funciona offline. |

## Compilar a partir do código

Requisitos: Flutter (canal stable, Dart 3.14+), Android SDK e JDK 17.

```bash
git clone https://github.com/MorteSkechware/Criador-de-App-Ai.git
cd Criador-de-App-Ai
flutter pub get
flutter test
flutter build apk --release
```

O APK sai em `build/app/outputs/flutter-apk/app-release.apk`. Fora do repositório oficial, o build usa a chave de debug, e por isso esse APK não instala por cima do oficial.

### Pelo GitHub (fork)

Faça um fork, e o workflow `.github/workflows/build-apk.yml` roda os testes e gera o APK a cada push. Em forks ele usa a chave de debug automaticamente.

---
[← Início](Home) · [Guia de uso →](Guia-de-uso)
