#!/usr/bin/env bash
# Baixa a voz neural (Piper + voz pt_BR-faber-medium) para a pasta tts/, conferindo os checksums.
# Opcional: sem ela, o app usa a voz do sistema. Só para PC Linux x86_64
# (para Windows/macOS, veja https://github.com/rhasspy/piper/releases).
set -euo pipefail
cd "$(dirname "$0")/.."

PIPER_URL="https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_linux_x86_64.tar.gz"
PIPER_SHA256="a50cb45f355b7af1f6d758c1b360717877ba0a398cc8cbe6d2a7a3a26e225992"
VOICE_BASE="https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/pt/pt_BR/faber/medium"
VOICE_SHA256="858555e3a064209c57088fe6bd70c4c3dc54d03eaa00c45d5ecaf43a33f95aa7"
CONFIG_SHA256="7e694de195ae3fc36dd732c445eb04fb49b649854893cb5506b978f0d50a1d6f"

download() {  # url destino sha256
  if command -v curl >/dev/null; then curl -fsSL "$1" -o "$2"; else wget -q "$1" -O "$2"; fi
  echo "$3  $2" | sha256sum -c --quiet || { echo "Checksum não confere: $2" >&2; rm -f "$2"; exit 1; }
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p tts/voices

echo "Baixando o Piper..."
download "$PIPER_URL" "$tmp/piper.tar.gz" "$PIPER_SHA256"
rm -rf tts/piper
tar -xzf "$tmp/piper.tar.gz" -C tts

echo "Baixando a voz pt_BR-faber-medium (~63 MB)..."
download "$VOICE_BASE/pt_BR-faber-medium.onnx" tts/voices/pt_BR-faber-medium.onnx "$VOICE_SHA256"
download "$VOICE_BASE/pt_BR-faber-medium.onnx.json" tts/voices/pt_BR-faber-medium.onnx.json "$CONFIG_SHA256"

echo "Pronto: voz neural instalada em tts/."
