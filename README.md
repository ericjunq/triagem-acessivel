# Triagem Acessível (Godot)

Recriação em **Godot 4.7** do app web [triagem-acessivel](https://github.com/weltersongabriel/triagem-acessivel)
(React + Three.js). Ajuda uma pessoa a organizar respostas de triagem e mostrá-las a um profissional de saúde.
O app não faz diagnóstico, não envia respostas a um servidor e não substitui atendimento profissional.

## Executar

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
| `scripts/main.gd` | `src/App.tsx` — página única rolável, passos 0–8, barra e tela de ajuda |
| `scripts/ui_kit.gd` | `src/index.css` — paletas (claro, escuro, Criança, Alto contraste), fontes e estilos |
| `scripts/hero_art.gd`, `brand_mark.gd`, `progress_ring.gd` | Ilustração animada do topo, logotipo e anel de progresso |
| `models/makehuman-body.obj` | Só a malha `body` de `public/models/makehuman-base.obj`, já normalizada (altura 3,45, pés em y = 0) |

## Funcionalidades mantidas

- Fluxo em 8 passos com histórico ("jornada"), **Voltar**, **Corrigir**, **Nova triagem** e resumo.
- Modos **Normal**, **Criança** e **Letra grande e alto contraste**; tema Auto/Claro/Escuro (Auto segue o sistema); **A+**.
- **Voz** em pt-BR pela síntese de fala do sistema (`scripts/speech.gd`; no Linux usa o speech-dispatcher).
  Cada fala começa 0,6 s depois do evento (se outra chegar antes, só a mais recente é dita). A voz é escolhida
  pelo nome — "Portuguese (Brazil)" sem variantes — e fala mais devagar (taxa 0,72). No Linux a voz do sistema
  é o eSpeak-NG, que soa robótica; no Windows e no macOS são usadas as vozes pt-BR instaladas (prefere as "Natural").
- Modelo 3D MakeHuman com ajuste de silhueta feminina/masculina, rotação por arraste, controle deslizante,
  zoom, seleção por toque e lista acessível de regiões (frente e costas, incluindo "Bumbum").
- Envio do resumo por e-mail (`mailto:`), SMS (`sms:`) ou cópia para a área de transferência.
- Botão fixo **Preciso de ajuda agora** com tela vermelha (Esc fecha).
- Layout responsivo com os mesmos pontos de quebra do CSS (760 px e 560 px).
- Teclado e leitores de tela via suporte de acessibilidade do Godot (AccessKit).

## Mudanças em relação ao app original

- **Sem dor → passo 6 adaptado:** quem responde "Não" no passo 2 vai direto aos sinais de alerta, sem as opções
  de dor (Dor no peito, Dor de cabeça, Dor de dente, Cólica renal) e com Falta de ar, Desmaio, Febre, Alergia,
  Dormência e Tontura.
- **Cabeçalho fixo:** Voltar, tema, voz e tamanho da letra ficam sempre visíveis durante a rolagem.
- **A− e A+:** diminuem/aumentam a letra entre 80% e 160%, sem voltar ao começo.
- **Mapa do corpo mais preciso:** regiões por articulação (ombro, braço, cotovelo, antebraço, mão, coxa, joelho,
  perna, pé — incluindo o peito do pé), frente e costas decididas pela superfície tocada. Cada vértice da malha
  recebe uma região uma única vez; o clique usa o triângulo tocado e o destaque pinta os mesmos vértices, então a
  área destacada é exatamente a área clicável. Passar o mouse realça a região e mostra o nome.
- **Câmera:** arrastar para os lados gira; para cima/baixo inclina (ver o pé de cima, por exemplo); roda do mouse,
  pinça ou botões + e − aproximam (até 4×) no ponto indicado; botão direito ou dois dedos deslocam.
  Atalhos de vista: Corpo inteiro, Cabeça, Tronco, Braços, Pernas e Pés.
- **Desenho do corpo:** pele fosca com espalhamento subsuperficial, oclusão ambiente, sombra suave no chão e
  olhos com íris (`models/makehuman-eyes.obj`, extraídos do mesmo modelo MakeHuman).
- **"Corpo todo ou não sei"** fica acima da barra de rotação (no lugar de −30°/Frente/Costas/+30°) e,
  quando marcado, tinge o corpo inteiro.

## Diferenças em relação à versão web

- Não é um PWA: não há service worker nem instalação pelo navegador. Para distribuir, exporte para
  Windows/Linux/macOS/Android pelo menu *Projeto → Exportar* (é preciso instalar os modelos de exportação).
- Alguns efeitos do CSS foram simplificados: elevação ao passar o mouse, desfoque da barra inferior e bordas tracejadas
  (viraram bordas sólidas).
- Fontes e emoji são locais (`fonts/`): Noto Sans e DejaVu Sans (licenças livres) e Noto Color Emoji (Apache 2.0).

## Atribuições

O modelo base veio do [projeto MakeHuman](https://github.com/makehumancommunity/makehuman) (CC0), criado por
Data Collection AB, Joel Palmius e Jonas Hauquier. Os ícones em `icons/` foram mantidos do projeto original.
