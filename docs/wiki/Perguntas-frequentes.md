# Perguntas frequentes

### O Criador precisa de internet?
Não. Criar telas, programar com blocos e gerar o APK funciona offline. A internet só é usada pela IA, pela tela "Equipe e novidades" e para baixar bibliotecas extras.

### A IA é paga?
O Criador é gratuito. A IA usa a **sua própria chave** do provedor que você escolher, e cada provedor tem os próprios preços e planos grátis. Com o Ollama ou o LM Studio você roda um modelo no seu PC sem custo.

### Minha chave de API fica segura?
Ela fica guardada no armazenamento seguro do aparelho e só é enviada ao provedor que você escolheu.

### O APK que eu gero é assinado pelo Flutter?
Não. O Flutter só é usado para construir o próprio Criador. Os apps que você cria são assinados **pelo Criador, no celular**, com a sua chave (Menu → Configurações → Chave de assinatura).

### Por que o Android pede para desinstalar antes de atualizar?
Porque a assinatura mudou. Para os seus apps, use sempre a mesma chave (faça backup em `.p12`) e aumente a versão. Para o próprio Criador, as versões oficiais usam uma chave fixa e instalam por cima. Só versões muito antigas pedem para desinstalar uma vez.

### Dá para gerar APK no emulador do PC?
O compilador (aapt2) só existe para ARM. Num emulador x86 o app abre, mas o build não funciona. Use um celular de verdade.

### O build deu erro. E agora?
A tela de build mostra o erro com o arquivo e a linha. Confira o bloco ou a propriedade citada, ou toque em **Pedir à IA para corrigir**. Erros comuns: id repetido, variável sem nome e bloco de valor vazio.

### Meu projeto do Sketchware não importou tudo.
Veja o **diagnóstico** antes de importar, que mostra os blocos e widgets ainda não suportados. Alguns recursos do Sketchware Pro (Firebase, Fragments, Drawer, bibliotecas locais e parte dos blocos extras) ainda estão em desenvolvimento.

### Os apps que eu crio são meus?
Sim. Os apps criados pertencem a quem os cria e podem ter a licença que você quiser.

### Posso usar o código do Criador?
Sim, sob a **GPL-3.0**: você pode usar, estudar, modificar e distribuir, desde que versões modificadas continuem abertas sob a mesma licença e mantenham os créditos. Veja o [LICENSE](https://github.com/MorteSkechware/Criador-de-App-Ai/blob/main/LICENSE).

### Como contribuir?
Faça um **fork**, faça suas mudanças e abra um **Pull Request**. Só o autor envia código direto ao repositório, mas todas as sugestões são bem-vindas. Antes, rode `flutter analyze` e `flutter test`.

### Onde reporto um problema?
Abra uma **Issue** no repositório e diga o modelo do celular, a versão do Android, o que fez e o que apareceu (um print ajuda muito).

---
[← Guia de uso](Guia-de-uso) · [Início](Home)
