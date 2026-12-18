# ChatDeck 0.4

Gerenciador nativo de janelas do Google Chrome para organizar contas de trabalho lado a lado no macOS. Não é um navegador embutido e não é um cliente da API do Google Chat.

## Segurança e funcionamento

- Usa o Google Chrome estável já instalado no Mac, com verificação da assinatura Apple/Google (bundle com.google.Chrome, Team ID EQHXZ8M8AV).
- Cada painel inicia uma instância Chrome com diretório de dados exclusivo, em modo app (`--app`): janela sem barra de endereço nem abas. Se a página sair do domínio inicial, o próprio Chrome mostra a origem no topo da janela. As proteções normais do Chrome permanecem ativas; `--no-first-run` só pula a tela de boas-vindas/login do Chrome. Não habilita depuração remota, não desabilita sandbox/TLS, não modifica políticas corporativas, não importa cookies, não captura senhas e não solicita OAuth.
- Use os perfis **somente se o administrador da organização permitir**. Se a organização exigir uma instância/perfil previamente gerenciado, utilize o navegador aprovado em vez desta instância independente.
- Endereços de lançamento são validados: somente HTTPS, sem usuário/senha na URL. O Chrome controla os redirecionamentos e as páginas visitadas posteriormente; o ChatDeck não intercepta navegação. Configure "Sempre usar conexões seguras" no Chrome conforme as políticas da empresa. Isso alerta sobre HTTP, não substitui uma política empresarial que impeça exceções.
- Os perfis ficam em ~/Library/ChatDeck/BrowserProfiles/<UUID>. O diretório está fora de Application Support para manter o cache derivado junto do perfil conforme a documentação Chromium. O ChatDeck não lê cookies, históricos, armazenamento ou conteúdo das páginas. Chrome pode armazenar dados conforme suas próprias políticas e sincronização; não habilite sincronização desnecessária.
- **Fechar e excluir perfil** remove o painel, encerra graciosamente apenas o processo Chrome cuja identidade (PID, data de início e lock de perfil) foi confirmada, espera o encerramento e exclui o diretório. Nunca força o encerramento de um processo desconhecido. Se o Chrome estiver usando o perfil, a limpeza fica pendente e é repetida quando possível. Não revoga sessão remota nem elimina dados sincronizados ou baixados fora do perfil.
- Em uma atualização, remove os tokens OAuth e perfis WebKit do ChatDeck das versões antigas. A API Google Chat não é usada. Você não precisa criar projeto, OAuth, faturamento ou dar permissões à API. Se chegou a conceder acesso no Google, revogue-o na página da sua conta Google.
- A acessibilidade macOS é opcional e serve somente para obter as janelas das instâncias verificadas, ler o título e ajustar posição/tamanho. Sem ela, as janelas continuam funcionando manualmente. O macOS concede acesso amplo de Acessibilidade; habilite somente após revisar o código.
- O contador do Dock é experimental: soma números explícitos nos títulos das janelas de Google Chat (`chat.google.com`) e Gmail (`mail.google.com`) lançadas, quando existem. Formatos reconhecidos: no Chat, `(3) …` e `Chat (3) - …`; no Gmail, somente a lista `Inbox (3) - email - Gmail` / `Caixa de entrada (3) - email - Gmail` (títulos de mensagens abertas, que começam pelo assunto, são ignorados). Em painéis do Gmail o número é o que o Gmail mostra no título (e-mails da caixa de entrada). Requer a permissão de Acessibilidade. Não há leitura de mensagens, DOM, comunicação com a API ou extensão. Se o Google não expuser contagem no título, o badge poderá ficar vazio.
- Cada janela Chrome é real, não um componente dentro de uma janela única. Com Acessibilidade, o ChatDeck encaixa as janelas lado a lado sempre que um painel é aberto. A URL de lançamento e o nome persistem, mas não coletamos automaticamente o endereço atual das páginas. O Chrome controla zoom, histórico e restauração de sessão.

## Compilar localmente

Requisitos: macOS 14+, Xcode 15.2+ ou Command Line Tools e Google Chrome estável instalado.

Não use os ZIPs antigos para autenticar. Inspecione o código e compile no seu Mac:

```bash
git clone https://github.com/josericardodainese/chat-deck.git
cd chat-deck
swift test
bash scripts/build-app.sh
open dist/ChatDeck.app
```

O clone baixa o código do seu repositório, os testes verificam o núcleo, o script compila e empacota o app e open abre o resultado. A CI compila e testa, mas não distribui executáveis não notarizados.

Se você já clonou, atualize a branch antes de compilar. O build local usa assinatura ad hoc por padrão; isso **não é notarização**. Para distribuir com notarização, configure localmente sua identidade Developer ID Application e perfil notarytool no Keychain, indicando CHATDECK_SIGN_IDENTITY e CHATDECK_NOTARY_PROFILE ao script. Não compartilhe credenciais ou chaves.

## Como usar

1. Abra o ChatDeck compilado localmente e clique em + para criar os painéis.
2. Use o menu de cada painel para definir nome e URL HTTPS.
3. Clique em Abrir todos; autentique-se nas janelas originais do Chrome como faria normalmente, respeitando políticas da empresa.
4. Opcionalmente permita Acessibilidade e clique em Organizar janelas. O layout automático é horizontal. O Chrome gerencia zoom.
5. Para remover um painel, escolha Fechar e excluir perfil; se a limpeza estiver pendente, encerre a instância correspondente e clique em Tentar limpar. Fechar apenas a janela Chrome não apaga o perfil.

## Validação necessária no Mac

- Testar Chrome instalado e assinatura verificada.
- Validar três instâncias independentes e autenticação autorizada.
- Testar endereços HTTP rejeitados, organização/limites de janela e restauração após reiniciar.
- Confirmar exclusão de cada perfil e cache, incluindo cenário de processo ativo e interrupção da limpeza.
- Validar título do Google Chat e contagem de notificações; não assumir precisão sem teste.
- Verificar remoção de dados de versões antigas, com eventual aviso do Keychain.

## Referências oficiais

- [Isolamento de perfis e cache Chromium](https://chromium.googlesource.com/chromium/src/+/HEAD/docs/user_data_dir.md)
- [Segurança do Chrome e conexões HTTPS](https://support.google.com/chrome/answer/10468685?hl=pt-BR)
- [Acessibilidade macOS](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions)
- [Apple: notarização](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
- [Swift Package Manager](https://www.swift.org/documentation/package-manager/)
