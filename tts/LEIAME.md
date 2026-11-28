# Voz neural (Piper)

Para instalar: `tools/baixar_voz.sh` (Linux/macOS) ou `tools/baixar_voz.ps1` (Windows); baixam das fontes
oficiais e conferem os checksums.
Os arquivos baixados não são versionados no Git.

Síntese de fala offline usada pelo app (`scripts/speech.gd`). Nada é enviado para a internet.

- `piper/` — [Piper](https://github.com/rhasspy/piper) 2023.11.14-2 para o sistema em uso (licença MIT),
  com ONNX Runtime (MIT) e eSpeak-NG (GPL-3.0, usado como processo separado para converter texto em fonemas).
- `voices/pt_BR-faber-medium.onnx` — voz brasileira "faber" (qualidade média) de
  [rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices); dataset CC0 (ver `MODEL_CARD`).

O `.gdignore` impede o editor do Godot de importar estes arquivos.

Num jogo exportado, copie esta pasta `tts/` para o lado do executável.
Se o Piper não estiver disponível, o app usa a voz do sistema.
