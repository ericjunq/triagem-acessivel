# Baixa a voz neural (Piper + voz pt_BR-faber-medium) para a pasta tts\, conferindo os checksums.
# Opcional: sem ela, o app usa a voz do Windows.
# Uso (PowerShell, na pasta do projeto):
#   powershell -ExecutionPolicy Bypass -File tools\baixar_voz.ps1
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # deixa o Invoke-WebRequest muito mais rápido
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # texto enviado ao Piper em UTF-8
Set-Location (Split-Path -Parent $PSScriptRoot)

$Release = "https://github.com/rhasspy/piper/releases/download/2023.11.14-2"
$Package = "piper_windows_amd64.zip"
$PackageSha256 = "f3c58906402b24f3a96d92145f58acba6d86c9b5db896d207f78dc80811efcea"
$VoiceBase = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/pt/pt_BR/faber/medium"
$VoiceSha256 = "858555e3a064209c57088fe6bd70c4c3dc54d03eaa00c45d5ecaf43a33f95aa7"
$ConfigSha256 = "7e694de195ae3fc36dd732c445eb04fb49b649854893cb5506b978f0d50a1d6f"

function Get-Verified([string]$Url, [string]$Destination, [string]$Sha256) {
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
    $actual = (Get-FileHash -Algorithm SHA256 -Path $Destination).Hash.ToLower()
    if ($actual -ne $Sha256) {
        Remove-Item $Destination -Force
        throw "Checksum não confere: $Destination"
    }
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("piper_" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
New-Item -ItemType Directory -Path "tts\voices" -Force | Out-Null
try {
    Write-Host "Baixando o Piper ($Package)..."
    $zip = Join-Path $tmp "piper.zip"
    Get-Verified "$Release/$Package" $zip $PackageSha256
    if (Test-Path "tts\piper") { Remove-Item "tts\piper" -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath "tts" -Force

    $voice = "tts\voices\pt_BR-faber-medium.onnx"
    if ((Test-Path $voice) -and ((Get-FileHash -Algorithm SHA256 $voice).Hash.ToLower() -eq $VoiceSha256)) {
        Write-Host "Voz pt_BR-faber-medium já instalada."
    } else {
        Write-Host "Baixando a voz pt_BR-faber-medium (~63 MB)..."
        Get-Verified "$VoiceBase/pt_BR-faber-medium.onnx" $voice $VoiceSha256
    }
    Get-Verified "$VoiceBase/pt_BR-faber-medium.onnx.json" "tts\voices\pt_BR-faber-medium.onnx.json" $ConfigSha256

    # Teste rápido: gera uma frase.
    $wav = Join-Path $tmp "teste.wav"
    "Olá." | & "tts\piper\piper.exe" --model $voice --quiet --output_file $wav
    if ((Test-Path $wav) -and ((Get-Item $wav).Length -gt 0)) {
        Write-Host "Pronto: voz neural instalada em tts\ e testada."
    } else {
        throw "A voz foi baixada, mas o Piper não rodou. O app vai usar a voz do Windows."
    }
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
