#!/usr/bin/env bash
# Gera o APK Android de depuração (e, com --install, instala no celular conectado por USB).
#
# Requisitos (uma vez):
#   - Godot 4.7.2 e os modelos de exportação 4.7.2 instalados;
#   - Android SDK em ~/Android/Sdk (build-tools e platform-tools);
#   - chave de depuração em ~/.android/debug.keystore (senha "android").
# Variáveis opcionais: GODOT (caminho do executável), ANDROID_HOME, JAVA_HOME.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/Godot/Godot_v4.7.2-stable_linux.x86_64}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
if [[ -z "${JAVA_HOME:-}" ]]; then
  JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")"
fi
export JAVA_HOME
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:-$HOME/.android/debug.keystore}"
export GODOT_ANDROID_KEYSTORE_DEBUG_USER="${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-androiddebugkey}"
export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-android}"

mkdir -p build/android
"$GODOT" --headless --path . --export-debug "Android" build/android/triagem-acessivel.apk

echo "APK: build/android/triagem-acessivel.apk"
if [[ "${1:-}" == "--install" ]]; then
  "$ANDROID_HOME/platform-tools/adb" install -r build/android/triagem-acessivel.apk
  "$ANDROID_HOME/platform-tools/adb" shell monkey -p com.triagemacessivel.app -c android.intent.category.LAUNCHER 1
fi
