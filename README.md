# ChatDeck

Uma janela nativa do macOS para organizar mensageiros web lado a lado. SwiftUI + WebKit, sem Electron ou dependências externas.

## Estado atual — segurança e Google Chat

A partir da versão 0.2, a navegação para accounts.google.com é bloqueada dentro do aplicativo. O login é aberto no navegador externo **somente por ação do usuário**. Nenhuma senha do Google deve ser digitada no ChatDeck. O Google proíbe autorização OAuth em agentes incorporados. O login externo **não** transfere cookies para o WebKit e não autentica o painel. Portanto, o uso de três contas Google Chat ainda não está disponível para novas sessões; uma futura integração precisa da API oficial do Google Chat com OAuth de desktop no navegador, consentimento e permissões do Workspace quando aplicável.

Não se utiliza falsificação do user-agent, importação de cookies, OAuth dentro do WebKit ou exceções de TLS. [Política OAuth do Google](https://developers.google.com/identity/protocols/oauth2/policies#use-secure-browsers).

## Compilar no próprio Mac

Requisitos: macOS 14+ e Xcode 15.2+ / Command Line Tools. Inspecione o código do seu repositório antes de compilar. Não utilize o ZIP da versão 0.1.0 para autenticar contas.

```bash
git clone https://github.com/josericardodainese/chat-deck.git
cd chat-deck
swift test
bash scripts/build-app.sh
open dist/ChatDeck.app
```

O clone baixa o código; os testes verificam a lógica; o script compila e empacota localmente; open abre o resultado. O build padrão usa assinatura ad hoc, não notarização. A CI verifica testes/compilação mas não distribui binários sem notarização. [Swift Package Manager](https://www.swift.org/documentation/package-manager/) · [Apple: Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/).

### Notarização opcional para distribuição

Com uma identidade válida Developer ID Application da sua própria conta Apple Developer e um perfil notarytool já configurado no Keychain, execute o script com as variáveis locais CHATDECK_SIGN_IDENTITY (nome da identidade) e CHATDECK_NOTARY_PROFILE (nome do perfil). Ele aplica assinatura com Hardened Runtime e timestamp, verifica a assinatura, envia ao notarytool, aguarda, anexa e valida o ticket e verifica o Gatekeeper. Nunca coloque certificados, senhas, chaves privadas ou tokens no repositório. Sem esses requisitos não há notarização; compilar localmente não equivale a notarizar. [Apple: notarização](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## Segurança
- Apenas URLs HTTPS, sem credenciais embutidas na URL; HTTP, redirecionamentos inseguros e protocolos externos não autorizados são bloqueados.
- ATS padrão sem exceções de segurança e regra WebKit para bloquear recursos HTTP. Se a regra não carregar, nenhuma página é aberta. Validação de certificados fica a cargo do WebKit/macOS, sem exceções.
- Cada painel utiliza um perfil persistente exclusivo do WebKit. Ao fechar um painel, o app interrompe a WebView e exclui o perfil WebKit completo, incluindo cookies, armazenamento e cache. Perfis abandonados por versões anteriores ou interrupções são reconciliados no próximo início; falhas de remoção são sinalizadas e podem ser repetidas. Isso não revoga sessões do servidor nem apaga sessões do navegador externo.
- Não há telemetria, captura de senha nem importação de cookies do navegador. O contador lê apenas números explícitos de não lidos quando disponíveis.

## Usar
- Clique no **+** (ou ⌘T) para adicionar um painel.
- Clique no endereço abaixo do nome para editar nome e URL.
- Arraste os separadores para ajustar a largura.
- URLs seguras, nomes, zoom e proporções persistem localmente; o modo compacto usa zoom inicial de 85%.
- No menu do painel, **Fechar painel e limpar sessão** remove seus dados locais. Fechar o último painel cria um painel vazio de sessão.
- O contador do Dock é experimental, não usa uma API oficial, e não implementa push em segundo plano.

## Validação no Mac
1. Confirme que HTTP digitado e redirecionamentos para HTTP são rejeitados.
2. Abra Google Chat e confirme que a tela de autenticação incorporada não aparece; o botão deve abrir o navegador padrão.
3. Teste sessões com um site HTTPS de teste, sem credenciais sensíveis. Confirme que os perfis não interferem.
4. Feche um painel, reabra um novo e confirme que a sessão antiga não reaparece. Confirme a ausência de aviso de erro na limpeza; repita após reiniciar.
5. Verifique persistência de layout e zoom. O suporte de Google Chat autenticado e a contagem real aguardam a integração oficial.
