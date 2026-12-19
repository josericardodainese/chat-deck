# ChatDeck 0.5

Aplicativo nativo de macOS para organizar várias páginas web lado a lado em **uma única janela**, como painéis embutidos. Foi criado principalmente para Google Chat e Gmail, mas cada painel aceita um endereço HTTPS válido.

## Como funciona

- Cada painel é um `WKWebView` independente embutido no ChatDeck. Não são janelas separadas do Chrome e não há barra de endereço, abas ou controles de navegação visíveis no painel.
- Tecnicamente não é um `<iframe>` HTML. Google e outros sites normalmente bloqueiam incorporação por iframe com `X-Frame-Options`; por isso cada página é carregada diretamente em seu próprio componente WebKit.
- Cada painel usa um armazenamento WebKit persistente e separado por UUID. Cookies e sessões de um painel não são compartilhados com os demais. O painel se identifica com o user agent completo do Safari/WebKit instalado, porque a identificação padrão incompleta do WKWebView é rejeitada pelo Google Chat.
- Somente endereços HTTPS sem usuário/senha são aceitos. Navegação para protocolos personalizados ou HTTP é bloqueada.
- O ChatDeck não usa a API do Google Chat, OAuth, extensões, proxy, depuração remota ou injeção de credenciais. A autenticação acontece na própria página exibida no painel.
- O contador do Dock é experimental. No Gmail ele usa números explícitos expostos no título da página; no Google Chat ele lê apenas os nós numéricos de total de não lidas da barra lateral, porque o Chat não expõe mais esse total no título. O app não lê nomes de conversas, mensagens, cookies ou histórico.
- As larguras dos painéis podem ser ajustadas arrastando as divisórias. Se não houver espaço suficiente, o conjunto rola horizontalmente. Também há um modo de coluna única com abas laterais para monitores menores; os painéis continuam carregados ao trocar de aba. Use `⌘/Ctrl 1…9` para escolher uma aba e `Ctrl+Tab` / `Ctrl+Shift+Tab` para alternar.
- A barra lateral de contas à direita é arrastável e recolhível. Ela mostra o favicon/ícone de cada painel, nome opcional e contador de mensagens não lidas.
- Quando o ChatDeck é minimizado ou perde o foco para outro app, uma mini-barra flutuante mostra os ícones das contas e os contadores de não lidas. Ela pode ser arrastada ou recolhida; clicar em uma conta restaura o ChatDeck nessa conta.
- **Remover janela e apagar sessão** remove o painel e solicita ao WebKit a exclusão do armazenamento local daquele painel. Isso não revoga sessões remotas nem apaga dados sincronizados na conta.

## Limitações importantes

- O motor embutido é WebKit/Safari, não Chrome. Extensões, perfis, sincronização e políticas específicas do Chrome não se aplicam.
- O Google pode restringir login em navegadores embutidos para algumas contas ou organizações. Se isso ocorrer, será necessário usar um navegador aprovado pela organização; uma sessão criada no navegador externo não é transferida automaticamente para o painel.
- Recursos dependentes de pop-ups, certificados cliente, hardware corporativo ou políticas de navegador gerenciado podem não funcionar como no Chrome.

## Compilar localmente

Requisitos: macOS 14+, Xcode 15.2+ ou Command Line Tools.

```bash
git clone https://github.com/josericardodainese/chat-deck.git
cd chat-deck
swift test
bash scripts/build-app.sh
open dist/ChatDeck.app
```

O build local usa assinatura ad hoc por padrão; isso **não é notarização**. Para distribuir com notarização, configure localmente sua identidade Developer ID Application e perfil notarytool no Keychain, indicando `CHATDECK_SIGN_IDENTITY` e `CHATDECK_NOTARY_PROFILE` ao script. Não compartilhe credenciais ou chaves.

## Como usar

1. Abra o ChatDeck compilado localmente.
2. Clique em **+** ou pressione `⌘T` para adicionar janelas/painéis.
3. No menu `⋯` de cada painel, escolha **Nome, ícone e endereço…** e informe a URL HTTPS.
4. Autentique-se dentro do próprio painel, se o provedor e sua organização permitirem login em WebKit embutido.
5. Arraste as divisórias ou ative a coluna única com abas laterais. Use os botões `−`/`+` no topo de cada painel ou os atalhos `Ctrl/⌘ +`, `Ctrl/⌘ -` e `Ctrl/⌘ 0` para ajustar o zoom da coluna sob o mouse. Recarregar, voltar e abrir a página atual no navegador ficam no menu `⋯`, sem ocupar uma barra de navegação.
6. Para remover um painel, use **Remover janela e apagar sessão** no menu `⋯`.

## Validação necessária no Mac

- Validar login real do Google em pelo menos duas sessões independentes.
- Confirmar que os painéis permanecem dentro da janela principal e que nenhuma janela separada é aberta ao adicionar painéis.
- Testar redimensionamento, rolagem horizontal com muitos painéis, zoom, barra lateral, mini-barra flutuante e restauração após reiniciar.
- Confirmar exclusão dos dados locais ao remover um painel.
- Validar o contador de não lidas a partir dos totais da interface do Google Chat e dos títulos do Gmail; não assumir precisão sem teste.
- Testar chamadas, pop-ups e fluxos corporativos específicos antes de usar em produção.

## Referências oficiais

- [WKWebView](https://developer.apple.com/documentation/webkit/wkwebview)
- [WKWebsiteDataStore](https://developer.apple.com/documentation/webkit/wkwebsitedatastore)
- [App Transport Security](https://developer.apple.com/documentation/security/preventing-insecure-network-connections)
- [Apple: notarização](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
- [Swift Package Manager](https://www.swift.org/documentation/package-manager/)
