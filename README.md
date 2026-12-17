# ChatDeck

Uma janela nativa do macOS para organizar múltiplas contas e mensageiros web lado a lado. SwiftUI + WebKit, sem Electron ou dependências externas.

## Requisitos
- macOS 14 Sonoma ou superior (Apple Silicon ou Intel).
- Xcode 15.2 ou superior / Command Line Tools para compilar.

## Executar
```bash
swift test
bash scripts/build-app.sh
open dist/ChatDeck.app
```
O primeiro comando executa os testes; o segundo compila e empacota o aplicativo com assinatura ad hoc; o terceiro abre o app. [Swift Package Manager](https://www.swift.org/documentation/package-manager/) · [Apple: Xcode Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/)

A pipeline macOS também produz um ZIP do aplicativo. O build local não é notarizado.

## Usar
- Clique no **+** no canto superior direito (ou ⌘T) para adicionar um painel de Google Chat.
- Use o endereço abaixo do nome para editar nome e URL.
- Arraste os separadores para ajustar a largura. Em uma janela estreita, deslize horizontalmente.
- Cada painel tem seu próprio perfil persistente WebKit, identificado por UUID; logins e cookies não são compartilhados.
- O app salva automaticamente a URL, o nome, o zoom e proporções dos painéis no UserDefaults.
- O menu de cada painel permite ajustar o zoom, recarregar, abrir no navegador e fechar.
- O contador do Dock soma os números explícitos de não lidos encontrados nos painéis abertos.

## Limitações e validação real
O login do Google em navegadores incorporados pode ser bloqueado por suas políticas. O app não falsifica agentes de usuário nem importa cookies do navegador. Abrir no navegador é uma alternativa para acessar o Chat, mas não autentica automaticamente a WebView. Antes de usar em produção, valide as três contas Google (incluindo SSO corporativo, caso exista). [Política de OAuth do Google](https://developers.google.com/identity/protocols/oauth2/native-app#disallowed_useragent).

O modo compacto usa zoom WebKit (85% inicialmente) e o layout responsivo do próprio site, sem forçar uma interface mobile nem esconder controles. A aparência depende do Google Chat.

O contador é experimental, baseado em prefixos numéricos no título e rótulos explícitos de não lidos em chat.google.com; não usa uma API oficial de contagem. Pode exibir zero se o serviço não expuser o número, ou divergir do contador de mensagens. Funciona enquanto o app e os painéis estão carregados. Não implementa push nativo em segundo plano.

### Checklist de validação no Mac
1. Abrir o app, criar três painéis e autenticar cada conta; confirmar que nenhuma sessão interfere nas outras.
2. Reiniciar o aplicativo e confirmar restauração dos três perfis, URLs e layout.
3. Enviar mensagens de teste para cada conta; verificar se os contadores aumentam e diminuem ao abrir as conversas.
4. Redimensionar a janela e os painéis, verificar o modo compacto e testar a opção de fechar painel.
5. Verificar login SSO/pop-ups e links externos, quando aplicável.

Os dados de sites ficam no WebKit local. Fechar um painel remove sua configuração e apaga o perfil WebKit correspondente (login, cookies e cache). Nenhuma telemetria é enviada pelo ChatDeck.

Os painéis carregam apenas HTTPS: endereços `http://` digitados ou salvos são convertidos para `https://`, e links HTTP dentro da página são abertos no navegador padrão em vez de no perfil autenticado.
