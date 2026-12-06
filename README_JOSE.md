# José — assistente da família

Fork do AI-LHHT com avatar pixel do José e tela de chamada em português.

## Servidor

```text
WebSocket: ws://100.70.114.100:8000/xiaozhi/v1/
OTA:       http://100.70.114.100:8010/xiaozhi/ota/
```

## Perfis criados na primeira instalação

| Perfil | Device ID |
|---|---|
| Raniery | 70:12:41:5b:c5:1c |
| Marina | 70:12:41:5b:c5:1d |
| Bernardo | 70:12:41:5b:c5:1e |
| Luísa | 70:12:41:5b:c5:1f |

Token: `test-token` (o servidor está com autenticação desativada).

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
