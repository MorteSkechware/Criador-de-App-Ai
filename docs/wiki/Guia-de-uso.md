# Guia de uso

## 1. Criar um projeto

Na tela inicial você tem três caminhos:

- **Novo projeto:** escolha um modelo pronto (lista de tarefas, contador, cadastro, bloco de notas, site, calculadoras...) ou comece em branco.
- **Criar app com IA:** descreva o app (ex.: *"lista de compras com itens salvos"*). A IA monta as telas e os blocos, e você revisa antes de salvar.
- **Restaurar projetos:** importe um projeto do Sketchware (`.swb` ou pasta).

Dentro do projeto você define o **nome, o pacote, a versão, o ícone e as cores**, adiciona telas e gerencia os **recursos**: fontes, assets, imagens, sons, classes Java extras, permissões e AndroidManifest.

## 2. Montar a tela

Abra uma tela e use a aba **Tela**:

1. **Arraste** um widget da paleta da esquerda para o celular.
2. **Toque** num componente para ver as propriedades (texto, cor, tamanho, margem, id...).
3. **Segure** um componente para mover para outro lugar ou para dentro de um layout.

Algumas dicas:
- Use **Linear (H/V)** para organizar em linha ou coluna e **Scroll** quando o conteúdo não couber.
- **Custom View** é um layout extra usado como item de lista (ListView, RecyclerView, ViewPager, Spinner) ou no **include**.
- **Include** reaproveita uma Custom View em várias telas.

## 3. Programar com blocos

Na aba **Eventos**, escolha um evento (ex.: *Ao tocar em botão*, *Ao criar a tela*). Abre-se a área de blocos:

| Ação | Como |
|---|---|
| Adicionar peça | Abra a paleta (botão de peça) e arraste o bloco até onde quer encaixar. |
| Mover | Segure a peça e arraste. Ela leva as de baixo junto. |
| Encaixar | Solte perto de outra peça. A sombra mostra onde vai encaixar. |
| Deixar solta | Solte num espaço vazio. Peças soltas não entram no código. |
| Apagar | Arraste até a lixeira que aparece no lugar da paleta. |
| Editar | Toque na peça. Segure sem mexer para abrir o menu. |
| Desfazer/refazer | Botões no topo. |
| Ver o código | Botão `<>` no topo. |

Variáveis, listas, mapas, SharedPreferences, Intent, timers e outros componentes não visuais ficam na aba **Componentes**. Você também pode criar **Meus blocos** (blocos personalizados).

## 4. Gerar o APK

1. Toque em **Gerar APK**.
2. O Criador gera o código, compila e assina no próprio celular. O primeiro build demora mais.
3. Ao terminar, toque em **Instalar** ou **Compartilhar**.

Se der erro, a tela mostra a mensagem com a linha do problema e a opção **Pedir à IA para corrigir**.

### Assinatura dos seus apps

Os apps que você cria são assinados por uma chave criada no seu aparelho, em **Menu → Configurações → Chave de assinatura**. Lá você vê o SHA-256, faz backup (`.p12`), usa uma chave sua ou cria uma nova.

> Para atualizar um app já instalado, aumente a **versão** do projeto (ex.: 1.0 (1) → 1.1 (2)) e gere de novo. Guarde o backup da chave: sem ela não dá para atualizar por cima.

## 5. Usar a IA

1. Em **Menu → Configurar IA**, escolha o provedor e cole a **sua** chave de API. Para o Ollama ou o LM Studio, informe o IP do PC na rede local.
2. Use **Criar app com IA**, **Gerar blocos com IA** (na área de blocos) ou **Pedir à IA para corrigir** (nos erros de build).
3. Sempre aparece uma prévia, e nada é aplicado sem você confirmar.

## 6. Sketchware / Sketchware Pro

- **Importar:** em **Menu → Projetos do Sketchware**, libere o acesso às pastas ou escolha um `.swb`. Antes de importar aparece um **diagnóstico** com o que funciona e o que precisa de ajuste.
- **Exportar:** no projeto, toque em **Exportar para Sketchware Pro (.swb)**.

## 7. Backup dos projetos

Os projetos ficam só no aparelho. Use **Exportar/compartilhar** (`.json`) para guardar cópias, e **Importar projeto (.json)** para restaurar.

---
[← Instalação](Instalacao) · [Perguntas frequentes →](Perguntas-frequentes)
