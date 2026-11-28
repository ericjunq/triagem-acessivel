#!/usr/bin/env bash
# Baixa a voz neural (Piper + voz pt_BR-faber-medium) para a pasta tts/, conferindo os checksums.
# Opcional: sem ela, o app usa a voz do sistema (no Linux, a do eSpeak, que soa robótica).
# Linux (x86_64 / arm64) e macOS (Intel / Apple Silicon). No Windows, use tools/baixar_voz.ps1.
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE="https://github.com/rhasspy/piper/releases/download/2023.11.14-2"
VOICE_BASE="https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/pt/pt_BR/faber/medium"
VOICE_SHA256="858555e3a064209c57088fe6bd70c4c3dc54d03eaa00c45d5ecaf43a33f95aa7"
CONFIG_SHA256="7e694de195ae3fc36dd732c445eb04fb49b649854893cb5506b978f0d50a1d6f"

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)          PACKAGE="piper_linux_x86_64.tar.gz"; PACKAGE_SHA256="a50cb45f355b7af1f6d758c1b360717877ba0a398cc8cbe6d2a7a3a26e225992" ;;
  Linux-aarch64)         PACKAGE="piper_linux_aarch64.tar.gz"; PACKAGE_SHA256="fea0fd2d87c54dbc7078d0f878289f404bd4d6eea6e7444a77835d1537ab88eb" ;;
  Darwin-x86_64)         PACKAGE="piper_macos_x64.tar.gz"; PACKAGE_SHA256="ced85c0a3df13945b1e623b878a48fdc2854d5c485b4b67f62857cf551deaf8b" ;;
  Darwin-arm64)          PACKAGE="piper_macos_aarch64.tar.gz"; PACKAGE_SHA256="6b1eb03b3735946cb35216e063e7eebcc33a6bbf5dd96ec0217959bf1cdcb0cc" ;;
  *) echo "Sistema não suportado: $(uname -s) $(uname -m). No Windows, use tools/baixar_voz.ps1." >&2; exit 1 ;;
esac

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

download() {  # url destino sha256
  if command -v curl >/dev/null; then curl -fsSL "$1" -o "$2"; else wget -q "$1" -O "$2"; fi
  if [[ "$(sha256 "$2")" != "$3" ]]; then echo "Checksum não confere: $2" >&2; rm -f "$2"; exit 1; fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p tts/voices

echo "Baixando o Piper ($PACKAGE)..."
download "$RELEASE/$PACKAGE" "$tmp/piper.tar.gz" "$PACKAGE_SHA256"
rm -rf tts/piper
tar -xzf "$tmp/piper.tar.gz" -C tts
if [[ "$(uname -s)" == "Darwin" ]]; then
  xattr -dr com.apple.quarantine tts/piper 2>/dev/null || true
fi

if [[ -f tts/voices/pt_BR-faber-medium.onnx && "$(sha256 tts/voices/pt_BR-faber-medium.onnx)" == "$VOICE_SHA256" ]]; then
  echo "Voz pt_BR-faber-medium já instalada."
else
  echo "Baixando a voz pt_BR-faber-medium (~63 MB)..."
  download "$VOICE_BASE/pt_BR-faber-medium.onnx" tts/voices/pt_BR-faber-medium.onnx "$VOICE_SHA256"
fi
download "$VOICE_BASE/pt_BR-faber-medium.onnx.json" tts/voices/pt_BR-faber-medium.onnx.json "$CONFIG_SHA256"

# Teste rápido: gera uma frase.
if echo "Olá." | tts/piper/piper --model tts/voices/pt_BR-faber-medium.onnx --quiet --output_file "$tmp/teste.wav" >/dev/null && [[ -s "$tmp/teste.wav" ]]; then
  echo "Pronto: voz neural instalada em tts/ e testada."
else
  echo "A voz foi baixada, mas o Piper não rodou neste sistema. O app vai usar a voz do sistema." >&2
  exit 1
fi
