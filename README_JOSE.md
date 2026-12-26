# José — assistente da família

Fork do AI-LHHT com avatar pixel do José e tela de chamada em português.

## Servidor

```text
WebSocket: ws://100.70.114.100:8000/xiaozhi/v1/
OTA:       http://100.70.114.100:8010/xiaozhi/ota/
Arquivo:   http://100.70.114.100:8010/jose/conversations/archive
```

## Perfis criados na primeira instalação

| Perfil | Device ID |
|---|---|
| Raniery | 70:12:41:5b:c5:1c |
| Marina | 70:12:41:5b:c5:1d |
| Bernardo | 70:12:41:5b:c5:1e |
| Luísa | 70:12:41:5b:c5:1f |

Token: `test-token` (o servidor está com autenticação desativada).

## Conversas diárias e memória

- Cada perfil tem **uma conversa por dia** (`Conversation.dayKey`, `YYYY-MM-DD`).
- Na virada do dia (timer de meia-noite, retomada do app ou abertura de uma conversa antiga), o app:
  1. separa as mensagens de dias anteriores por data e enfileira cada dia para o servidor;
  2. remove a conversa antiga do aparelho (inclusive mensagens salvas e imagens);
  3. cria uma conversa nova e vazia para o dia.
- A fila de envio fica em `pending_conversation_archives` (SharedPreferences) e tenta novamente quando houver rede.
- No servidor, `POST /jose/conversations/archive` grava `data/conversation_archive/<device>/<dia>__<conversa>.json` e atualiza a memória `family_memory` do perfil com o que a pessoa disse.
- O servidor mantém **uma única conexão WebSocket ativa por device-id**; conexão nova encerra a anterior.

## IA e voz (configurados no servidor)

- **ASR**: Groq `whisper-large-v3-turbo` (pt, com prompt dos nomes da família).
- **LLM**: `FamilyLLM` com Groq `openai/gpt-oss-120b` e fallback Groq `qwen/qwen3.8-27b`.
- **TTS**: `EdgeTTS` (Microsoft) com voz masculina `pt-BR-AntonioNeural`.
- Alternativas locais não selecionadas: `KokoroTTS` (`pm_alex`/`pm_santa`/`pf_dora`) e `VoskASR`.

O app não contém modelo de IA: grava PCM, codifica em Opus, envia pelo WebSocket e toca o Opus recebido.

## Avatar

O José é desenhado em Flutter com `CustomPainter` pixel art. Estados:

- idle
- listening
- thinking
- speaking
- disconnected

## Build

O workflow `.github/workflows/android-jose.yml` gera o APK debug no GitHub Actions.

## Limitações atuais

- Tradução completa do app ainda em andamento; a tela de chamada já está em português.
- A agenda completa de futebol depende de uma API com chave; o próximo jogo já funciona.
- Para instalar um APK debug, o Android precisa permitir instalação de fontes desconhecidas.
