# Wiki do Criador de Apps IA

Estas são as páginas da [Wiki do GitHub](https://github.com/MorteSkechware/Criador-de-App-Ai/wiki), guardadas aqui para ficarem versionadas junto com o código.

- [Início](Home.md)
- [Instalação](Instalacao.md)
- [Guia de uso](Guia-de-uso.md)
- [Perguntas frequentes](Perguntas-frequentes.md)

`_Sidebar.md` e `_Footer.md` são o menu lateral e o rodapé da Wiki.

## Publicar na Wiki do GitHub

Para publicar, ative a Wiki em **Settings → Features → Wikis** (repositório público) e crie a primeira página pelo site. Depois rode:

```bash
git clone https://github.com/MorteSkechware/Criador-de-App-Ai.wiki.git
cp docs/wiki/{Home,Instalacao,Guia-de-uso,Perguntas-frequentes,_Sidebar,_Footer}.md Criador-de-App-Ai.wiki/
cd Criador-de-App-Ai.wiki && git add -A && git commit -m "Atualiza a Wiki" && git push
```
