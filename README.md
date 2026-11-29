# Triagem Acessível (Godot)

Recriação em **Godot 4.7** do app web [triagem-acessivel](https://github.com/weltersongabriel/triagem-acessivel)
(React + Three.js). Ajuda uma pessoa a organizar respostas de triagem e mostrá-las a um profissional de saúde.
O app não faz diagnóstico, não envia respostas a um servidor e não substitui atendimento profissional.

## Executar

> **Depois de clonar, instale a voz neural** (~85 MB, uma vez só). Os arquivos dela não ficam no Git;
> sem eles, o app usa a voz do sistema — no Linux, a do eSpeak, que soa robótica.
>
> - Linux ou macOS: `tools/baixar_voz.sh`
> - Windows (PowerShell, na pasta do projeto): `powershell -ExecutionPolicy Bypass -File tools\baixar_voz.ps1`
>
> O script baixa o Piper e a voz `pt_BR-faber-medium` das fontes oficiais, confere os checksums e faz um teste.

Abra a pasta no editor do Godot 4.7 e pressione **F5**, ou pela linha de comando:

```sh
godot --path .
```

Testes (porta de `domain.test.ts` e `bodyRegions.test.ts`):

```sh
godot --headless --path . -s res://tests/run_tests.gd
```

## Estrutura

| Arquivo | Equivalente no original |
| --- | --- |
| `scripts/domain.gd` | `src/domain.ts` — estado, reducer, resumo e textos falados |
| `scripts/body_regions.gd` | `src/bodyRegions.ts` — mapeamento ponto 3D → região e marcadores |
| `scripts/body_viewer.gd` | `src/ThreeBodyCanvas.tsx` — modelo 3D, luzes, arrastar para girar, tocar para marcar |
| `scripts/main.gd` | `src/App.tsx` — página única rolável (perguntas, resumo e Cantinho dos sentidos), barra e tela de ajuda |
| `scripts/sensory.gd` | Painel sensorial (bolhas, teclado de cores, respiração, pintura), sons gerados em código e estrelinhas ao responder |
| `scripts/ui_kit.gd` | `src/index.css` — paletas (claro, escuro, Criança, Alto contraste), fontes e estilos |
| `scripts/hero_art.gd`, `brand_mark.gd` | Ilustração animada do topo e logotipo |
| `models/makehuman-body.obj` | Só a malha `body` de `public/models/makehuman-base.obj`, já normalizada (altura 3,45, pés em y = 0) |

## Funcionalidades mantidas

- **Página única, só rolando:** as perguntas ficam uma embaixo da outra, sem trocar de tela. Responder
  solta estrelinhas, fala a próxima pergunta e rola até ela com suavidade; dá para trocar qualquer resposta
  rolando de volta. Botões **Começar** (topo), **Próxima pergunta** e **Começar de novo**.
- **Poucas perguntas (no máximo 4):** Está doendo? → Onde dói? → Quanto dói? → Sinais de alerta (com
  "Nada disso"). Sem dor, são só 2. Estrelas mostram quantas faltam; o resumo fica sempre no fim da página.
- **Cantinho dos sentidos:** painel sensorial para a criança brincar enquanto espera (pensado para
  5–10 minutos no total): estourar bolhas, teclado de cores (Dó a Dó), "Respire comigo" e pintura mágica.
  Sons gerados no próprio app (sem arquivos de áudio), com botão para desligar; botão **🎨 Brincar** no topo.
- **Boneco amigável:** sombreamento de desenho animado com contorno só na silhueta. A roupa é desenhada
  pixel a pixel pelo shader (bordas nítidas): camiseta com gola, punhos, barra e estrelinha, bermuda com barra
  e tênis com sola; cabelo com franja, olhos de botão com brilho, sobrancelhas, bochechas rosadas e sorriso.
  Chão em "tapetinho" na cor do tema. Mesmo aspecto nos renderizadores Forward+, Mobile e Compatibility.
- Visual **Criança** (padrão), **Normal** e **Alto contraste**, trocado pelo botão do topo; tema Auto/Claro/Escuro (Auto segue o sistema); **A+**.
- **Voz** em pt-BR (`scripts/speech.gd`). Cada fala começa 0,6 s depois do evento; se outra chegar antes,
  só a mais recente é dita.
  - **No PC:** voz neural [Piper](https://github.com/rhasspy/piper) `pt_BR-faber-medium`, offline (pasta `tts/`,
    ver `tts/LEIAME.md`). Um único processo fica aberto e gera cada frase em ~0,1–0,3 s; as falas ficam em
    cache em `user://tts_cache`. Instalada por `tools/baixar_voz.sh` (Linux x86_64/arm64, macOS) ou
    `tools/baixar_voz.ps1` (Windows).
  - **Sem o Piper (celular, web ou PC sem a pasta `tts/`):** voz do sistema, escolhida pelo nome
    ("Portuguese (Brazil)" sem variantes; prefere vozes "Natural" no Windows), mais devagar (taxa 0,72).
- Envio do resumo por e-mail (`mailto:`), SMS (`sms:`) ou cópia para a área de transferência.
- Botão fixo **Preciso de ajuda agora** com tela vermelha (Esc fecha).
- Layout responsivo com os mesmos pontos de quebra do CSS (760 px e 560 px).
- Teclado e leitores de tela via suporte de acessibilidade do Godot (AccessKit).

## Mudanças em relação ao app original

- **Sem dor → sinais adaptados:** quem responde "Não dói" vai direto aos sinais de alerta, sem as opções
  de dor (Dor no peito, Dor de cabeça, Dor de dente, Cólica renal) e com Falta de ar, Desmaio, Febre, Alergia,
  Dormência e Tontura.
- **Cabeçalho fixo:** Brincar, visual, tema, voz e tamanho da letra ficam sempre visíveis durante a rolagem.
- **A− e A+:** diminuem/aumentam a letra entre 80% e 160%, sem voltar ao começo.
- **Mapa do corpo mais preciso:** regiões por articulação (ombro, braço, cotovelo, antebraço, mão, coxa, joelho,
  perna, pé — incluindo o peito do pé), frente e costas decididas pela superfície tocada. Cada vértice da malha
  recebe uma região uma única vez; o clique usa o triângulo tocado e o destaque pinta os mesmos vértices, então a
  área destacada é exatamente a área clicável. Passar o mouse realça a região e mostra o nome.
- **Câmera:** arrastar para os lados gira; para cima/baixo inclina (ver o pé de cima, por exemplo); roda do mouse,
  pinça ou botões + e − aproximam (até 4×) no ponto indicado; botão direito ou dois dedos deslocam.
  Atalhos de vista: Corpo inteiro, Cabeça, Tronco, Braços, Pernas e Pés.
- **Desenho do corpo:** pele fosca, oclusão ambiente, sombra suave no chão e
  olhos com íris (`models/makehuman-eyes.obj`, extraídos do mesmo modelo MakeHuman).
- **"Corpo todo ou não sei"** fica acima da barra de rotação (no lugar de −30°/Frente/Costas/+30°) e,
  quando marcado, tinge o corpo inteiro.

## Celular (Android/iOS) e web

O projeto roda nos três renderizadores do Godot — **Forward+** (PC), **Mobile** (Android/iOS) e
**Compatibility** (web e aparelhos antigos) — com o mesmo aspecto do corpo (testado no PC com
`--rendering-method mobile` e `--rendering-method gl_compatibility`). No Mobile fica desligada só a oclusão
ambiente.

- Layout responsivo (pontos de quebra de 760 px e 560 px), orientação livre (retrato ou paisagem) e interface
  escalada pela densidade da tela (`--ui-scale=2` depois de `--` simula isso no PC).
- Toque: tocar marca a região; arrastar gira/inclina; pinça amplia; dois dedos deslocam. A etiqueta com o nome
  da região aparece depois do toque (não há "passar o mouse" em telas de toque).
- Voz: a do sistema (no Android, o motor de voz do Google em pt-BR). O Piper não roda em celular nem na web.
- E-mail e SMS abrem os apps do aparelho.
- Botão/gesto "voltar" do Android: fecha a ajuda, volta ao topo da página ou, no topo, sai do app.
- Teclado virtual: ao digitar o nome, a página rola para o campo não ficar escondido.
- Nenhuma permissão é pedida (nem internet).

### Gerar e instalar o APK (Android)

Configuração já pronta: `export_presets.cfg` (pacote `com.triagemacessivel.app`, arm64-v8a e armeabi-v7a,
ícones adaptativos em `icons/`) e `tools/build_android.sh`.

```sh
tools/build_android.sh            # gera build/android/triagem-acessivel.apk
tools/build_android.sh --install  # gera, instala e abre no celular conectado por USB
```

Para instalar no celular: ative *Opções do desenvolvedor → Depuração USB* no aparelho, conecte o cabo e
aceite a autorização no celular. Também dá para copiar o APK para o celular e abri-lo (permitindo
"instalar apps desconhecidos").

O APK é assinado com a chave de **depuração** (`~/.android/debug.keystore`). Para publicar na Play Store,
crie uma chave de release e use o formato AAB.

Para exportar pelo editor: *Editor → Configurações do editor → Exportar → Android*, aponte
"Android SDK Path" para `~/Android/Sdk`, e use *Projeto → Exportar...*.

## Diferenças em relação à versão web

- Não é um PWA: não há service worker nem instalação pelo navegador. Para distribuir, exporte para
  Windows/Linux/macOS/Android pelo menu *Projeto → Exportar* (é preciso instalar os modelos de exportação).
- Alguns efeitos do CSS foram simplificados: elevação ao passar o mouse, desfoque da barra inferior e bordas tracejadas
  (viraram bordas sólidas).
- Fontes e emoji são locais (`fonts/`): Noto Sans e DejaVu Sans (licenças livres) e Noto Color Emoji (Apache 2.0).

## Atribuições

O modelo base veio do [projeto MakeHuman](https://github.com/makehumancommunity/makehuman) (CC0), criado por
Data Collection AB, Joel Palmius e Jonas Hauquier. Os ícones em `icons/` foram mantidos do projeto original.
