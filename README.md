# ChatDeck

Uma janela nativa do macOS para organizar mensageiros web lado a lado. SwiftUI + WebKit, sem Electron ou dependências externas.

## Google Chat nativo (0.3 — implementação inicial)

Cada painel de Google Chat usa a API oficial com sua própria autorização OAuth. A tela de senha e consentimento abre apenas no navegador padrão. O callback OAuth usa HTTP exclusivamente no loopback 127.0.0.1 em porta temporária, conforme o fluxo desktop do Google; as APIs externas usam HTTPS. PKCE S256, state aleatório, timeout, validação do caminho e bloqueio de redirecionamentos das chamadas com token. Os tokens e o cliente OAuth ficam no Keychain local; não são escritos no UserDefaults, repositório ou logs. Nenhum token é compartilhado com uma WebView. Os demais sites continuam em WebKit com HTTPS.

### Configurar um projeto OAuth (uma vez, na sua conta Google Cloud)

1. Crie ou selecione um projeto no [Google Cloud Console](https://console.cloud.google.com/).
2. Ative a [Google Chat API](https://console.cloud.google.com/apis/library/chat.googleapis.com) e configure a aplicação Chat nas configurações da API (nome, ícone e descrição). A documentação de autenticação exige conta Google Workspace Business ou Enterprise com acesso ao Chat; contas pessoais não estão validadas.
3. Configure a tela de consentimento OAuth, público e usuários de teste. Para contas de organizações diferentes, a política de cada Workspace pode exigir aprovação do administrador. O escopo chat.messages.readonly é restrito; distribuição pública pode exigir verificação e auditoria do Google. Em modo de teste externo, tokens de atualização podem expirar após sete dias.
4. Crie uma credencial OAuth tipo **Desktop app / Aplicativo para computador** em [Credenciais](https://console.cloud.google.com/apis/credentials). Baixe o JSON do cliente instalado. Não compartilhe o JSON nem commite no GitHub.
5. No ChatDeck compilado localmente, importe o JSON e clique em **Conectar conta Google**. Escolha uma conta no navegador. Adicione painéis e repita para as demais contas. O mesmo cliente OAuth é armazenado localmente e pode ser usado por painéis novos.

Escopos solicitados: openid/email (identificar a conta), chat.spaces.readonly (listar), chat.messages.readonly (ler), chat.messages.create (enviar texto), chat.users.readstate (consultar/marcar leitura). Não solicita acesso ao Gmail, Drive ou senha.

### Limitações desta primeira integração

Lista espaços existentes, lê as 50 mensagens recentes da conversa selecionada, envia texto e permite marcar mensagens carregadas como lidas. A API pode omitir nomes de DMs/remetentes; nesses casos o painel mostra um identificador. Threads, anexos, busca, criação de novas conversas e histórico completo ainda não estão implementados. A cada 30 segundos atualiza conversas, mensagens abertas e estado de leitura de até 30 conversas recentes; o badge soma conversas com atividade posterior à leitura (não mensagens individuais, não é push e pode divergir do Google Chat). Quando a consulta é incompleta, a interface sinaliza contagem parcial. Desconectar/fechar remove tokens locais; não revoga a autorização no Google nem a sessão externa. Se a exclusão falhar, a interface sinaliza e tenta novamente na próxima ativação ou início. Para revogar concessões, use a página de segurança da própria conta Google.

[OAuth desktop](https://developers.google.com/identity/protocols/oauth2/native-app) · [Escopos da API](https://developers.google.com/workspace/chat/authenticate-authorize) · [Política OAuth](https://developers.google.com/identity/protocols/oauth2/policies#use-secure-browsers).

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
2. Abra um painel Google Chat, importe seu cliente desktop e confirme que a autorização abre somente no navegador padrão.
3. Teste sessões com um site HTTPS de teste, sem credenciais sensíveis. Confirme que os perfis não interferem.
4. Feche um painel, reabra um novo e confirme que a sessão antiga não reaparece. Confirme a ausência de aviso de erro na limpeza; repita após reiniciar.
5. Verifique persistência de layout, conecte três contas de teste autorizadas, valide leitura, envio de texto, contagem aproximada no Dock e logout. Não use contas corporativas sem aprovação. A integração real depende da configuração OAuth e ainda precisa ser testada.
