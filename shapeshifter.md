12/9/26, 5:08 PM Programming Languages

## Programming Languages

[https://gemini.google.com/app/50f9b291a9391418](https://gemini.google.com/app/50f9b291a9391418) *User prompt: e em comparação a outros frameworks que poderia usar sidecar ou serem conectados difetamente?* Response: Além de Flutter e Avalonia, os outros frameworks que se destacam para acoplar um backend **Nim** — seja via **sidecar** (processo filho IPC) ou **ligação direta** (C-ABI / C++) — dividem-se entre renderizadores nativos por GPU e shells baseados no WebView do sistema operacional. Abaixo está o panorama técnico de tamanho de distribuição, consumo de RAM em repouso e forma de integração com o Nim para cada alternativa relevante:

**1. Comparativo Geral (App Desktop Médio em Release)** *(Os valores abaixo são estimativas típicas e já consideram o custo base do framework; somar um sidecar Nim adiciona apenas ~0,5 MB a 1,5 MB no disco e ~2 MB a 5 MB de RAM).* **Framework Tipo de Renderização Integração Ideal com Nim Tamanho Empacotado (Disco) Consumo de RAM (Repouso)**
**~3 MB a 7 MB** *(sem Skia)* **Slint** GPU própria (FemtoVG / Skia) ou CPU **Direta (C++ API / C-ABI)** no mesmo processo **~15 MB a 35 MB** **~22 MB a 28 MB** *(com Skia)* **Tauri (v2)** WebView nativo do SO (WRY) **Sidecar nativo** (suporte oficial via tauri-plugin-shell) **~5 MB a 15 MB ~40 MB a 100 MB** **Wails (v2/v3)** WebView nativo do SO **Direta via CGO / .dll** ou Sidecar **~6 MB a 15 MB ~30 MB a 85 MB** **Iced / GPUI / egui** GPU própria (wgpu / Vulkan / Metal / DX12) **Direta via C-ABI** (nim c --app:lib) **~6 MB a 18 MB ~25 MB a 60 MB** **Neutralinojs** WebView nativo + servidor local leve **Sidecar / Extensão** via WebSocket local **~2 MB a 5 MB ~35 MB a 80 MB** **~15 MB a 40 MB** *(WebView)* **Electrobun / Deno** WebView nativo ou CEF **Sidecar / FFI** (bun:ffi ou Deno.dlopen) **~60 MB a 150+ MB** **~150 MB** *(CEF)*

**2. Análise Técnica por Categoria**
**A. O Mais Enxuto com Renderização Própria: Slint** Se você quer fugir do WebView sem pagar o peso de ~30–60 MB do Flutter ou Avalonia, o **Slint** é hoje o concorrente direto mais próximo da proposta do QML, mas sem motor JavaScript embutido: **Como conecta ao Nim:** Não precisa de sidecar. O Slint possui uma API C++ oficial onde você compila os arquivos .slint antecipadamente para código C++ (slint-compiler) ou os carrega via interpretador em tempo de execução. Como o Nim compila diretamente para C++ (nim cpp), você instancia a UI do Slint e registra *callbacks* dentro do **mesmo executável e mesma memória**. **Peso:** Usando o backend vetorial leve (FemtoVG/OpenGL) ou software renderer com LTO, um binário release no Windows/Linux fica na faixa de **3 MB a 7 MB**; ativando o backend completo do Skia, sobe em torno de **23 MB**.
**B. Os Melhores para Arquitetura Sidecar com Frontend Web: Tauri e Neutralinojs** Se você quer usar HTML/CSS/TypeScript (ou Svelte/Solid/React) na interface e deixar o trabalho pesado para o Nim: **Tauri:** Possui suporte de primeira classe para **Sidecars** (externalBin no tauri.conf.json). O Tauri empacota automaticamente o seu executável Nim junto com o instalador (.msi, .deb, .AppImage, .dmg), gerencia o ciclo de vida do processo filho e conecta stdin/stdout diretamente aos eventos do frontend. **Neutralinojs:** Ainda mais minimalista que o Tauri (~2–4 MB no disco), pois não exige compilar um núcleo em Rust — ele expõe uma API de *Extensions* onde o seu binário Nim se conecta via WebSocket local para executar operações de sistema e responder à interface.
**C. Toolkits GPU Modernos em Rust: Iced, egui e GPUI** **egui / Iced:** Como ambos compilam para bibliotecas nativas sem VM (WASM/JIT), você pode compilar o núcleo lógico em Nim como uma biblioteca dinâmica (nim c --app:lib) e chamá-la diretamente via extern "C" no Rust com latência de nanossegundos. **GPUI** (criado para o editor Zed): Renderiza toda a interface via shaders customizados na GPU com foco extremo em latência baixa e textos densos — excelente para editores de código ou ferramentas CAD, embora o ecossistema ainda seja jovem e exija escrever a camada visual em Rust.
**3. Qual Escolher Conforme o Objetivo?**
1. **Menor pegada total (Disco + RAM) sem WebView: Slint** ligado diretamente ao Nim via nim cpp (~4–7 MB no disco, ~20–30 MB de RAM, zero IPC).
2. **Melhor experiência de Sidecar pronto para produção: Tauri + Sidecar Nim** (~8–15 MB no disco, empacotamento nativo pronto para Windows/Linux/macOS e isolamento de processos).
3. **Máximo controle e independência (Filosofia *Ship of Theseus*):** Iniciar com **Slint** ou **Clay** (layout C) + **SDL2/OpenGL** diretamente em Nim, mantendo suas estruturas de dados e regras de negócio 100% isoladas de qualquer biblioteca externa.
**Sources**

1. Rust GUI 2026: Tauri, Iced, egui ou Slint?
2. Overview | Slint C++ API-Slint Docs
3. Nim Backend Integration-Nim Programming Language
4. Tauri vs Wails vs Neutralino: Choosing a Lightweight Desktop Framework-Deska
*User prompt: como funciona a compilação do NeutralinoJS?* Response: A "compilação" do **Neutralinojs** funciona de maneira bem diferente de frameworks como Tauri, Flutter ou um programa Nim puro: **ele não compila o seu código JavaScript nem gera um executável nativo a** **partir do seu projeto**. Em vez disso, o comando neu build realiza um **empacotamento de recursos** (*bundling*), juntando um binário pré-compilado do motor Neutralino com os seus arquivos de frontend em um arquivo de dados separado.

**1. O que Acontece Quando Você Roda neu build** O processo ocorre em três etapas simples, sem precisar de compilador C++, Rust ou Go instalado na sua máquina:
1. **Download de Binários Pré-Compilados (neu update):** O Neutralino mantém executáveis nativos já compilados para cada plataforma (neutralino-win_x64.exe, neutralino-linux_x64, neutralino- mac_arm64, etc.). O neu build apenas copia esses executáveis prontos para a pasta dist/ e os renomeia com o nome do seu aplicativo.
2. **Empacotamento dos Assets em resources.neu:** Todos os seus arquivos HTML, CSS, JavaScript, ícones e configurações (neutralino.config.json) são compactados em um único arquivo binário proprietário chamado **resources.neu**.
3. **Leitura em Tempo de Execução:** Quando o usuário abre o executável (meu-app.exe), o motor C++ do Neutralino inicializa uma janela usando o **WebView nativo do sistema operacional** (WebView2 no Windows, WebKitGTK no Linux, WKWebView no macOS), abre um servidor HTTP/WebSocket local em uma porta aleatória protegida por token e serve os arquivos diretamente de dentro do resources.neu na memória.
**2. Estrutura Gerada na Pasta dist/** Ao final do neu build --release, você não tem um executável único autocontido por padrão, mas uma pasta compacta (~2 MB a 5 MB no total) com esta estrutura: dist/meu-app/ ├── meu-app-win_x64.exe # Binário C++ pré-compilado do Neutralino (~1,5 - 2,5 MB) ├── meu-app-linux_x64 # Binário Linux (~1,5 - 2,5 MB) ├── resources.neu # Seu frontend (HTML/JS/CSS) empacotado (~100 KB - 1 MB) └── extensions/ # Opcional: onde você coloca o seu binário sidecar em Nim! *(Nota: No Windows, se você quiser distribuir apenas o .exe e o resources.neu em um instalador único, costuma-se empacotar a pasta dist/ com Inno Setup, NSIS ou 7z SFX).*
**3. Como Funciona o Fluxo com um Sidecar / Extensão em Nim** O Neutralino possui uma arquitetura nativa de **Extensions** desenhada exatamente para esse cenário:
1. **Configuração (neutralino.config.json):** Você registra o caminho do seu executável compilado em Nim (nim c -d:release -d:strip --opt:size) na lista de extensões do projeto: "enableExtensions": true, "extensions": [
https://gemini.google.com/app/50f9b291a9391418?pli=1 1/31

Programming Languages

2. **Inicialização Automática:** Ao abrir o aplicativo, o Neutralino executa o binário nim_core e injeta via stdin (ou argumentos) um JSON contendo a **porta WebSocket local (nlPort)**, o **token de autenticação**
3. **Comunicação Bidirecional:** O seu código Nim abre uma conexão cliente WebSocket com ws://127.0.0.1:<nlPort> usando esse token e passa a trocar eventos nativos (Neutralino.extensions.dispatch) diretamente com o frontend em JavaScript — sem precisar expor portas públicas e encerrando o processo Nim automaticamente quando a janela fecha. **Velocidade de Build Praticamente instantâneo (~0,5 a 2 segundos)**, pois não compila código nativo do zero — apenas empacota o resources.neu e copia o binário. **Código-Fonte do Frontend** O arquivo resources.neu é um formato de empacotamento/ofuscação leve, não criptografia forte (adequado para apps internos ou código aberto, mas não protege segredos em JS).
Exige que o sistema tenha WebView2 (padrão no Windows 10/11) ou libwebkit2gtk (no Linux).

**Sinergia com Nim Muito alta para prototipagem rápida:** você compila seu backend Nim em 1 segundo e empacota a interface sem precisar instalar toolchains pesados como Rust/Cargo (Tauri) ou

Response: Na renderização visual e no consumo de memória RAM, **sim — ambos usam exatamente o mesmo motor WebView do sistema operacional** (WebView2 no Windows, WebKitGTK no Linux, WKWebView no

está apenas na arquitetura de processos, na comunicação e nas baterias inclusas:

**Neutralinojs + Sidecar Nim** Exatamente o mesmo WebView nativo do SO Praticamente idêntico (~85–160 MB, mais ~3 MB do sidecar) **Dois processos** (executável do Neutralino + processo filho do Nim) **WebSocket local** (ws://127.0.0.1:<porta>) **Já vem com APIs prontas** em JS para diálogos nativos, bandeja do sistema (*system tray*), clipboard, notificações e auto-updater Pasta com o binário Neutralino + resources.neu + binário Nim (~3–5 MB) **Zero dependência de compilação C/WebKit** para a UI (usa o binário pré-compilado do Neutralino)

**Use Nim + webview direto (neroist/webview) se:** Você quer **binário único de ~1 MB**, chamada direta em memória sem WebSocket e controle total em Nim, aceitando implementar por conta própria recursos

**Use Neutralinojs + Sidecar Nim se:** Você quer evitar dores de cabeça com headers/toolchains de compilação de WebView entre Windows e Linux ou aproveitar imediatamente as APIs nativas já prontas do

*(Na prática, se você já tem o ambiente Nim configurado e gosta de binários únicos compactos sem processos extras, **nim + webview direto** (ou nim-webui, que adiciona suporte a buffers binários) entrega a mesma UI*

Response: **Sim — existem projetos que fazem exatamente isso**, dividindo-se em duas abordagens: **motores leves de HTML/CSS/JS embutidos** (que substituem o navegador pesado por um motor C/C++ enxuto) e

Nenhuma dessas soluções implementa 100% da especificação moderna da W3C (como CSS Grid completo ou WebGL), mas funcionam bem para interfaces desktop compactas.

Em vez de depender do WebView2/WebKitGTK ou embutir o Chromium inteiro, essas bibliotecas compilam um parser de HTML/CSS + uma VM JavaScript minimalista (como QuickJS) diretamente no seu executável

12/9/26, 5:08 PM

{ "id": "extNimCore", "command": "${NL_PATH}/extensions/nim_core" }]

**(nlToken)** e o ID da extensão.

**4. Vantagens e Limitações dessa Abordagem** **Aspecto Como se Comporta no Neutralinojs** **Dependência de Runtime no** **SO**
.NET SDK (Avalonia).

*User prompt: então, se ele abre o webview, é o mesmo que usar nim webview*

macOS). A diferença entre **Neutralinojs + sidecar Nim** e **Nim + webview direto** **Comparativo Direto: Nim + WebView Direto vs. Neutralinojs + Sidecar Nim**

**Aspecto Nim + webview Direto (neroist/webview)** **Motor de Renderização** WebView nativo do SO **Consumo de RAM** Praticamente idêntico (~80–150 MB) **Quantidade de Processo único** (seu binário Nim hospeda a janela e o IPC direto em memória) **Processos** **Canal de Comunicação IPC nativo direto** (bind de funções Nim expostas ao JS sem rede) **APIs de Sistema** Quase nenhuma (só janela, título e eval JS — você escreve diálogos de arquivo, tray **Prontas** e notificações em Nim) **Empacotamento** Um único executável (~1 MB, com HTML/JS embutido via staticRead) **Compilação /** Exige headers de desenvolvimento no Linux (libwebkit2gtk-4.1-dev) para **Toolchain** compilar

**Quando Cada Um Faz Mais Sentido para Você**

como *system tray* ou diálogos nativos quando precisar.

Neutralino (tray, menus, diálogos, updater) enquanto mantém o seu núcleo lógico isolado em Nim.

*do Neutralinojs com menos camadas).*

*User prompt: não existe algum mecanismo que compila/transpila HTML, CSS, JS para binários sem usar webview?*

**transpiladores/compiladores de JS/JSX para widgets nativos** (sem DOM nem navegador).

**1. Motores Leves de HTML/CSS/JS Embutidos (Sem WebView do SO)** C/C++/Nim: **Projeto Como Funciona** **Sciter** (C/C++ Motor HTML5 + CSS3 + JavaScript (QuickJS) escrito do zero em C++, renderizado via SDK) Direct2D/Skia/OpenGL. **Ultralight** Fork ultraleve e modernizado do WebKit, sem processos extras de navegador, com renderer (C/C++) GPU próprio. **litehtml** + litehtml é uma biblioteca C++ MIT (~30 mil linhas) que só faz parsing e layout de **QuickJS** (FOSS) HTML/CSS, emitindo comandos de desenho para o seu renderer (SDL2/OpenGL/Cairo). **Lexbor** (FOSS — Parser e motor de layout HTML5/CSS3 em C puro sem dependências, projetado para ser C puro) embutido.
**2. Compiladores de JSX / Sintaxe Web para Widgets Nativos (Sem HTML/DOM)** uma engine JS leve como **Hermes** ou **QuickJS** gerar chamadas nativas de GPU sem navegador.
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1)

**T** **RAM** **amanho & Limitações Práticas**

**~5 MB a 8 MB** (DLL única) Código fechado (gratuito para uso geral, pago para algumas licenças comerciais); não suporta bibliotecas web complexas feitas para Chromium. **~15 MB a 30 MB** de RAM **~15 MB a 25 MB** no disco Licença proprietária gratuita apenas para projetos open-source ou faturamento abaixo de um teto anual. **~40 MB a 70 MB** de RAM **~1 MB a 3 MB** total Suporta apenas um subconjunto de HTML4/CSS3 (Flexbox básico, sem CSS Grid complexo) e não traz JS embutido por padrão (exige acoplar QuickJS). **~10 MB a 20 MB** de RAM **~1 MB a 2 MB** Ainda focado em parsing/DOM/layout; exige que você conecte a camada de pintura 2D.

2/31

Se o que você busca é a **ergonomia de escrever UI como na web** (componentes, Flexbox, estilização tipo CSS), mas compilando para elementos nativos sem nenhum motor HTML: **React Native Desktop (Windows / macOS) e NativeScript:** Transpilam componentes JSX/TypeScript diretamente para controles nativos do sistema operacional (HWND no Windows, NSView no macOS), usando. O consumo de RAM cai para ~35–65 MB, embora o ambiente de build seja mais complexo. **Lynx (ByteDance) / Hippy:** Motores multiplataforma que usam sintaxe web (React/Vue + CSS) compilada para uma árvore de renderização nativa própria acelerada por GPU, sem DOM de navegador. **Valdi / Blueprint / Lua + Yoga (Flexbox):** Muitos desenvolvedores de ferramentas nativas combinam o **Yoga** (motor de layout Flexbox em C da Meta, ~200 KB) ou **Clay** com um parser simples de XML/CSS para

**3. Por que Não Existe um "Compilador aniversal de HTML/CSS/JS" para Binário Nativo?** O motivo técnico é que **HTML e CSS são dinâmicos por natureza**: Qualquer script JS pode injetar <div style="..."> em tempo de execução, alterar regras CSS globalmente e consultar getBoundingClientRect(), o que força o sistema a manter em memória um **motor** **completo de cascata de estilos, layout reflow e árvore DOM** — ou seja, você acaba reimplementando um navegador dentro do binário. Quando um projeto consegue compilar a UI declarativa diretamente para structs nativos sem motor de navegador (como o **Slint** ou macros declarativas no **Nim**), ele precisa restringir a linguagem para que todos os tipos e layouts sejam conhecidos em tempo de compilação. **Resumo Prático para o seu Cenário em Nim** Se quiser escrever **HTML/CSS real sem WebView pesado** e com integração C++ direta no Nim: **litehtml + QuickJS** (100% FOSS, ~2 MB) ou **Sciter** (~6 MB) são os caminhos mais próximos disso. Se quiser **a sintaxe declarativa parecida com HTML/CSS**, mas compilada para binário nativo puro sem motor web: **Slint** (conectado via nim cpp) ou **macros declarativas em Nim** entregam o mesmo fluxo visual com desempenho de C++. *User prompt: não seria possível aproveitar o código de um navegador como chromium e gerar esse motor de conversão?* Response: **Na prática, não é viável extrair apenas um "conversor leve" do Chromium sem herdar o próprio navegador**, por dois motivos estruturais da engenharia do projeto:
**1. O Chromium é um Monólito Fortemente Acoplado (~35 Milhões de Linhas)** Diferente de bibliotecas modulares (como o litehtml ou o Clay), o motor de renderização do Chromium (**Blink**), o layout (**LayoutNG**), o motor JavaScript (**V8**) e a composição gráfica (**Viz / Skia**) foram projetados para operar em conjunto sobre uma arquitetura multiprocesso e sandboxed. O próprio **CEF (*Chromium Embedded Framework*)** e iniciativas recentes que empacotam o Blink/V8 como biblioteca vinculável (como o **Zebkit**) já são exatamente o resultado máximo de "recortar o navegador para sobrar apenas o motor de renderização embutível". Mesmo removendo abas, histórico, extensões e interface do Chrome, o núcleo mínimo funcional do Blink + V8 + Skia + ICU ainda pesa **~60 MB a 120 MB** no disco e sobe múltiplos processos na RAM (~80–150 MB em repouso). Além disso, compilar o código-fonte do Chromium exige cerca de **100 GB de espaço em disco**, 32+ GB de RAM e horas de compilação via gn/ninja.
**2. HTML/CSS/JS Não Podem Ser "Compilados Estáticamente" Sem Restringir a Linguagem** Um compilador tradicional (AOT) transforma código-fonte em instruções de máquina antes de o programa rodar. Isso não funciona com HTML/CSS/JS arbitrário porque: Qualquer instrução JavaScript pode alterar o DOM, injetar novas regras de estilo CSS em tempo de execução (element.style.display = 'grid') e consultar imediatamente o tamanho calculado na tela (getBoundingClientRect()). Para responder a isso, o binário final é obrigado a carregar **dentro de si** o parser CSS, o motor de cascata e especificidade, o algoritmo completo de reflow (Flexbox, Grid, tabelas, floats), a rasterização de fontes e a VM JavaScript — ou seja, você acaba distribuindo um navegador inteiro dentro do seu executável. *(É exatamente por isso que iniciativas como o **WebView2** no Windows e **WebKitGTK** no Linux existem: em vez de cada aplicativo empacotar seus próprios 100 MB de Chromium, o sistema operacional instala o motor* *uma única vez e os aplicativos apenas o invocam).* **Onde Está o Ponto de Equilíbrio Real (O Melhor dos Dois Mundos)** Se o seu objetivo é **escrever UI com ergonomia declarativa parecida com HTML/CSS**, mas gerar **binários nativos pequenos (~1 a 6 MB) sem carregar um navegador**:
1. **Restringir o vocabulário em tempo de compilação (Abordagem Slint / Macros Nim):** Em vez de aceitar qualquer HTML/CSS dinâmico da web, você usa uma linguagem declarativa fechada (como .slint ou uma DSL em macros Nim) onde todos os elementos e propriedades são conhecidos na compilação. O compilador traduz a árvore diretamente para structs C++/Nim e chamadas de desenho GPU, sem DOM e sem engine JS.
2. **Usar motores web minimalistas escritos do zero (Abordagem litehtml ou Lexbor):** Em vez de tentar podar os 35 milhões de linhas do Chromium, projetos como litehtml (~30 mil linhas de C++) implementam apenas o subconjunto útil de HTML/CSS para interfaces de aplicativos (caixas, textos, tabelas, Flexbox básico), emitindo comandos de desenho simples (draw_rect, draw_text) que você conecta diretamente ao seu renderer em Nim (SDL2/OpenGL) em poucos megabytes.
**Sources**

1. Chromely — Lightweight Alternative to Electron for .NET/.NET Core HTML5 Desktop Apps | by Kola Oyewumi | Medium
2. Zebkit – Chromium as an embeddable library-daily.dev
3. 5 Lightweight Alternatives to Electron-OpenReplay Blog
*User prompt: e usar o webview como motor de transpilação?* Response: **Sim — essa ideia é tecnicamente brilhante e existe na prática sob o conceito de "Baked Layout" ou "Compile-Time Browser Extraction".** Em vez de carregar o navegador inteiro na casa do usuário para calcular onde cada caixa e texto fica, você usa um navegador *headless* (como Playwright, Puppeteer ou o próprio WebView) **apenas na sua máquina** **durante o build (nimble build)** para resolver todo o HTML e CSS e exportar apenas a geometria final calculada (x, y, width, height, cores, bordas e texto).

**1. Como Funciona Esse Pipeline de Compilação (Build-Time WebView)** O fluxo transforma o motor de layout da web em um **pré-processador estático** que alimenta a sua engine nativa em Nim:
1. **Design e Layout em HTML/CSS (Tempo de Desenvolvimento):** Você escreve a interface com HTML e CSS puro (usando Flexbox, CSS Grid, Tailwind, fontes e cores normalmente).
2. **Extração via Headless Browser (build_ui.js / Script de Build):** Durante a compilação, um pequeno script abre o HTML em uma janela oculta do Chromium/WebView em resoluções alvo (ex: 1280×720, 1920×1080), percorre toda a árvore DOM visível e extrai para cada elemento: O retângulo exato calculado pelo motor do navegador (element.getBoundingClientRect()). Os estilos finais computados (window.getComputedStyle(el) — cor de fundo, borda, raio de canto, fonte, tamanho, alinhamento). Os atributos interativos customizados (ex: data-id="btnSalvar", data-event="onClick").
3. **Geração de Código Nim / DrawCmds Estáticos:** O script grava um arquivo .json ou gera diretamente um módulo Nim (src/generated/ui_layout.nim) contendo um array estático de DrawCmd (exatamente o contrato da filosofia *Ship of Theseus* que discutimos antes).
4. **Execução Nativa Sem Navegador (Runtime do Usuário):** O executável final em Nim (~500 KB a 1,5 MB) **não contém WebView, nem DOM, nem motor CSS, nem JavaScript**. Ele apenas desenha os retângulos e textos já calculados usando OpenGL/SDL2 e verifica se o clique do mouse caiu dentro da Rect de btnSalvar.
**2. Onde Essa Ideia Brilha e Onde Ela Esbarra** **Aspecto Como se Comporta na Prática** **Tamanho e RAM do App Final Imbatível.** de WebView2 ou W Você ganha 100% do poder do CSS Grid e Flexbox modernos no design, mas o binário final tem ebKitGTK. **~1 MB** e consome **~10 MB de RAM**, sem nenhuma dependência **Velocidade de Renderização Instantânea (60–120+ FPS).** Como o layout já foi "assado" (*baked*), a CPU não gasta nenhum ciclo calculando cascata de CSS ou quebra de layout a cada frame. **Limitação 1: Redimensionamento** Se o usuário redimensionar a janela livremente para um tamanho arbitrário (ex: 1
compare 2 ou 3 resoluções diferentes no build e infira as âncoras de redimensionamento (ex: 137×643 px), um layout estático fixo não se adapta sozinho — left: fixo, width: 100% - 240px), transformando o resultado em **a menos que** o extrator **Dinâmico (Responsividade)** restrições paramétricas. **Limitação 2: Listas Dinâmicas e Texto** Conteúdos que mudam de tamanho em tempo de execução (como uma árvore de 10.000 arquivos ou um editor de texto) não podem ser pré-calculados estaticamente: o extrator define apenas a **caixa contêiner** (viewport) e o **molde de uma linha** (*item template*), enquanto o seu código Nim preenche e rola os itens dinamicamente dentro **Variável** dela.

**3. Como Tornar Isso Ainda Mais Inteligente (Layout Híbrido)** Na engenharia de UI para jogos e ferramentas nativas (técnica usada em interfaces inspiradas em **NoesisGUI**, **Coherent** e motores customizados), esse modelo funciona perfeitamente quando dividido em duas camadas:
1. **Chrome / Esqueleto Estático (Transpilado pelo WebView no Build):** Barras de ferramentas, painéis laterais, formulários de configuração, ícones, cabeçalhos e botões são projetados em HTML/CSS, extraídos pelo navegador *headless* e convertidos em **âncoras relativas** (AnchorLeft, AnchorRight, Stretch) no Nim.
2. **Conteúdo Dinâmico (Renderizado pelo Nim em Tempo Real):** As áreas internas de listas virtuais, editores de texto ou canvas 2D/CAD recebem apenas o retângulo delimitado pelo esqueleto e são desenhadas diretamente pelo seu loop em Nim.
Essa abordagem combina exatamente os dois mundos que você busca: **prototipagem visual em HTML/CSS (onde os LLMs acertam de primeira)** com **execução 100% nativa em Nim puro sem WebView no** **produto final**.

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 3/31

*User prompt: Mostre como mapear atributos data-id e estados :hover / :active extraídos do HTML/CSS para hit-testing e eventos interativos na engine 2D em Nim.* Response: Para transformar a árvore visual extraída do HTML/CSS em uma interface interativa real dentro da sua engine 2D em Nim (sem DOM e sem navegador em execução), o segredo é tratar cada elemento interativo como um **nó de hit-test** associado a **três conjuntos de estilo pré-calculados** (normal, hover e active).

**1. O Que o Extrator Captura em Tempo de Build** Durante o build (no navegador *headless*), para cada elemento HTML que possua data-id (ou data-interactive="true"), o script de extração força temporariamente os pseudo-estados via DevTools Protocol (CSS.forcePseudoState) e captura as variações visuais:
1. **Nq~yqéãum"q"f2VãpqãA** rect (x, y, w, h) + índice de empilhamento (zIndex / ordem de pintura).
2. **Identidade:** id (ex: "btnSalvar"), cursor (ex: "pointer", "text", "default") e focusable (bool).
3. **Variações de Estilo (VisualState):** Apenas as propriedades que mudaram em :hover e :active (cor de fundo, cor de borda, cor de texto, deslocamento de transform/sombra).
**2. Estrutura de Dados em Nim (src/contracts/interactive.nim)** No Nim, você armazena esses elementos em um array plano ordenado pela ordem de desenho (do fundo para a frente). Isso garante zero alocação dinâmica durante o loop de eventos: import std/tables type Rect* = object x*, y*, w*, h*: float32 Color* = object r*, g*, b*, a*: uint8 VisualStyle* = object bgColor*: Color borderColor*: Color textColor*: Color borderWidth*: float32 radius*: float32 InteractiveNode* = object id*: string # Valor de data-id="btnSalvar" rect*: Rect # Bounding box atual (recalculada no resize) zOrder*: int32 # Ordem de empilhamento para hit-test styleNormal*: VisualStyle styleHover*: VisualStyle styleActive*: VisualStyle text*: string fontSize*: float32 cursorType*: string # "pointer", "default", etc. disabled*: bool UiEventKind* = enum evClick evMouseEnter evMouseLeave evFocus evBlur UiEvent* = object kind*: UiEventKind targetId*: string UiInputState* = object mouseX*, mouseY*: float32 mouseDown*: bool mouseJustPressed*: bool mouseJustReleased*: bool hoveredId*: string # Elemento atualmente sob o cursor activeId*: string # Elemento onde o botão do mouse foi pressionado focusedId*: string # Elemento com foco de teclado
**3. O Motor de Hit-Testing e Máquina de Estados de Interação** A regra de ouro para interfaces desktop responsivas (iguais ao comportamento nativo de navegadores e Qt) é separar **hoveredId** (onde o mouse está agora) de **activeId** (onde o clique começou): Um clique (evClick) só dispara se o usuário **pressionar** (mouseJustPressed) sobre o elemento A **e soltar** (mouseJustReleased) ainda dentro da área de A. Se o usuário clicar, arrastar para fora e soltar, o botão volta ao estado normal sem acionar a ação. O *hit-test* percorre o array de trás para frente (countdown(nodes.high, 0)), garantindo que elementos sobrepostos (modais, dropdowns, tooltips) capturem o mouse antes dos elementos ao fundo. proc contains*(r: Rect, px, py: float32): bool {.inline.} = px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h) proc updateInteraction*( nodes: openArray[InteractiveNode], state: var UiInputState ): seq[UiEvent] = result = @[] # 1. Hit-testing reverso (do topo para o fundo) var hitId = "" for i in countdown(nodes.high, 0): if not nodes[i].disabled and nodes[i].rect.contains(state.mouseX, state.mouseY): hitId = nodes[i].id break # 2. Transições de :hover (MouseEnter / MouseLeave) if hitId != state.hoveredId: if state.hoveredId.len > 0: result.add(UiEvent(kind: evMouseLeave, targetId: state.hoveredId)) if hitId.len > 0: result.add(UiEvent(kind: evMouseEnter, targetId: hitId)) state.hoveredId = hitId # 3. Início do clique (:active) e foco if state.mouseJustPressed: state.activeId = hitId if hitId != state.focusedId: if state.focusedId.len > 0: result.add(UiEvent(kind: evBlur, targetId: state.focusedId)) state.focusedId = hitId if hitId.len > 0: result.add(UiEvent(kind: evFocus, targetId: hitId)) # 4. Liberação do botão (confirmação do clique) if state.mouseJustReleased: if state.activeId.len > 0 and state.activeId == hitId: result.add(UiEvent(kind: evClick, targetId: state.activeId)) state.activeId = ""
**4. Resolvendo o Estilo Visual (:normal vs :hover vs :active) e Emitindo DrawCmds** Na etapa de renderização de cada frame, o seu código escolhe qual VisualStyle aplicar com base na prioridade do CSS (:active vence :hover, que vence o estado padrão):
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 4/31

proc resolveStyle*(node: InteractiveNode, state: UiInputState): VisualStyle {.inline.} = if node.disabled: return node.styleNormal # Pressionado e com o cursor ainda sobre o elemento -> :active if state.activeId == node.id and state.hoveredId == node.id: return node.styleActive # Cursor sobre o elemento (ou arrastando a partir dele) -> :hover if state.hoveredId == node.id or state.activeId == node.id: return node.styleHover return node.styleNormal Em seguida, você gera os comandos de desenho (DrawCmd) diretamente para o seu backend (OpenGL, SDL2 ou CPU): # Exemplo de emissão de DrawCmds a partir dos nós interativos proc buildInteractiveDrawCmds*( nodes: openArray[InteractiveNode], state: UiInputState, cmds: var seq[DrawCmd] ) = for node in nodes: let style = resolveStyle(node, state) cmds.add(DrawCmd( kind: cmdRect, rect: node.rect, color: style.bgColor, radius: style.radius, borderWidth: style.borderWidth )) if node.text.len > 0: cmds.add(DrawCmd( kind: cmdText, pos: (node.rect.x + 12.0, node.rect.y + node.rect.h * 0.5), text: node.text, fontSize: node.fontSize, textColor: style.textColor ))

**5. Despachando Eventos no Loop Principal da Aplicação** No seu aplicativo em Nim, você conecta os data-id extraídos do HTML diretamente às ações do backend usando um case simples ou uma tabela de *callbacks*: # Dentro do loop principal de eventos da janela: let events = updateInteraction(uiNodes, inputState) for ev in events: case ev.kind of evClick: case ev.targetId of "btnSalvar": salvarProjeto() of "btnExportarDxf": exportarDxf() of "tabConfiguracoes": abaAtiva = tabConfig else: discard of evMouseEnter: # Atualiza o cursor do SO (ex: SDL_CreateSystemCursor(SDL_SYSTEM_CURSOR_HAND)) atualizarCursorPara(ev.targetId, uiNodes) else: discard
**6. Dica ExtraA Transições Suaves (transition: background-color 150ms)** Se quiser preservar o acabamento visual de transições CSS sem complicar a engine, basta guardar um hoverT: float32 (0.0 a 1.0) em cada InteractiveNode, incrementá-lo ou decrementá-lo proporcionalmente ao deltaTime do frame (dt / 0.15) e interpolar linearmente (lerp) os canais RGBA entre styleNormal e styleHover. O resultado visual fica idêntico ao navegador com apenas 6 linhas de aritmética inteira/float. *User prompt: Mostre como estender o InteractiveNode em Nim para lidar com foco de teclado, cursor de texto piscante e edição de strings em campos marcados com data-input no HTML.* Response: Para suportar campos de texto editáveis marcados com data-input (como <input type="text" data-input="nomeProjeto" placeholder="Digite aqui...">) sem depender de controles nativos ou DOM, basta estender o InteractiveNode com **estado de texto UTF-8**, um **temporizador de cursor (*caret*)** e um **pipeline de eventos de teclado**. Como strings em Nim são indexadas por bytes, o ponto crítico é manipular inserções e remoções usando **std/unicode (runes)** para que acentos e caracteres multibyte (como ç, ã, é) não sejam corrompidos ao pressionar Backspace ou mover as setas.
**1. Extensão da Estrutura de Dados (src/contracts/interactive.nim)** Adicione o tipo de nó (nkButton vs nkTextInput), o estilo de foco (:focus) e os campos de estado do editor ao InteractiveNode: import std/unicode type NodeKind* = enum nkButton nkTextInput InteractiveNode* = object id*: string kind*: NodeKind rect*: Rect zOrder*: int32 styleNormal*: VisualStyle styleHover*: VisualStyle styleActive*: VisualStyle styleFocus*: VisualStyle # Extraído de :focus no CSS text*: string # Texto atual (ou rótulo do botão) placeholder*: string # Exibido quando text.len == 0 placeholderColor*: Color fontSize*: float32 cursorType*: string # "text" para data-input, "pointer" para botões disabled*: bool # Campos exclusivos de edição (nkTextInput) caretRuneIdx*: int # Posição do cursor em caracteres Unicode (runes) scrollOffsetX*: float32 # Deslocamento horizontal se o texto exceder a largura KeyAction* = enum kaNone kaBackspace kaDelete kaLeft kaRight kaHome kaEnd kaEnter kaTab TextInputEvent* = object textInput*: string # Texto UTF-8 digitado neste frame (ex: "a", "ç", paste)
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 5/31

keyAction*: KeyAction # Tecla especial pressionada neste frame UiInputState* = object mouseX*, mouseY*: float32 mouseDown*: bool mouseJustPressed*: bool mouseJustReleased*: bool hoveredId*: string activeId*: string focusedId*: string caretBlinkTimer*: float32 # Acumulador em segundos para piscar o cursor caretVisible*: bool

**2. Edição Segura de aTF-8 e Movimentação do Cursor** Esta função processa teclas especiais e entrada de texto apenas no nó que corresponde a state.focusedId. Sempre que há interação de teclado, caretBlinkTimer é zerado para que o cursor fique imediatamente visível enquanto o usuário digita: proc runeByteOffset(s: string, targetRune: int): int = ## Converte o índice de caractere Unicode (rune) para índice de byte na string Nim var rIdx = 0 var bIdx = 0 while bIdx < s.len and rIdx < targetRune: bIdx += runeLenAt(s, bIdx) inc rIdx return bIdx proc processTextInput*( nodes: var openArray[InteractiveNode], state: var UiInputState, keyEv: TextInputEvent, dt: float32 ): seq[UiEvent] = result = @[] if state.focusedId.len == 0: state.caretVisible = false return # 1. Atualiza o piscar do cursor (ciclo de 0.53s) state.caretBlinkTimer += dt if state.caretBlinkTimer >= 0.53: state.caretBlinkTimer = 0.0 state.caretVisible = not state.caretVisible # Localiza o nó focado var idx = -1 for i in 0 .. nodes.high: if nodes[i].id == state.focusedId and nodes[i].kind == nkTextInput and not nodes[i].disabled: idx = i break if idx < 0: return template field: InteractiveNode = nodes[idx] var totalRunes = field.text.runeLen field.caretRuneIdx = clamp(field.caretRuneIdx, 0, totalRunes) var modified = false # 2. Teclas de navegação e remoção case keyEv.keyAction of kaLeft: if field.caretRuneIdx > 0: dec field.caretRuneIdx modified = true of kaRight: if field.caretRuneIdx < totalRunes: inc field.caretRuneIdx modified = true of kaHome: field.caretRuneIdx = 0 modified = true of kaEnd: field.caretRuneIdx = totalRunes modified = true of kaBackspace: if field.caretRuneIdx > 0: let startByte = runeByteOffset(field.text, field.caretRuneIdx - 1) let endByte = runeByteOffset(field.text, field.caretRuneIdx) field.text.delete(startByte ..< endByte) dec field.caretRuneIdx modified = true of kaDelete: if field.caretRuneIdx < totalRunes: let startByte = runeByteOffset(field.text, field.caretRuneIdx) let endByte = runeByteOffset(field.text, field.caretRuneIdx + 1) field.text.delete(startByte ..< endByte) modified = true of kaEnter: result.add(UiEvent(kind: evSubmit, targetId: field.id)) of kaTab: # Avança o foco para o próximo campo editável for offset in 1 .. nodes.len: let nextIdx = (idx + offset) mod nodes.len if nodes[nextIdx].kind == nkTextInput and not nodes[nextIdx].disabled: state.focusedId = nodes[nextIdx].id nodes[nextIdx].caretRuneIdx = nodes[nextIdx].text.runeLen state.caretBlinkTimer = 0.0 state.caretVisible = true break of kaNone: discard # 3. Inserção de caracteres digitados (UTF-8) if keyEv.textInput.len > 0: let insertByte = runeByteOffset(field.text, field.caretRuneIdx) field.text.insert(keyEv.textInput, insertByte) field.caretRuneIdx += keyEv.textInput.runeLen modified = true # Mantém o cursor visível imediatamente após qualquer tecla if modified: state.caretBlinkTimer = 0.0 state.caretVisible = true result.add(UiEvent(kind: evChange, targetId: field.id)) *(Lembre-se de adicionar evChange e evSubmit ao UiEventKind para notificar a aplicação quando o valor mudar ou o usuário apertar Enter).*
**3. Posicionamento do Cursor ao Clicar no Campo (hit-test interno)** Quando o usuário clica dentro de um nkTextInput, além de definir state.focusedId, você posiciona o caretRuneIdx no caractere mais próximo de mouseX usando uma função de medição de largura de texto (measureTextWidth, fornecida pelo stb_truetype ou pelo renderer):
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 6/31

proc setCaretFromClick*( field: var InteractiveNode, mouseX: float32, paddingLeft: float32, measureTextWidth: proc(text: string, fontSize: float32): float32 ) = let localX = (mouseX-field.rect.x-paddingLeft) + field.scrollOffsetX if localX <= 0.0: field.caretRuneIdx = 0 return let totalRunes = field.text.runeLen var bestIdx = totalRunes var prevWidth = 0.0'f32 for r in 1 .. totalRunes: let sub = field.text[0 ..< runeByteOffset(field.text, r)] let w = measureTextWidth(sub, field.fontSize) let midPoint = (prevWidth + w) * 0.5 if localX < midPoint: bestIdx = r - 1 break prevWidth = w field.caretRuneIdx = bestIdx

**4. Renderização com Clipping (cmdClipPush) e Desenho do Caret** Como o texto digitado pode ultrapassar a largura da caixa de input, você usa cmdClipPush / cmdClipPop (do contrato base *Ship of Theseus*) para recortar o texto na área interna do campo e ajusta scrollOffsetX para que o cursor nunca saia de vista: proc emitTextInputDrawCmds*( field: var InteractiveNode, state: UiInputState, cmds: var seq[DrawCmd], measureTextWidth: proc(text: string, fontSize: float32): float32 ) = let isFocused = (state.focusedId == field.id) let style = if isFocused: field.styleFocus elif state.hoveredId == field.id: field.styleHover else: field.styleNormal let padX = 10.0'f32 let innerW = field.rect.w - (padX * 2.0) # 1. Fundo e borda do campo cmds.add(DrawCmd( kind: cmdRect, rect: field.rect, color: style.bgColor, radius: style.radius, borderWidth: style.borderWidth )) # 2. Calcula posição X do cursor em pixels e ajusta scroll horizontal let prefix = field.text[0 ..< runeByteOffset(field.text, field.caretRuneIdx)] let caretPx = measureTextWidth(prefix, field.fontSize) if caretPx-field.scrollOffsetX > innerW: field.scrollOffsetX = caretPx-innerW elif caretPx-field.scrollOffsetX < 0.0: field.scrollOffsetX = caretPx # 3. Ativa recorte (clipping) interno para o texto não vazar da caixa let contentRect = Rect( x: field.rect.x + padX, y: field.rect.y, w: innerW, h: field.rect.h ) cmds.add(DrawCmd(kind: cmdClipPush, clipRect: contentRect)) let textY = field.rect.y + (field.rect.h-field.fontSize) * 0.5 if field.text.len > 0: cmds.add(DrawCmd( kind: cmdText, pos: (contentRect.x-field.scrollOffsetX, textY), text: field.text, fontSize: field.fontSize, textColor: style.textColor )) elif field.placeholder.len > 0: cmds.add(DrawCmd( kind: cmdText, pos: (contentRect.x, textY), text: field.placeholder, fontSize: field.fontSize, textColor: field.placeholderColor )) # 4. Desenha o cursor piscante (1.5 px de largura) se o campo estiver focado if isFocused and state.caretVisible: let cursorX = contentRect.x + (caretPx-field.scrollOffsetX) cmds.add(DrawCmd( kind: cmdRect, rect: Rect(x: cursorX, y: field.rect.y + 6.0, w: 1.5, h: field.rect.h - 12.0), color: style.textColor, radius: 0.0, borderWidth: 0.0 )) cmds.add(DrawCmd(kind: cmdClipPop))
**5. Integração com o Backend de Janela (SDL2 / Win32 / Wayland)** Para que acentos compostos (~ + a → ã) e teclas repetidas ao segurar Backspace funcionem automaticamente sem você precisar programar mapas de teclado:
1. **Ative o Text Input do SO ao focar:** Quando state.focusedId mudar para um nkTextInput, chame SDL_StartTextInput() (ou ImmAssociateContext no Win32) e informe a área do retângulo (SDL_SetTextInputRect) para que o *IME* (pop-up de acentos ou caracteres asiáticos do sistema operacional) apareça exatamente abaixo do campo. Quando perder o foco, chame SDL_StopTextInput().
2. **Separe eventos de texto de teclas de controle:** SDL_TEXTINPUT preenche keyEv.textInput (já entrega "ã", "Ç", "€" prontos em UTF-8). SDL_KEYDOWN preenche keyEv.keyAction (SDLK_BACKSPACE → kaBackspace, SDLK_LEFT → kaLeft, SDLK_RETURN → kaEnter).
e :focus" query="Crie o script Playwright que identifica elementos com data-input, extrai placeholder, padding e estado :focus via CDP e gera a declaração InteractiveNode em Nim."/>

*User prompt: Mostre como estender o nkTextInput em Nim para suportar seleção de intervalo (selectionStart/selectionEnd), destaque visual azul e atalhos Ctrl+C, Ctrl+V e Ctrl+A.*

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 7/31

Response: Para adicionar **seleção de intervalo** (tanto por arraste do mouse quanto com Shift + Setas), **destaque visual azul** e atalhos **Ctrl+C**, **Ctrl+V**, **Ctrl+X** e **Ctrl+A** ao nkTextInput, o padrão mais limpo e sem bugs de índice é modelar a seleção usando dois ponteiros em caracteres Unicode (*runes*): **selectionAnchor** (onde a seleção começou) e **caretRuneIdx** (onde o cursor está agora). Quando selectionAnchor == caretRuneIdx, não há texto selecionado; quando são diferentes, o intervalo selecionado é sempre min(anchor, caret) ..< max(anchor, caret).

**1. Extensão das Estruturas de Dados (src/contracts/interactive.nim)** Adicione o campo selectionAnchor ao InteractiveNode, a cor de destaque da seleção ao VisualStyle, e os modificadores de teclado (shiftDown, ctrlDown) mais o acesso à área de transferência (*clipboard*) do backend: import std/unicode type VisualStyle* = object bgColor*: Color borderColor*: Color textColor*: Color selectionColor*: Color # Ex: Color(r: 51, g: 122, b: 255, a: 110) borderWidth*: float32 radius*: float32 InteractiveNode* = object id*: string kind*: NodeKind rect*: Rect zOrder*: int32 styleNormal*: VisualStyle styleHover*: VisualStyle styleActive*: VisualStyle styleFocus*: VisualStyle text*: string placeholder*: string placeholderColor*: Color fontSize*: float32 cursorType*: string disabled*: bool # Estado de cursor e seleção (em índices de runes UTF-8) caretRuneIdx*: int selectionAnchor*: int # Início da seleção (igual a caretRuneIdx se vazio) scrollOffsetX*: float32 KeyAction* = enum kaNone kaBackspace kaDelete kaLeft kaRight kaHome kaEnd kaEnter kaTab kaCopy # Ctrl+C kaCut # Ctrl+X kaPaste # Ctrl+V kaSelectAll # Ctrl+A TextInputEvent* = object textInput*: string keyAction*: KeyAction shiftDown*: bool # Indica se Shift está pressionado durante setas/Home/End ctrlDown*: bool # Indica se Ctrl (ou Cmd no macOS) está pressionado # Contrato desacoplado para o clipboard do SO (implementado por SDL2 / Win32 / Wayland) ClipboardOps* = object getText*: proc(): string setText*: proc(text: string)
**2. Funções Auxiliares de Intervalo Selecionado (UTF-8 Seguro)** Essas funções evitam repetir lógica de conversão entre *runes* e *bytes* ao copiar, recortar ou substituir um trecho selecionado: proc runeByteOffset(s: string, targetRune: int): int = var rIdx = 0 var bIdx = 0 while bIdx < s.len and rIdx < targetRune: bIdx += runeLenAt(s, bIdx) inc rIdx return bIdx proc hasSelection*(field: InteractiveNode): bool {.inline.} = field.selectionAnchor != field.caretRuneIdx proc selectionRange*(field: InteractiveNode): tuple[startRune, endRune: int] {.inline.} = if field.selectionAnchor <= field.caretRuneIdx: (field.selectionAnchor, field.caretRuneIdx) else: (field.caretRuneIdx, field.selectionAnchor) proc getSelectedText*(field: InteractiveNode): string = if not field.hasSelection(): return "" let (sRune, eRune) = field.selectionRange() let sByte = runeByteOffset(field.text, sRune) let eByte = runeByteOffset(field.text, eRune) result = field.text[sByte ..< eByte] proc deleteSelection*(field: var InteractiveNode): bool = ## Remove o trecho selecionado e reposiciona o cursor. Retorna true se houve alteração. if not field.hasSelection(): return false let (sRune, eRune) = field.selectionRange() let sByte = runeByteOffset(field.text, sRune) let eByte = runeByteOffset(field.text, eRune) field.text.delete(sByte ..< eByte) field.caretRuneIdx = sRune field.selectionAnchor = sRune return true proc moveCaretTo*(field: var InteractiveNode, newRuneIdx: int, keepSelection: bool) = let clamped = clamp(newRuneIdx, 0, field.text.runeLen) field.caretRuneIdx = clamped if not keepSelection: field.selectionAnchor = clamped
**3. Seleção com Clique e Arraste do Mouse** Quando o usuário pressiona o botão do mouse sobre o nkTextInput, definimos tanto caretRuneIdx quanto selectionAnchor na posição clicada. Enquanto state.mouseDown permanecer verdadeiro com state.activeId == field.id, atualizamos apenas caretRuneIdx, expandindo a seleção em tempo real (inclusive rolando o texto se o mouse sair pela borda esquerda ou direita da caixa): proc runeIndexAtX*( field: InteractiveNode, mouseX: float32,
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 8/31

paddingLeft: float32, measureTextWidth: proc(text: string, fontSize: float32): float32 ): int = let localX = (mouseX-field.rect.x-paddingLeft) + field.scrollOffsetX if localX <= 0.0: return 0 let totalRunes = field.text.runeLen var prevWidth = 0.0'f32 for r in 1 .. totalRunes: let sub = field.text[0 ..< runeByteOffset(field.text, r)] let w = measureTextWidth(sub, field.fontSize) if localX < (prevWidth + w) * 0.5: return r - 1 prevWidth = w return totalRunes proc updateTextMouseSelection*( field: var InteractiveNode, state: UiInputState, paddingLeft: float32, measureTextWidth: proc(text: string, fontSize: float32): float32 ) = if field.kind != nkTextInput or field.disabled: return if state.mouseJustPressed and state.hoveredId == field.id: let idx = runeIndexAtX(field, state.mouseX, paddingLeft, measureTextWidth) field.moveCaretTo(idx, keepSelection = false) elif state.mouseDown and state.activeId == field.id: let idx = runeIndexAtX(field, state.mouseX, paddingLeft, measureTextWidth) field.moveCaretTo(idx, keepSelection = true)

**4. Processamento de Atalhos (Ctrl+C, Ctrl+V, Ctrl+X, Ctrl+A) e Shift + Setas** Na função processTextInput, toda modificação de texto verifica primeiro field.deleteSelection() (se houver texto selecionado, digitar uma letra, apertar Backspace ou colar texto substitui a seleção automaticamente, exatamente como nos editores nativos): proc processTextInput*( nodes: var openArray[InteractiveNode], state: var UiInputState, keyEv: TextInputEvent, clipboard: ClipboardOps, dt: float32 ): seq[UiEvent] = result = @[] if state.focusedId.len == 0: state.caretVisible = false return state.caretBlinkTimer += dt if state.caretBlinkTimer >= 0.53: state.caretBlinkTimer = 0.0 state.caretVisible = not state.caretVisible var idx = -1 for i in 0 .. nodes.high: if nodes[i].id == state.focusedId and nodes[i].kind == nkTextInput and not nodes[i].disabled: idx = i break if idx < 0: return template field: InteractiveNode = nodes[idx] let totalRunes = field.text.runeLen field.caretRuneIdx = clamp(field.caretRuneIdx, 0, totalRunes) field.selectionAnchor = clamp(field.selectionAnchor, 0, totalRunes) var cursorMoved = false var textChanged = false case keyEv.keyAction of kaLeft: if not keyEv.shiftDown and field.hasSelection(): let (sRune, _) = field.selectionRange() field.moveCaretTo(sRune, keepSelection = false) else: field.moveCaretTo(field.caretRuneIdx - 1, keepSelection = keyEv.shiftDown) cursorMoved = true of kaRight: if not keyEv.shiftDown and field.hasSelection(): let (_, eRune) = field.selectionRange() field.moveCaretTo(eRune, keepSelection = false) else: field.moveCaretTo(field.caretRuneIdx + 1, keepSelection = keyEv.shiftDown) cursorMoved = true of kaHome: field.moveCaretTo(0, keepSelection = keyEv.shiftDown) cursorMoved = true of kaEnd: field.moveCaretTo(totalRunes, keepSelection = keyEv.shiftDown) cursorMoved = true of kaSelectAll: # Ctrl+A field.selectionAnchor = 0 field.caretRuneIdx = totalRunes cursorMoved = true of kaCopy: # Ctrl+C let sel = field.getSelectedText() if sel.len > 0 and clipboard.setText != nil: clipboard.setText(sel) of kaCut: # Ctrl+X let sel = field.getSelectedText() if sel.len > 0: if clipboard.setText != nil: clipboard.setText(sel) discard field.deleteSelection() textChanged = true of kaPaste: # Ctrl+V if clipboard.getText != nil: var pasted = clipboard.getText() # Remove quebras de linha em inputs de linha única pasted = pasted.multiReplace([("\r\n", " "), ("\n", " "), ("\r", " ")]) if pasted.len > 0: discard field.deleteSelection() let insertByte = runeByteOffset(field.text, field.caretRuneIdx)
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 9/31

field.text.insert(pasted, insertByte) field.moveCaretTo(field.caretRuneIdx + pasted.runeLen, keepSelection = false) textChanged = true of kaBackspace: if field.deleteSelection(): textChanged = true elif field.caretRuneIdx > 0: let sByte = runeByteOffset(field.text, field.caretRuneIdx - 1) let eByte = runeByteOffset(field.text, field.caretRuneIdx) field.text.delete(sByte ..< eByte) field.moveCaretTo(field.caretRuneIdx - 1, keepSelection = false) textChanged = true of kaDelete: if field.deleteSelection(): textChanged = true elif field.caretRuneIdx < totalRunes: let sByte = runeByteOffset(field.text, field.caretRuneIdx) let eByte = runeByteOffset(field.text, field.caretRuneIdx + 1) field.text.delete(sByte ..< eByte) field.selectionAnchor = field.caretRuneIdx textChanged = true of kaEnter: result.add(UiEvent(kind: evSubmit, targetId: field.id)) of kaTab, kaNone: discard # Inserção normal de texto digitado (substitui seleção se existir) if keyEv.textInput.len > 0: discard field.deleteSelection() let insertByte = runeByteOffset(field.text, field.caretRuneIdx) field.text.insert(keyEv.textInput, insertByte) field.moveCaretTo(field.caretRuneIdx + keyEv.textInput.runeLen, keepSelection = false) textChanged = true if cursorMoved or textChanged: state.caretBlinkTimer = 0.0 state.caretVisible = true if textChanged: result.add(UiEvent(kind: evChange, targetId: field.id))

**5. Renderizando o Destaque Azul Atrás do Texto (DrawCmds)** Na emissão dos comandos de desenho, a ordem das camadas dentro do cmdClipPush é fundamental:
1. **Fundo e borda** do input.
2. **Retângulo azul da seleção** (desenhado *antes* do texto, usando a largura em pixels do início ao fim da seleção).
3. **Texto** propriamente dito.
4. **Cursor piscante** (desenhado apenas se not field.hasSelection() ou na ponta ativa caretRuneIdx).
proc emitTextInputDrawCmds*( field: var InteractiveNode, state: UiInputState, cmds: var seq[DrawCmd], measureTextWidth: proc(text: string, fontSize: float32): float32 ) = let isFocused = (state.focusedId == field.id) let style = if isFocused: field.styleFocus elif state.hoveredId == field.id: field.styleHover else: field.styleNormal let padX = 10.0'f32 let innerW = field.rect.w - (padX * 2.0) cmds.add(DrawCmd( kind: cmdRect, rect: field.rect, color: style.bgColor, radius: style.radius, borderWidth: style.borderWidth )) let caretPrefix = field.text[0 ..< runeByteOffset(field.text, field.caretRuneIdx)] let caretPx = measureTextWidth(caretPrefix, field.fontSize) if caretPx-field.scrollOffsetX > innerW: field.scrollOffsetX = caretPx-innerW elif caretPx-field.scrollOffsetX < 0.0: field.scrollOffsetX = caretPx let contentRect = Rect(x: field.rect.x + padX, y: field.rect.y, w: innerW, h: field.rect.h) cmds.add(DrawCmd(kind: cmdClipPush, clipRect: contentRect)) # Destaque visual azul da seleção (camada abaixo do texto) if isFocused and field.hasSelection(): let (sRune, eRune) = field.selectionRange() let startPx = measureTextWidth(field.text[0 ..< runeByteOffset(field.text, sRune)], field.fontSize) let endPx = measureTextWidth(field.text[0 ..< runeByteOffset(field.text, eRune)], field.fontSize) let selX = contentRect.x + (startPx-field.scrollOffsetX) let selW = max(2.0'f32, endPx-startPx) cmds.add(DrawCmd( kind: cmdRect, rect: Rect(x: selX, y: field.rect.y + 5.0, w: selW, h: field.rect.h - 10.0), color: style.selectionColor, radius: 2.0, borderWidth: 0.0 )) let textY = field.rect.y + (field.rect.h-field.fontSize) * 0.5 if field.text.len > 0: cmds.add(DrawCmd( kind: cmdText, pos: (contentRect.x-field.scrollOffsetX, textY), text: field.text, fontSize: field.fontSize, textColor: style.textColor )) elif field.placeholder.len > 0: cmds.add(DrawCmd( kind: cmdText, pos: (contentRect.x, textY), text: field.placeholder, fontSize: field.fontSize, textColor: field.placeholderColor ))

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 10/31

Programming Languages 12/9/26, 5:08 PM

No adaptador de plataforma (backends/platform_sdl.nim), você conecta os atalhos e o clipboard do SO ao contrato ClipboardOps sem que o núcleo da UI precise importar sdl2:

*(Nota importante no SDL2: quando Ctrl+V ou Ctrl+C é pressionado, o SDL2 dispara apenas SDL_KEYDOWN — ele não gera SDL_TEXTINPUT para combinações com Ctrl, então não há risco de inserir a letra "v" junto*

Response: O esforço total para implementar esse sistema completo — desde o **extrator de HTML/CSS em tempo de build** até o **motor nativo de renderização e widgets em Nim puro** — depende de onde você traça

Em um fluxo de *vibe coding* assistido por LLMs (com contratos claros no AGENTS.md), um protótipo funcional para construir ferramentas reais leva de **2 a 4 semanas de trabalho focado**, dividido em quatro blocos bem

if isFocused and state.caretVisible: let cursorX = contentRect.x + (caretPx-field.scrollOffsetX) cmds.add(DrawCmd( kind: cmdRect, rect: Rect(x: cursorX, y: field.rect.y + 6.0, w: 1.5, h: field.rect.h - 12.0), color: style.textColor, radius: 0.0, borderWidth: 0.0 )) cmds.add(DrawCmd(kind: cmdClipPop))

**6. Mapeamento Rápido no Backend de Janela (ExA SDL2)** # Implementação do contrato ClipboardOps usando SDL2: let sdlClipboard = ClipboardOps( getText: proc(): string = let raw = SDL_GetClipboardText() if raw != nil: result = $raw SDL_free(raw), setText: proc(text: string) = discard SDL_SetClipboardText(text.cstring) ) # No mapeamento de SDL_KEYDOWN: let mods = SDL_GetModState() keyEv.shiftDown = (mods and KMOD_SHIFT) != 0 keyEv.ctrlDown = (mods and (KMOD_CTRL or KMOD_GUI)) != 0 if keyEv.ctrlDown: case event.key.keysym.sym of SDLK_c: keyEv.keyAction = kaCopy of SDLK_x: keyEv.keyAction = kaCut of SDLK_v: keyEv.keyAction = kaPaste of SDLK_a: keyEv.keyAction = kaSelectAll else: discard *com o texto colado).* *User prompt: e qual seria o esforço de implementação deste sistema?* a linha de corte entre o que o extrator faz e o que o Nim gerencia dinamicamente. definidos:
**1. Cronograma e Esforço por Camada (Estimativa Realista)** *(Considerando desenvolvimento incremental no modelo Ship of Theseus, testando cada camada isoladamente)* **Camada do Sistema Escopo Técnico**
**1. Extrator Build-Time (HTML/CSS →**
Script Node/Python com Playwright que abre o HTML Rect, estilos (normal, :hover, :active, :focus) e infere âncoras de em 2 resoluções, extrai **Nim)** redimensionamento (Left, Right, Stretch).

**2. Backend Gráfico e Janela (SDL2 +** Abrir janela, tratar HiDPI, carregar fonte
DrawCmds (retângulos arredondados via shader SDF + texto + TTF, rasterizar atlas de glifos e desenhar glScissor para **OpenGL + stb_truetype)** clip).

**3. Motor de Interação Base (Hit-Test** O código que acabamos de estruturar: clique, hover, foco, seleção UTF-8 com **+ Button + TextInput)**
mouse/Shift, cursor piscante e clipboard (Ctrl+C/V).

**4. Componentes Dinâmicos**
Itens que não podem ser totalmente "assados" no build porque o volume de dados **Essenciais (VirtualList,** muda em tempo de execução (listas de arquivos, tabelas, menus suspensos). **ScrollBar, Dropdown)**

**2. Onde Está o "Gargalo Oculto" (E Como Evitá-lo)** você tentar cobrir todos os casos extremos da W3C, o extrator vira um projeto infinito. Para manter o esforço dentro de **2 a 3 semanas**, adote estas três restrições pragmáticas no seu AGENTS.md: radius, color, font-size, padding, display: flex e display: grid.
3. **Apenas 4 Primitivas Interativas no Dia 1:** data-panel (retângulos e textos estáticos) data-id (botões, abas e itens clicáveis) data-input (campos de texto de linha única) data-viewport (caixas vazias onde o Nim desenha listas virtuais, árvores de arquivos ou canvas 2D/CAD)
**3. Comparação de Esforço vs. Alternativas**
**Abordagem Tempo até o 1º App Real Manutenção a Longo Prazo** **Extrator HTML/CSS + Engine 2D em Nim ~2 a 3 semanas Baixa** **nim-seaqt (Bindings Qt6 prontos) ~2 a 4 dias Média** **Port Completo do Qt em Nim Puro ~6 a 12+ meses Alta** **Nim + WebView Direto ~1 a 2 dias Muito Baixa**

**Veredito Prático**

**Esforço** **Estimado Complexidade & Riscos Principais**

**~2 a 4 dias** **Baixa.** estilos computados prontos; o maior cuidado é filtrar elementos invisíveis O Playwright e o Chrome DevTools Protocol já entregam todos os ou decorativos redundantes.

**~3 a 5 dias** **Média.** arredondados exige precisão matemática, mas é um código fechado que Implementar o *glyph atlas* e o shader de retângulos você escreve uma vez e nunca mais mexe. **~2 a 3 dias Baixa a Média.** Como você já tem o contrato em Nim puro, é fácil validar com testes unitários sem abrir janela. **Média a Alta.** É aqui que mora a maior parte do trabalho contínuo: **~5 a 10 dias** calcular barras de rolagem, recortar itens visíveis e gerenciar sobreposição (z-order) de pop-ups.

arquivo ui_generated.nim."/>

*User prompt: como implementar isso sem usar python?*

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1)

**Resultado Final (Disco / RAM)** **~1 MB** / **~10–15 MB RAM** *preview* e DLLs do Qt) **~30–45 MB** / **~35–60 MB RAM** **~1–2 MB** / **~15–25 MB RAM** **~1 MB** / **~90–150 MB RAM**

11/31

O maior erro ao construir essa arquitetura é tentar fazer o extrator HTML/CSS suportar **100% do CSS moderno** (sombras múltiplas complexas, gradientes angulares, tabelas dinâmicas dentro de Flexbox aninhado). Se

1. **Vocabulário CSS Restrito ("Subset de UI"):** Nos templates HTML usados para gerar telas, utilize apenas propriedades que mapeiam 1-para-1 para o seu DrawCmd: background-color, border, border-
2. **Responsividade por Âncoras Simples:** Em vez de tentar reimplementar o algoritmo de reflow do CSS em Nim, faça o extrator rodar o HTML em **duas resoluções** (ex: 1000×700 e 1200×800). Comparando o x, y, w, h de cada data-id nas duas execuções, o script descobre matematicamente quais bordas são fixas e quais esticam (deltaX, deltaW), gerando fórmulas lineares triviais em Nim.
Não tente mapear <select>, <input type="date"> ou <table sortable> nativos do HTML. Mapeie apenas:

(código 100% seu, sem dependências C++ pesadas) (depende das atualizações da API (milhares de classes, layouts e temas para manter)

Esse sistema híbrido (**HTML/CSS compilado no build → DrawCmds em Nim puro**) é provavelmente o **ponto doce (*sweet spot*)** de todo o espectro que discutimos: exige uma fração mínima do esforço de portar um toolkit como o Qt, aproveita a facilidade dos LLMs para desenhar interfaces em HTML/CSS e entrega um executável final minúsculo e instantâneo sem nenhum navegador embarcado. código Nim)" query="Crie o script completo em Node.js com Playwright que abre um arquivo HTML em duas resoluções, extrai estilos normal/:hover/:active/:focus, calcula as âncoras de redimensionamento e emite o

Response: Para implementar todo o pipeline do **nim-shapeshifter** sem depender de Python em nenhuma etapa, existem **dois caminhos**: manter o extrator de build em **Node.js puro (já previsto na especificação)** ou eliminar até o Node.js e fazer o **extrator em 100% Nim puro** invocando o Chrome/Edge instalado no sistema operacional via **Chrome DevTools Protocol (CDP) + WebSocket**. **Opção 1: Zero Python, Apenas Nim + Node.js (extract.mjs) — Mais Rápido para o MVP** Na arquitetura do nim-shapeshifter, o extrator (tools/extractor/extract.mjs) já é escrito em **JavaScript ES Module (Node.js)** com Playwright, sem nenhuma linha de Python:

1. **Tempo de build:** node tools/extractor/extract.mjs ui/main.html build/main.ssir.json
2. **Tempo de compilação e execução:** nim c -d:release src/app/main.nim
**Opção 2: 100% Nim Puro (Zero Python e Zero Node.js) via CDP Direto** Se você quiser que **toda a toolchain** (tanto o extrator de HTML/CSS quanto o motor desktop final) seja um único binário compilado em **Nim**, você não precisa do Playwright: o próprio **Google Chrome, Chromium ou** **Microsoft Edge** já instalado no Windows/Linux aceita a flag --remote-debugging-port=9222 --headless e fala **Chrome DevTools Protocol (CDP)** via WebSocket local (ws://127.0.0.1:9222). **Como funciona o fluxo em Nim puro (tools/extractor.nim)**

1. **Inicia o navegador headless via std/osproc:** Lança chrome / msedge / chromium com --headless=new --remote-debugging-port=9222 --user-data-dir=... file:///caminho/ui/main.html.
2. **Obtém a URL WebSocket da aba (std/httpclient + std/json):** Faz um GET [http://127.0.0.1:9222/json](http://127.0.0.1:9222/json) e lê o campo "webSocketDebuggerUrl".
3. **Executa comandos CDP via WebSocket (ws):** Envia JSONs simples pelo socket: Emulation.setDeviceMetricsOverride (width: 1000, height: 700) → mede *R*1. DOM.getDocument + CSS.forcePseudoState (["hover"], ["active"], ["focus"]) + Runtime.evaluate (getBoundingClientRect() e getComputedStyle()). Emulation.setDeviceMetricsOverride (width: 1200, height: 800) → mede *R*2 e calcula as âncoras (*ax*, *ay*, *aw*, *ah*).
4. **Grava build/main.ssir.json e mata o processo filho.**
**Esqueleto do Extrator 100% Nim (tools/extractor.nim)** import std/[os, osproc, httpclient, json, strformat, times] # Requer apenas um cliente WebSocket leve em Nim (ex: nimble install ws) import ws, std/asyncdispatch proc waitForDebuggerUrl(port: int, timeoutMs = 5000): string = let client = newHttpClient() defer: client.close() let deadline = epochTime() + float(timeoutMs) / 1000.0 while epochTime() < deadline: try: let body = client.getContent(fmt"[http://127.0.0.1:{port}/json"](http://127.0.0.1:{port}/json")) let tabs = parseJson(body) for tab in tabs: if tab.hasKey("webSocketDebuggerUrl") and tab["type"].getStr() == "page": return tab["webSocketDebuggerUrl"].getStr() except CatchableError: sleep(50) raise newException(IOError, "Timeout aguardando Chrome/Edge DevTools na porta " & $port) proc sendCdp(socket: WebSocket, id: int, methodName: string, params: JsonNode): Future[JsonNode] {.async.} = let payload = %*{"id": id, "method": methodName, "params": params} await socket.send($payload) while true: let msg = parseJson(await socket.receiveStrPacket()) if msg.hasKey("id") and msg["id"].getInt() == id: return msg["result"] proc extractLayoutNim(browserBin, htmlPath, outJsonPath: string) {.async.} = let port = 9222 let absHtml = "file://" & absolutePath(htmlPath) let tmpProfile = getTempDir() / "ss_cdp_profile" createDir(tmpProfile) let procHandle = startProcess( browserBin, args = @[ "--headless=new", fmt"--remote-debugging-port={port}", fmt"--user-data-dir={tmpProfile}", "--no-first-run", "--disable-gpu", absHtml], options = {poUsePath} ) defer: procHandle.terminate() discard procHandle.waitForExit() let wsUrl = waitForDebuggerUrl(port) let socket = await newWebSocket(wsUrl) defer: socket.close() discard await sendCdp(socket, 1, "DOM.enable", %*{}) discard await sendCdp(socket, 2, "CSS.enable", %*{}) # 1. Redimensiona para R1 (1000x700) discard await sendCdp(socket, 3, "Emulation.setDeviceMetricsOverride", %*{ "width": 1000, "height": 700, "deviceScaleFactor": 1, "mobile": false }) # 2. Avalia JS na página para extrair nós data-id, data-input, data-panel, data-viewport let evalR1 = await sendCdp(socket, 4, "Runtime.evaluate", %*{ "expression": """JSON.stringify(Array.from(document.querySelectorAll('[data-id],[data-input],[data-panel],[data-viewport]')).map(el => { const r = el.getBoundingClientRect(); return { id: el.dataset.id || el.dataset.input || el.dataset.panel || el.dataset.viewport, x: r.x, y: r.y, w: r.width, h: r.height }; }))""", "returnByValue": true }) # 3. Redimensiona para R2 (1200x800), mede novamente, calcula âncoras e salva outJsonPath writeFile(outJsonPath, evalR1["result"]["value"].getStr()) when isMainModule: # No Windows pode apontar para "msedge" ou "chrome"; no Linux "chromium" ou "google-chrome" waitFor extractLayoutNim("chromium", "ui/main.html", "build/main.ssir.json") **Comparativo das Duas Abordagens Sem Python**

**Critério Nim + Node.js (extract.mjs) 100% Nim (tools/extractor.nim)** **Dependências de Build** Nim + Node.js + Playwright **Apenas Nim** + Chrome/Edge já instalado no sistema **Tempo para Implementar o Extrator** ~1 dia (Playwright já gerencia espera de fontes e CDP) ~2–3 dias (gerenciar ciclo de vida do processo do navegador + WebSocket CDP) **Binário Final do Usuário Idêntico** (~1 MB em Nim puro, zero Node, zero Python, zero navegador) **Idêntico** (~1 MB em Nim puro)

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 12/31

*(Observação: o arquivo .zip com toda a documentação completa em inglês para o nim-shapeshifter já estava em construção quando você enviou esta pergunta — se quiser, posso concluir e exportar o .zip agora* *já incluindo o módulo tools/extractor.nim 100% em Nim puro para eliminar até o Node.js).*

*User prompt: - Gere um .zip disponível para meu download contendo toda a documentação necessária para implementação completa deste projeto-Será um projeto feito por LLMs para uso por LLMs, mas compreensível* *por humanos mesmo com pouco conhecimento de programação-O MVP deverá ser o mais rápido possível, usando compilação estrita, onde alertas são erros e todas as normas de padronização para que qualquer* *agente avançado seja capaz de dar continuidade ao projeto em longo prazo, com visão de futuro de paridade total com webview, porém gerando binários em Nim puro compilável-A arquitetura do sistema deve ser de tal* *forma que, no futuro, a ferramenta poderá ser implementada para qualquer linguagem de programação-Ferramenta de extração totalmente em Nim usando chrome ou chromium-O projeto se chamará shapeshifter (no* *futuro com flags -nim, -rust, -py, etc)* **Response: CLI Vision (Target Flags)** # 1. Extract HTML/CSS layout + pseudo-states into universal IR using Chrome/Chromium shapeshifter extract ui/main.html -o build/main.ssir.json # 2. Validate IR against formal JSON Schema shapeshifter validate build/main.ssir.json # 3. Build native executable for Nim (MVP flagship target) shapeshifter build -nim --release # 4. Run full headless unit + universal conformance suite shapeshifter check -nim # 5. Future clean-room native targets (zero bindings, identical IR & conformance) shapeshifter build -rust --release shapeshifter build -odin --release shapeshifter build -go --release shapeshifter build -py --bundle **Target Footprint & Performance Budgets (MVP -nim)**

**Metric shapeshifter -nim Target Typical WebView2 / Electron** **Executable Size (Release, stripped) 0.8 MB – 2.0 MB** 1–3 MB (OS WebView2) / 100+ MB (Electron) **Idle RAM (Typical Desktop Utility) 10 MB – 20 MB** 90 – 280 MB **Cold Startup Time < 40 ms** 150 – 800 ms **Idle CPU Usage < 0.5% (event-driven sleep)** 1 – 5% background processes **Runtime Browser / Node / Python None (0%)** Required

**Documentation Map** **For Non-Programmers & Operators (Start Here)** <u>docs/00_NON_CODER_GUIDE.md</u> — Plain-English guide: install tools, 5 commands, 5 HTML magic tags, LLM workflow, and error rescue prompts. <u>docs/01_GLOSSARY.md</u> — Every technical term translated into plain English + exact engineering meaning. <u>prompts/PROMPT_PLAYBOOK.md</u> — Ready-to-paste LLM prompt sequence to build the entire MVP from scratch. **AI Agent Governance & Engineering Standards** <u>AGENTS.md</u> — **Mandatory constitution for every AI coding agent** before touching any file. <u>CONTRIBUTING_LLM.md</u> — Long-term LLM maintenance discipline, context budgets, and verification gates. <u>PROGRESS.md.template</u> — Stateless session handoff template for multi-session LLM continuity. <u>nim.cfg</u> — Strict Nim 2.x compiler configuration (--warningAsError:on, ORC, LTO stripping). <u>shapeshifter.nimble.template</u> — Standardized build/test/extract commands. **Complete Technical Specifications** <u>docs/02_ARCHITECTURE.md</u> — Layered Ship-of-Theseus architecture, CLI routing, frame lifecycle, and HiDPI strategy. <u>docs/03_STRICT_COMPILATION_AND_QUALITY.md</u> — Strict Nim 2.x compiler flags, zero-warning rules, and automated CI gates. <u>docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md</u> — 100% pure-Nim Chrome/Chromium CDP + WebSocket extractor and 2-resolution anchor solver math. <u>docs/05_INTERACTION_AND_TEXT_ENGINE.md</u> — Hit-testing, state machine, UTF-8 rune editing, selection, clipboard, IME, and VirtualList. <u>docs/06_RENDERER_AND_PLATFORM_SPEC.md</u> — DrawCmd contract, OpenGL 3.3 SDF rounded-rect shaders, stb_truetype glyph atlas, and platform backend swaps. <u>docs/07_I18N_AND_L10N_SPEC.md</u> — Runtime localization catalogs, interpolation, pluralization, overflow policies, and RTL/BiDi roadmap. <u>docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md</u> — Fastest path from zero to working MVP (Phases 0–6) with strict acceptance criteria. <u>docs/09_WEBVIEW_PARITY_VISION.md</u> — Long-term post-MVP roadmap (Phases 7–12) toward full WebView parity in pure compiled Nim. <u>docs/10_MULTI_LANGUAGE_TARGET_SPEC.md</u> — Architecture for -nim, -rust, -py, -go, -odin, -zig with zero bindings. <u>docs/11_TESTING_AND_CONFORMANCE.md</u> — Headless test pyramid and universal conformance suite runner. <u>docs/12_TROUBLESHOOTING_AND_FAQ.md</u> — Exact plain-English solutions to common setup, browser, compiler, and GPU issues. **Machine-Verifiable Specifications, ADRs & Starter Templates** <u>spec/</u> — Formal JSON Schemas (ir_schema_v1.json, draw_cmd_schema_v1.json, i18n_catalog_schema_v1.json), CSS allowlist, and golden conformance vectors. <u>adr/</u> — Six Architecture Decision Records locking in non-negotiable choices. <u>templates/</u> — Reference strict Nim contracts, pure-Nim CDP extractor skeleton, starter HTML/CSS UI, and en-US / pt-BR locale catalogs. """) write_file("AGENTS.md", """

## AGENTS.md — Master AI Coding Agent Constitution for shapeshifter

**MANDATORY DIRECTIVE**: Read this entire document before designing, editing, or generating any code. Every rule here is enforced as a hard build/review failure.

**1. Mission, Product Identity & Operator Profile** You are developing **shapeshifter** — a build-time baked HTML/CSS desktop UI compiler and pure native engine whose flagship target is **Nim 2.x** (-nim), architected for future clean-room targets (-rust, -go, -odin, - zig, -py, -c) with **zero cross-language bindings**, and evolving long-term toward **full WebView feature parity in pure compiled Nim binaries**. **Operator Profile**: The human project owner may have little or no computer science or programming background. **Never** leave TODO, unimplemented, stubs, or half-wired code for the human to finish. **Never** dump raw compiler stack traces on the human without fixing them first. **Always** run verification commands (nimble check / nimble build) after every edit and confirm **0 warnings, 0 errors, 100% tests passing** before replying. **Always** summarize your work in plain, jargon-free English (or the user's conversation language) with the exact single command to run or test.
**2. The 12 Non-Negotiable Architecture Invariants**
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 13/31

1. **Zero Browser / Zero WebView at Runtime**: Never embed Chromium, WebView2, WebKitGTK, CEF, QuickJS, or an HTML parser in the runtime binary. All browser interaction happens **exclusively at build time** inside tools/extractor/.
2. **100% Pure Nim Build Toolchain (Zero Python, Zero Node.js)**: Do **NOT** introduce Python scripts, Node.js scripts, package.json, Playwright, or Puppeteer. The HTML/CSS layout extractor (tools/extractor/) MUST be written in **pure Nim 2.x**, launching the user's locally installed Chrome, Chromium, or Edge binary (--headless=new --remote- debugging-port=...) and speaking **Chrome DevTools Protocol (CDP)** over a minimal RFC 6455 WebSocket client in Nim.
3. **Strict Compilation — Warnings Are Fatal Errors**: nim.cfg enforces --warnings:on and --warningAsError:on. **NEVER** disable --warningAsError:on globally or in nimble tasks. **NEVER** use {.push warning[...]: off.} inside src/contracts/, src/core/, or tools/extractor/. Only inside src/backends/ (C FFI wrappers for SDL2/OpenGL/stb_truetype) may a single narrowly scoped {.push warning[SpecificName]: off.} ... {.pop.} block be used, with a mandatory 1- line justification comment.
4. **Ship-of-Theseus Layer Isolation**: src/contracts/ — Pure value types (object, enum) matching spec/*.json. Zero imports of core, backends, app, os, osproc, or C FFI. src/core/ — Pure deterministic engine (IR loader, Anchor Solver, Interaction, UTF-8 Text Input, VirtualList, i18n, DrawCmd Builder). Zero imports of SDL2, OpenGL, windowing, or OS APIs. Must compile and pass 100% of unit and conformance tests **headlessly**. src/backends/ — Isolated C FFI adapters (platform_sdl.nim, render_gl.nim, font_stb.nim). Imports contracts ONLY. src/cli/ & tools/extractor/ — Build-time CLI (shapeshifter extract|validate|build|check) supporting --target=<lang> / -nim flags and invoking Chrome/Chromium CDP. src/app/ — Thin application glue connecting core + backends + user event handlers.
5. **Zero-Bindings Cross-Language Parity**: Every core algorithm (anchor inference/evaluation, hit-testing, UTF-8 text editing, i18n lookup/pluralization/overflow, DrawCmd emission) must strictly obey spec/*.json and pass spec/conformance/*.json. Never rely on Nim-only magic (e.g., hidden global state or undocumented binary formats) as the source of truth; .ssir.json is the universal contract across -nim, -rust, -py, -go, -odin, -zig. When changing core behavior: **update spec/ and spec/conformance/*.json FIRST**, then update Nim code.
6. **UTF-8 Rune Safety Everywhere**: All text indices (caretRuneIdx, selectionAnchor, word boundaries, ellipsis truncation) operate on **Unicode code points (runes)** via std/unicode, never raw UTF-8 byte offsets. Every text routine must be tested with multi-byte strings ("ação", "coração", "über", "€100", "日本語").
7. **i18n-First Architecture**: Every visible label and placeholder supports data-i18n / data-i18n-placeholder resolved at runtime from locales/<bcp47>.json, with fallback (activeLocale -> fallbackLocale -> embeddedHtmlText -> rawKey) and runtime overflow handling (ellipsis, clip, shrink).
8. **Deterministic, Allocation-Disciplined Core**: Never read wall-clock time (epochTime(), now()) inside src/core/; pass explicit dt: float32 so every frame transition is 100% reproducible in tests. Reuse per-frame buffers (cmds.setLen(0), events.setLen(0)) to keep steady-state heap allocations near zero.
9. **Fixed-Width Contract Numerics**: All types in src/contracts/ MUST use fixed-width primitives (float32, int32, uint8, uint32, bool, string) so numeric behavior matches Rust/Go/Odin/Zig identically across 32/64-bit platforms.
10. **Context-Hygiene File Size Limit**: Keep every .nim source file **under 350 lines** (hard ceiling: 450 lines). Split large subsystems cleanly by responsibility so future LLM sessions maintain 100% accuracy without context truncation.
11. **Exhaustive Enums & Explicit Field Construction**: Never use else: discard on core enum case statements (NodeKind, DrawCmdKind, UiEventKind, KeyAction, OverflowPolicy, TargetLang). Every variant must be handled explicitly so the compiler catches missing branches whenever a spec evolves. Construct contract objects using named fields (Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)).
12. **Respect Settled ADRs**: Read adr/ADR-001 through adr/ADR-006 before proposing architectural changes. Never overturn a settled ADR without explicit human approval and a superseding ADR file.
**3. Repository Directory Structure & Dependency Rules** shapeshifter/ ├── nim.cfg # Strict Nim 2.x compiler rules (warnings == errors) ├── shapeshifter.nimble # Standardized tasks (extract, test, conformance, check, dev, release) ├── AGENTS.md # This constitution ├── PROGRESS.md # Concise session handoff (< 80 lines) ├── adr/ # Architecture Decision Records ├── docs/ # Human & LLM specifications (00..12) ├── spec/ # Language-agnostic schemas & golden conformance vectors ├── prompts/ # Copy-paste LLM prompt recipes ├── ui/ # User HTML/CSS screens (e.g., ui/main.html) ├── locales/ # Runtime i18n JSON catalogs (en-US.json, pt-BR.json, ...) ├── vendor/ # Pinned single-header C files (stb_truetype.h + LICENSE) ├── tools/ │ └── extractor/ # 100% Pure Nim Chrome/Chromium CDP extractor + IR validator │ ├── browser_detect.nim # Locates Chrome/Chromium/Edge on Linux/Windows/macOS │ ├── ws_client.nim # Minimal RFC 6455 WebSocket client over std/net (zero external deps!) │ ├── cdp_session.nim # JSON-RPC 2.0 over WebSocket for CDP commands │ ├── anchor_infer.nim # 2-resolution linear anchor inference & fraction snapping │ ├── ir_validator.nim # Validates generated IR against spec/ir_schema_v1.json rules │ └── extractor_main.nim # End-to-end HTML -> .ssir.json orchestrator ├── src/ │ ├── cli/ │ │ └── shapeshifter_cli.nim # Unified CLI (`shapeshifter extract|validate|build|check -nim`) │ ├── contracts/ # Layer 1: Pure value types (ZERO external/OS imports) │ │ ├── geometry.nim # Rect, Color, EdgeInsets, AnchorSpec │ │ ├── style.nim # VisualStyle, OverflowPolicy, CursorKind │ │ ├── nodes.nim # NodeKind, InteractiveNode, ScreenIR │ │ ├── events.nim # UiEventKind, UiEvent, KeyAction, TextInputEvent, UiInputState │ │ ├── draw_cmd.nim # DrawCmdKind, DrawCmd │ │ ├── i18n_types.nim # LocaleCatalog, PluralRule, TextMeasurer, ClipboardOps │ │ └── target_types.nim # TargetLang (tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig) │ ├── core/ # Layer 2: Pure deterministic engine (ZERO OS/GPU/C imports) │ │ ├── ir_loader.nim # Parses & validates .ssir.json into ScreenIR │ │ ├── anchor_solver.nim # Evaluates linear anchors on window resize │ │ ├── i18n.nim # Catalog resolution, {var} interpolation, pluralization, overflow │ │ ├── interaction.nim # Reverse Z-order hit-testing, hover/active/focus state machine │ │ ├── text_utf8.nim # UTF-8 rune helpers (runeByteOffset, word boundaries) │ │ ├── text_input.nim # Caret, selection, Ctrl+C/V/X/A, Shift+Arrows, mouse drag │ │ ├── virtual_list.nim # O(visible) scrolling viewport + scrollbar math │ │ ├── draw_builder.nim # Converts nodes + state + i18n -> seq[DrawCmd] │ │ └── codegen_nim.nim # Optional compile-time IR-to-Nim static embedding helper │ ├── backends/ # Layer 3: Swappable OS/GPU adapters (ONLY layer with C FFI) │ │ ├── platform_sdl.nim # SDL2 window, HiDPI, event loop, IME, cursor, clipboard │ │ ├── render_gl.nim # OpenGL 3.3 Core SDF rounded-rect & quad batch renderer │ │ └── font_stb.nim # stb_truetype dynamic R8 glyph atlas + TextMeasurer │ └── app/ # Layer 4: Demo / user application entry point │ └── main.nim
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 14/31

└── tests/ ├── test_all.nim # Runs all unit tests headlessly ├── test_conformance.nim # Runs all spec/conformance/*.json vectors headlessly └── mocks/ # Mock TextMeasurer (monospace 8px/rune) & Mock ClipboardOps

**4. Nim 2.x Anti-Hallucination Checklist (Read Before Coding)**
1. Always import stdlib modules with the std/ prefix: import std/[unicode, json, tables, strutils, math, os, osproc, net, base64, sha1].
2. Never use bare except:; always write except CatchableError as e: or a specific exception (IOError, JsonParsingError, OSError).
3. Never shadow result with a local variable named result.
4. Always initialize var variables before reading (required by --warning[Uninit]:on and --warning[ProveInit]:on).
5. Never implicitly convert int <-> int32 or float <-> float32; always cast explicitly (int32(x), float32(y)).
6. For UTF-8 deletion in Nim 2.x, use s.delete(startByte ..< endByte) (half-open slice ..<, never inclusive .. with endByte).
7. Always clean up C pointers returned by SDL2 (e.g., SDL_free(raw) after SDL_GetClipboardText()).
8. Always terminate child Chrome/Chromium processes in defer: (and clean up temporary --user-data-dir directories) so failed extractions never leave zombie browser processes running.
**5. Mandatory 6-Step Execution Loop for Every Task**
1. **Read Spec & Progress**: Read PROGRESS.md and the exact docs/ + spec/ files for the current task.
2. **Plan Small Scope**: Touch at most 3–5 files per atomic step. Verify no file exceeds 350 LOC.
3. **Write Tests First (or Alongside)**: Cover normal cases, boundary values, empty inputs, and multi-byte UTF-8 ("ação").
4. **Implement Under Strict Mode**: Follow all 12 invariants above.
5. **Run Full Verification Gate**: nimble check (unit tests + conformance tests) Verify layer isolation: zero sdl/opengl/importc inside src/contracts/ and src/core/. Confirm **0 warnings, 0 errors**.
6. **Update PROGRESS.md & Report Plainly**: Summarize what was built in plain language, confirm *"0 warnings, 0 errors, X/X tests passed"*, and name the exact next milestone. """)
write_file("CONTRIBUTING_LLM.md", """

## Long-Term LLM-Driven Maintenance Protocol

shapeshifter is engineered so that **any** advanced AI coding agent (today or years from now) can safely pick up the repository, understand the full design in minutes, add features toward WebView parity, or port the engine to a new language target (-rust, -py, -go, -odin, -zig) without architectural decay.

**1. Anti-Entropy Rules (How to Keep Code Healthy Forever)**
**1.1 The 350-Line Module Ceiling** Target size: **120–300 lines** per .nim file. Hard limit: **450 lines**. Whenever a module grows past 350 lines, split it along a clean data boundary before adding new features. Small modules guarantee that an AI agent can read the full file + its contract + its test in a single prompt with 100% precision.
**1.2 Hierarchy of Truth (Spec Beats Code)** When code and documentation disagree, resolve according to this strict hierarchy:
1. adr/ADR-*.md (Immutable rationale unless superseded by a new ADR)
2. spec/*.json & spec/conformance/*.json (Machine-verifiable ground truth)
3. docs/*.md (Detailed engineering specifications)
4. src/ & tools/ (Target implementation)
Never "fix" a failing conformance test by weakening the test JSON unless the specification itself was formally updated and approved by the human owner.

**1.3 Stateless Session Handoffs (PROGRESS.md)** At the end of every agent session, rewrite PROGRESS.md (strictly under 80 lines) with: Active Phase & Milestone Completed Deliverables (bulleted) Verified Quality Gate status (date, Nim version, warning count = 0, test count) Known Issues / Deferred Items Single Next Atomic Task
**2. Atomic Vertical Slicing** Break every request into atomic, verifiable slices. Each slice must leave main compiling cleanly with 0 warnings and 100% passing tests.
**Too Big (High Risk) Properly Sliced (Zero-Drift)** Slice 1: browser_detect.nim (finds Chrome/Chromium/Edge + unit tests).

"Build the whole CDP extractor." Slice 2: ws_client.nim (minimal RFC 6455 client + frame round-trip tests).

Slice 3: cdp_session.nim + anchor_infer.nim (2-res extraction + schema validation). Slice 1: Add boxShadow to spec/ir_schema_v1.json & draw_cmd_schema_v1.json.

"Add full CSS support." Slice 2: Extract box-shadow in tools/extractor/.

Slice 3: Render SDF drop shadow in src/backends/render_gl.nim.

**3. Mandatory Pre-Completion Checklist (Gate)** Every agent PR or milestone commit MUST verify all 6 gates:
1. **Strict Compiler Gate**: nim c compiles with nim.cfg (--warningAsError:on) -> **0 warnings, 0 errors**.
2. **Headless Unit Test Gate**: nimble test passes 100% without a GPU or display server.
3. **Universal Conformance Gate**: nimble conformance passes 100% of spec/conformance/*.json.
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 15/31

4. **Layer Boundary Audit**: src/contracts/ and src/core/ contain zero OS/SDL/OpenGL/importc references.
5. **Zero-Node / Zero-Python Audit**: Repository contains zero runtime or build dependencies on Node.js or Python.
6. **Binary Budget Audit** *(at phase milestones)*: nimble release produces a stripped binary under **2.0 MB** (MVP target).
**4. Regression & Bug-Fix Discipline**
1. Write a minimal failing headless test (in tests/ or spec/conformance/) reproducing the bug.
2. Run nimble check and confirm the new test fails for the exact reported reason.
3. Fix the root cause cleanly without bypassing strict warnings.
4. Re-run nimble check and confirm 100% green. """)
write_file("PROGRESS.md.template", """

## PROGRESS.md — Session Handoff State

Copy this file to PROGRESS.md when initializing the repo. Keep under 80 lines. Update at the end of every LLM session. **Project**: shapeshifter (Flagship Target: -nim) **Current Phase**: Phase 0 — Bootstrap & Strict Foundation **Last Verified Nim Version**: Nim 2.x.x **Quality Gate Status**: [] nimble test | [] nimble conformance | [] 0 warnings | [] release < 2 MB **Completed Milestones** [] Phase 0: Repository layout, nim.cfg, shapeshifter.nimble, pure src/contracts/ [] Phase 1: Pure-Nim Chrome/Chromium CDP extractor (tools/extractor/) + IR validator [] Phase 2: Pure headless core (ir_loader, anchor_solver, i18n, interaction, text_input, virtual_list, draw_builder) + 100% conformance [] Phase 3: Backends (platform_sdl.nim, render_gl.nim SDF shaders, font_stb.nim) [] Phase 4: Unified shapeshifter CLI (extract, validate, build -nim, check) + demo app [] Phase 5: Polish, HiDPI, IME, clipboard, UTF-8 stress test, release binary < 2 MB [] Phase 6: MVP Sign-Off & Tag v0.1.0 **Active Blockers / Notes** None yet. **Exact Next Atomic Task** Execute prompts/01_prompt_phase0_bootstrap.md to initialize folders, copy nim.cfg, create src/contracts/, and pass the first strict compile check. """) write_file("nim.cfg", """

## ==============================================================================

## shapeshifter — Strict Nim 2.x Compiler Configuration

## Policy: Zero warnings tolerated. Every warning is a hard compilation error.

## ==============================================================================

## --- Deterministic Memory Management & Threading ---

--mm:orc --threads:on --deepcopy:on

## --- Search Paths ---

--path:"src" --path:"tools"

## --- Strict Warnings Policy (Warnings == Errors) ---

--warnings:on --warningAsError:on

## High-signal diagnostics specifically valuable for long-term LLM maintenance

--warning[UnusedImport]:on --warning[UnusedModule]:on --warning[DuplicateModuleImport]:on --warning[BareExcept]:on --warning[CStringConv]:on --warning[Deprecated]:on --warning[Effect]:on -- warning[HoleEnumConv]:on --warning[AnyEnumConv]:on --warning[ImplicitDefaultValue]:on --warning[InheritFromException]:on --warning[ObservableStores]:on --warning[ProveField]:on --warning[ProveInit]:on -- warning[ResultShadowed]:on --warning[Uninit]:on --warning[UnsafeDefault]:on --warning[UnsafeSetLen]:on

## Actionable hints only

--hints:on --hint[Processing]:off --hint[CC]:off --hint[Link]:off --hint[Conf]:off --hint[SuccessX]:on --hint[Performance]:on --hint[XDeclaredButNotUsed]:on

## --- Debug / Development Profile (Default) ---

@if not release: --checks:on --assertions:on --stacktrace:on --linetrace:on --debuginfo:on --opt:none @end

## --- Release Profile (-d:release) ---

@if release: --opt:size --checks:off --assertions:off --stacktrace:off --linetrace:off --define:strip @if gcc or clang: --passC:"-ffunction-sections -fdata-sections -flto" --passL:"-Wl,--gc-sections -flto -s" @end @end

## --- Platform Defaults ---

@if windows: --define:windows @if release and defined(shapeshifterGui): --app:gui @end @end @if linux: --define:linux @end @if macosx: --define:macosx @end """) write_file("shapeshifter.nimble.template", """

## Package

version = "0.1.0" author = "shapeshifter contributors" description = "Build-time HTML/CSS to native desktop UI compiler & engine (100% pure Nim toolchain, multi-target architecture)" license = "MIT" srcDir = "src" bin = @["cli/shapeshifter_cli"] binDir = "build/bin"

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 16/31

## Zero external Nimble dependencies required for MVP core & extractor!

## (Uses Nim 2.x standard library + pinned vendor/stb_truetype.h + system SDL2/OpenGL)

requires "nim >= 2.0.0"

## ==============================================================================

## Standardized Tasks (Human & LLM Agent Interface)

## ==============================================================================

task build_cli, "Compile the unified shapeshifter CLI (includes pure-Nim Chrome CDP extractor)": exec "nim c -o:build/bin/shapeshifter src/cli/shapeshifter_cli.nim" task extract, "Bake ui/main.html into build/main.ssir.json using pure-Nim Chrome/Chromium CDP extractor": exec "nimble build_cli" exec "build/bin/shapeshifter extract ui/main.html -o build/main.ssir.json" exec "build/bin/shapeshifter validate build/main.ssir.json" task test, "Run all headless unit tests under strict --warningAsError:on": exec "nim c -r tests/test_all.nim" task conformance, "Run universal language-agnostic spec conformance suite": exec "nim c -r tests/test_conformance.nim" task check, "Run complete automated quality gate (unit + conformance + boundary check)": exec "nimble test" exec "nimble conformance" task dev, "Extract HTML/CSS, verify all tests, and launch native Nim app (debug)": exec "nimble extract" exec "nimble check" exec "nim c -r src/app/main.nim" task release, "Extract HTML/CSS, verify all tests, and build stripped single-binary release (-nim)": exec "nimble extract" exec "nimble check" exec "nim c -d:release -d:shapeshifterGui -o:build/bin/shapeshifter_app src/app/main.nim" """) print("Chunk 1 complete: Root files generated.")

```text?code_stdout&code_event_index=1 Chunk 1 complete: Root files generated.

**Dependency Enforcement Matrix**

|Directory|Permitted Imports|Strictly Forbidden Imports|
|---|---|---|
|src/contracts/|None (or std/options)|core, backends, app, cli, os, osproc, C FFI|
|src/core/|contracts, pure Nim stdlib (unicode, json, tables, strutils, math, algorithm)|backends, app, cli, SDL2, OpenGL, Win32, Wayland, importc|
|src/backends/|contracts, minimal {.importc.} C declarations|core internals, app, cli|
|tools/extractor/|contracts, Nim stdlib (os, osproc, net, httpclient, json, base64, sha1, strutils, times, math)|backends, SDL2, OpenGL, Python, Node.js|
|src/cli/|contracts, tools/extractor/*, std/[os, osproc, parseopt, strutils]|backends, SDL2, OpenGL|
|src/app/|contracts, core, backends|Direct raw GL/SDL2 calls bypassing backend facade|

**3. Event-Driven Runtime Loop (< 0.5% Idle CPU)** Desktop tools must not burn CPU when nobody is touching the mouse or keyboard. shapeshifter runs an event-driven dirty-flag loop:
1. **Sleep / Wait**: No active hover animation & no focused text input -> waitEventTimeout(500 ms) (CPU ~0%). Focused nkTextInput (caret blinks every 530 ms) -> wake on input or next blink deadline. Active color/scroll animation -> waitEventTimeout(16 ms) (~60 Hz) until settled, then drop back to idle.
2. **Collect & Normalize Input**: Map OS/SDL2 events into UiInputState (mouseX, mouseY, mouseDown, mouseJustPressed, mouseJustReleased, wheelDeltaY) and TextInputEvent (textInput, keyAction, shiftDown, ctrlDown). All coordinates remain in **logical CSS pixels**.
3. **Solve Layout on Resize**: If (winW, winH) changed since previous frame -> resolveAnchors(screen, winW, winH) in O(N) pure float32 math.
4. **Update Interaction, Text & VirtualLists**: Run updateInteraction (reverse Z-order hit-testing), updateTextMouseSelection, processTextInput, and updateVirtualListScroll. Sync OS cursor shape (default/pointer/text) and OS IME rectangle (startTextInput/stopTextInput/setTextInputRect) only on transitions.
5. **Dispatch Application Callbacks**: Process UiEvents (evClick, evChange, evSubmit, evListSelect).
6. **Build & Render DrawCmds (Only If needsRedraw)**: Reuse pre-allocated var cmds: seq[DrawCmd] (cmds.setLen(0)). Resolve i18n labels + overflow policies and emit flat painter's-order commands. Submit cmds to render_gl.nim and swap buffers.
**4. HiDPI / Retina Scaling Architecture** **Core operates exclusively in Logical CSS Pixels** (float32), ensuring 1:1 fidelity with Chrome's CSS layout measurements. **Platform computes dpiScale = float32(drawableW) / float32(logicalW)** (e.g., 1.0, 1.25, 1.5, 2.0). **Renderer (render_gl.nim)**: Orthographic matrix spans [0 .. logicalW] x [logicalH .. 0]. glScissor converts logical Rect to bottom-left physical framebuffer pixels multiplied by dpiScale. font_stb.nim rasterizes glyph bitmaps at fontSize * dpiScale physical pixels and scales UV quads back to logical dimensions — guaranteeing razor-sharp text on 4K/Retina screens with zero core math changes. """)
## 03_STRICT_COMPILATION_AND_QUALITY.md

write_file("docs/03_STRICT_COMPILATION_AND_QUALITY.md", """

## Strict Compilation, Warnings-as-Errors & Quality Gates

Because shapeshifter is maintained long-term by AI coding agents and operated by humans who may have minimal programming experience, **the compiler is the ultimate automated quality enforcer**. Every warning is promoted to a fatal build error (--warningAsError:on). No exceptions.

**1. Strict nim.cfg Policy Matrix**
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 17/31

|Compiler Flag|Exact Effect|Defect Class Prevented|
|---|---|---|
|--mm:orc|Deterministic ARC + cycle collector|Unpredictable GC pauses, memory leaks|
|--warnings:on|Enables full compiler diagnostics|Silent code smells|
|--warningAsError:on|Turns EVERY warning into a hard error|LLMs ignoring "minor" warnings|
|--warning[UnusedImport]:on|Rejects unused module imports|Hallucinated imports & dependency creep|
|--warning[UnusedModule]:on|Rejects dead modules|Stale orphaned code|
|--warning[BareExcept]:on|Rejects untyped except: blocks|Accidentally catching fatal Defects|
|--warning[HoleEnumConv]:on & --warning[AnyEnumConv]:on|Rejects unsafe int-to-enum casts|Corrupted state machines from bad JSON/C ints|
|--warning[Uninit]:on & --warning[ProveInit]:on|Rejects uninitialized reads|Zero/garbage pixel math bugs|
|--warning[ResultShadowed]:on|Rejects local variable shadowing result|Classic LLM Nim bug returning empty strings/seqs|
|--warning[CStringConv]:on|Flags unsafe string -> cstring conversions|Dangling C pointers into SDL2/OpenGL|
|--warning[UnsafeSetLen]:on & --warning[UnsafeDefault]:on|Rejects unsafe zeroing of non-nilable/complex fields|Partial initialization invariants|
|--checks:on & --assertions:on (Debug)|Runtime bounds, overflow, range, nil checks|Instant panic with stack trace during testing|
|--opt:size, -flto, --gc-sections, -s (Release)|Aggressive dead-code elimination & stripping|Keeps single binary in 0.8–2.0 MB budget|

**2. Strict Coding Standards by Layer** **Pure Layers (src/contracts/, src/core/, tools/extractor/, src/cli/)** **Zero {.push warning[...]: off.} pragmas allowed.** **Zero cast[...] expressions** (except explicitly documented byte-level WebSocket frame masking if needed in ws_client.nim, preferring safe uint8 bit shifts instead!). **Pure func by default** for geometry, anchor math, hit-testing, UTF-8 rune stepping, i18n formatting, and color interpolation. **Exhaustive case branches** on every enum (NodeKind, DrawCmdKind, UiEventKind, KeyAction, OverflowPolicy, TargetLang) — never hide missing enum cases behind else: discard. **Named field construction** for all contract structs (Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)). **C FFI Layer (src/backends/ ONLY)** Wrap only the exact C functions needed (~15–30 symbols total across SDL2, OpenGL 3.3, and stb_truetype). Place the exact C function prototype in a comment above every {.importc.} proc. If a C header triggers an unavoidable Nim warning, isolate it to the single minimal declaration block with {.push warning[SpecificName]: off.} ... {.pop.} and a mandatory 1-line comment explaining why.
**3. Automated Quality Gate (nimble check & CI)** Before ANY milestone or agent task is marked complete, ALL 5 checks must pass with exit code 0: # 1. Layer isolation check (must produce zero matches) ! grep -rnE "sdl|opengl|importc|passL|passC" src/contracts/ src/core/ # 2. Zero Python / Zero Node.js check (must produce zero matches) ! find. -maxdepth 3 -name "package.json" -o -name "*.mjs" -o -name "*.py" # 3. Strict headless unit tests (warnings == errors) nim c -r tests/test_all.nim # 4. Universal language-agnostic JSON conformance tests (warnings == errors) nim c -r tests/test_conformance.nim # 5. Strict CLI + Release binary build check nim c -o:build/bin/shapeshifter src/cli/shapeshifter_cli.nim nim c -d:release -d:shapeshifterGui -o:build/bin/shapeshifter_app src/app/main.nim """)
## 04_PURE_NIM_CDP_EXTRACTOR_SPEC.md

write_file("docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md", """

## 100% Pure-Nim Chrome/Chromium CDP Extractor Specification

tools/extractor/ replaces Playwright/Puppeteer/Node.js/Python completely with a **100% pure-Nim 2.x** extraction tool using **only the Nim standard library** (std/os, std/osproc, std/net, std/httpclient, std/json, std/base64, std/sha1, std/math, std/strutils, std/times). It invokes the user's locally installed **Chrome, Chromium, Brave, or Microsoft Edge** in headless mode and controls it directly via **Chrome DevTools Protocol (CDP)**.

**1. End-to-End Extraction Flow** Input: ui/main.html (plus optional --browser=<path> --w1=1000 --h1=700 --w2=1200 --h2=800) │ ├─ 1. browser_detect.nim -> Locate Chrome/Chromium/Edge binary on Linux/Windows/macOS ├─ 2. Launch subprocess -> --headless=new --remote-debugging-port=<ephemeralPort> │ --user-data-dir=<tempDir> --no-first-run --disable-gpu │ --no-default-browser-check --allow-file-access-from-files │ file://<absHtmlPath> │ (Guarantee cleanup in `defer:` -> terminate process + remove tempDir!) ├─ 3. Poll DevTools HTTP -> GET [http://127.0.0.1](http://127.0.0.1):<port>/json (timeout 8000 ms) │ Extract `webSocketDebuggerUrl` where `type == "page"` ├─ 4. ws_client.nim -> Open TCP socket, complete RFC 6455 HTTP/1.1 Upgrade handshake ├─ 5. cdp_session.nim -> Enable `Page`, `DOM`, `CSS`, `Runtime` │ Wait for `document.readyState === "complete"` & `document.fonts.ready` │ Inject transition-disabling style (`* { transition: none !important; animation: none !important; }`) ├─ 6. Sample R1 (1000x700)-> `Emulation.setDeviceMetricsOverride(1000, 700, 1, false)` │ Wait 2 animation frames │ Discover all nodes matching `[data-panel],[data-id],[data-input],[data-viewport]` │ Capture Rect_R1, text, placeholder, i18n keys, overflow policy, normal style │ For each interactive node (`button`, `textInput`), force `:hover`, `:active`, `:focus` │ via `CSS.forcePseudoState` and read exact computed styles ├─ 7. Sample R2 (1200x800)-> `Emulation.setDeviceMetricsOverride(1200, 800, 1, false)` │ Wait 2 animation frames │ Capture Rect_R2 for exact same ordered node IDs ├─ 8. anchor_infer.nim -> Compute linear anchor coefficients (ax, ay, aw, ah) + snap clean fractions ├─ 9. ir_validator.nim -> Validate every rule in `spec/ir_schema_v1.json` └─ 10. Output -> Write formatted `build/main.ssir.json` (exit 0)
**2. Cross-Platform Browser Discovery (browser_detect.nim)** Search order (first existing executable wins):
1. Explicit CLI flag --browser=/path/to/chrome or environment variable SHAPESHIFTER_BROWSER.
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 18/31

2. **Linux**: chromium, chromium-browser, google-chrome, google-chrome-stable, brave-browser, microsoft-edge (via findExe), plus standard paths /usr/bin/chromium, /usr/bin/google- chrome, /snap/bin/chromium.
3. **Windows**: C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe %LOCALAPPDATA%\\Google\\Chrome\\Application\\chrome.exe C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe findExe("chrome.exe"), findExe("msedge.exe")
4. **macOS**: /Applications/Google Chrome.app/Contents/MacOS/Google Chrome /Applications/Chromium.app/Contents/MacOS/Chromium /Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge
5. If none is found, exit with a **plain-English error message** telling the human to install Google Chrome or Chromium, or pass --browser=<path>.
**3. Minimal RFC 6455 WebSocket Client (ws_client.nim — Zero External Dependencies)** CDP talks standard WebSocket over local loopback 127.0.0.1 (plain ws://, no TLS needed!). Implementing a clean client-only RFC 6455 module in pure Nim takes only ~200 lines and eliminates all third-party dependency breakages: **Handshake**
1. Parse ws://127.0.0.1:<port><path>.
2. Open synchronous std/net.Socket with 5000 ms read timeout.
3. Generate 16 random bytes -> Sec-WebSocket-Key: <base64>.
4. Send HTTP/1.1 Upgrade request: GET <path> HTTP/1.1\r\n Host: 127.0.0.1:<port>\r\n Upgrade: websocket\r\n Connection: Upgrade\r\n Sec-WebSocket-Key: <key>\r\n Sec-WebSocket-Version: 13\r\n\r\n
5. Read response headers up to \r\n\r\n, verify HTTP/1.1 101 and validate Sec-WebSocket-Accept == base64(sha1(key & "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")).
**Framing Rules (RFC 6455)** **Client -> Server (sendText)**: Byte 0: 0x81 (FIN=1, opcode=0x1 text). Byte 1: 0x80 (MASK=1, mandatory for client frames!) OR payload length (0..125, 126 + 2-byte big-endian uint16, or 127 + 8-byte big-endian uint64). Bytes 2..5: 4-byte random masking key mask[0..3]. Payload: byte[i] xor mask[i mod 4]. **Server -> Client (recvText)**: Loop handling fragmented frames (FIN=0 continuation frames opcode=0x0), automatically reply with Pong (0x8A) on Ping (0x9), and cleanly raise IOError on Close (0x8). CDP messages can exceed 64 KB (large DOM responses), so **all three length encodings** (<=125, 126 16-bit, 127 64-bit) MUST be supported!

**4. CDP Commands & Pseudo-State Extraction (cdp_session.nim)** Every CDP call sends {"id": nextId, "method": "<Domain.command>", "params": {...}} and reads WebSocket frames until a JSON object with matching "id" arrives (ignoring unsolicited CDP event notifications that lack "id"). **Extracting :hover, :active, :focus Cleanly**
1. Assign each tagged element a deterministic temporary DOM attribute during extraction: data-ss-idx="0", "1", "2", ... (in exact DOM paint order!).
2. Call DOM.getDocument({"depth": -1}) to get root.nodeId.
3. For each interactive node idx: DOM.querySelector({"nodeId": rootNodeId, "selector": "[data-ss-idx=\"<idx>\"]"}) -> targetNodeId. Force pseudo-state: CSS.forcePseudoState({"nodeId": targetNodeId, "forcedPseudoClasses": ["hover"]}). Call Runtime.evaluate reading window.getComputedStyle(el) for that single element. Repeat for ["active"] (or ["hover", "active"] — **spec rule: pass ["hover", "active"] for :active because real mouse presses also hover the button!**) and ["focus"]. **Always clear**: CSS.forcePseudoState({"nodeId": targetNodeId, "forcedPseudoClasses": []}).
**Color & Unit Normalization** Inside the Runtime.evaluate JS snippet (which runs inside Chromium, zero Node.js): Parse rgb(r, g, b) and rgba(r, g, b, a) into exact {r, g, b, a} integers (0..255, a = Math.round(alpha * 255)). Parse parseFloat(cs.borderTopWidth), parseFloat(cs.borderTopLeftRadius), parseFloat(cs.fontSize), parseFloat(cs.paddingLeft/Right/Top/Bottom). Extract --ss-selection-color (if set on element or :root) for styleFocus.selectionColor (default {r: 51, g: 122, b: 255, a: 110}). Extract getComputedStyle(el, '::placeholder').color for data-input.

**5. Exact 2-Resolution Linear Anchor Inference (anchor_infer.nim)** Let reference viewport 1 be (*W₁*,*H₁*) = (1000.0, 700.0) and viewport 2 be (*W₂*,*H₂*) = (1200.0, 800.0), with Δ*W* = *W₂* − *W*1 and Δ*H* = *H₂* − *H*1. For each node with bounding box (*x₁*,*y₁*,*w₁*,*h₁*) at *R*1 and (*x₂*,*y₂*,*w₂*,*h₂*) at *R*2:
*a* *x* = snap( <u>x₂</u> Δ <u>−</u> *W* <u>x₁</u> ), *ay* = snap( <u>y₂</u> Δ <u>−</u> *H* <u>y₁</u> )

*a* *w* = snap( <u>w₂</u> Δ <u>−</u> *W* <u>w₁</u> ), *ah* = snap( <u>h₂</u> Δ <u>−</u> *H* <u>h₁</u> )

Where snap(v) snaps values within 0.002 of exact layout fractions {0.0, 0.25, 0.333333, 0.5, 0.666667, 0.75, 1.0} to suppress sub-pixel browser rounding noise. **Runtime Evaluation (Identical Across All Language Targets)** Given logical window dimensions (*W*, *H*) clamped to (minWindowWidth, minWindowHeight): *dW* = *W* − *W₁*, *dH* = *H* − *H₁*

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 19/31

|12/9/26, 5:08 PM||Programming Languages|||
|---|---|---|---|---|
|6. Build-Time Validation Rules (ir_validator.nim)|x = x₁ + a ⋅ dW, + a ⋅ dW ),|y = y₁ + a h = max(minH, h₁|⋅ dH + a|⋅ dH )|

*x y* *w* = max(minW, *w₁ w h*

shapeshifter validate (and the end of extract) MUST fail with exit code 1 and an actionable plain-English error if any of these fail:

1. schemaVersion != "1.0.0".
2. refWidth1 <= 0 or refHeight1 <= 0.
3. Duplicate id among nodes.
4. Empty id on any node.
5. Any interactive node (button or textInput) has baseRect.w <= 0 or baseRect.h <= 0.
6. Any color component outside 0..255.
7. Any zOrder not monotonically non-decreasing in the array. """)
## 05_INTERACTION_AND_TEXT_ENGINE.md

write_file("docs/05_INTERACTION_AND_TEXT_ENGINE.md", """

## Interaction State Machine, UTF-8 Text Editing & VirtualList Specification

All interaction logic resides in pure, headless Nim modules (src/core/interaction.nim, src/core/text_utf8.nim, src/core/text_input.nim, src/core/virtual_list.nim) with **zero OS or GPU** **imports**. Every rule here is verified by spec/conformance/test_interaction_v1.json and spec/conformance/test_utf8_text_editing_v1.json.

**1. Hit-Testing & Pointer State Machine (interaction.nim)**
**1.1 Reverse Z-Order Hit-Testing** Given logical pointer coordinates (mouseX, mouseY):
1. Scan nodes backwards: for i in countdown(nodes.high, 0):.
2. Ignore nodes where node.kind == nkPanel or node.disabled or not node.visible.
3. If the node references a parentClipId, verify (mouseX, mouseY) is also inside that ancestor's resolved rect.
4. Point-in-rect check (inclusive bounds): px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h).
5. First matching node wins (hitId = node.id).
**1.2 State Transitions (updateInteraction)**
1. **Hover**: If hitId != state.hoveredId: Emit evMouseLeave(state.hoveredId) if old hoveredId.len > 0. Emit evMouseEnter(hitId) if hitId.len > 0. Set state.hoveredId = hitId.
2. **Mouse Press (mouseJustPressed)**: Set state.activeId = hitId. If hitId != state.focusedId: Emit evBlur(state.focusedId) if old focusedId.len > 0. Set state.focusedId = hitId. Emit evFocus(hitId) if hitId.len > 0. Reset state.caretBlinkTimer = 0.0'f32, state.caretVisible = true.
3. **Mouse Release (mouseJustReleased)**: If state.activeId.len > 0 and state.activeId == hitId: Emit evClick(state.activeId). Clear state.activeId = "". *(Dragging outside a button before releasing safely cancels the click.)*
**1.3 Style Resolution Priority** **nkButton**: disabled -> styleNormal (reduced alpha) activeId == id and hoveredId == id -> styleActive hoveredId == id or activeId == id -> styleHover else -> styleNormal **nkTextInput**: focusedId == id -> styleFocus hoveredId == id -> styleHover else -> styleNormal **nkPanel / nkViewport**: always styleNormal.
**2. UTF-8 Rune Text Editing Engine (text_utf8.nim & text_input.nim)**
**2.1 Representation** text: string — Always valid UTF-8. caretRuneIdx: int32 — Active cursor position in Unicode code points (0 .. runeLen). selectionAnchor: int32 — Selection start in Unicode code points (selectionAnchor == caretRuneIdx means empty selection). scrollOffsetX: float32 — Horizontal pixel scroll when text exceeds inner box width.
**2.2 Mandatory UTF-8 Rune Helpers (text_utf8.nim)** func runeByteOffset*(s: string, targetRune: int32): int = var rIdx: int32 = 0 var bIdx: int = 0 while bIdx < s.len and rIdx < targetRune: bIdx += runeLenAt(s, bIdx) inc rIdx return bIdx
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 20/31

**Word Boundaries** (for Ctrl+Left, Ctrl+Right, Ctrl+Backspace, and double-click): classify Unicode runes into whitespace vs. word characters (isAlpha / digits / _) using std/unicode.

**2.3 Complete Keyboard & Clipboard Contract**

|Action|No Selection|With Active Selection|
|---|---|---|
|kaLeft (no Shift)|caret = max(0, caret - 1), anchor = caret|Collapse to min(anchor, caret)|
|kaRight (no Shift)|caret = min(len, caret + 1), anchor = caret|Collapse to max(anchor, caret)|
|kaLeft / kaRight (+ Shift)|Move caret by ±1; keep anchor fixed|Expand/shrink caret by ±1; keep anchor fixed|
|kaHome / kaEnd|Move to 0 / len (preserve anchor if Shift)|Same|
|kaSelectAll (Ctrl+A)|anchor = 0, caret = runeLen|Same|
|kaCopy (Ctrl+C)|No-op|Write selected UTF-8 substring via ClipboardOps.setText|
|kaCut (Ctrl+X)|No-op|Copy selection to clipboard, delete selection|
|kaPaste (Ctrl+V)|Replace \r\n/\n/\r with " ", insert at caret|Delete selection first, then insert sanitized text|
|kaBackspace|Delete 1 rune before caret, decrement caret|Delete entire selected range, collapse to start|
|kaDelete|Delete 1 rune at caret|Delete entire selected range, collapse to start|
|kaEnter|Emit evSubmit(field.id)|Same|
|kaTab|Move focusedId to next enabled nkTextInput (wrap)|Same|
|textInput (UTF-8)|Insert at caret, advance by textInput.runeLen|Delete selection first, then insert|
|1. cmdRect: Field box (background, border, borderRadius). 3. cmdRect: Selection highlight (styleFocus.selectionColor, e.g., translucent blue) drawn 4. cmdText: Either text (offset by -scrollOffsetX) or placeholder (using placeholderColor). 5. cmdRect: Blinking caret (1.5 px wide, styleFocus.textColor) when isFocused and caretVisible. 3. Dynamic Viewport & VirtualList (virtual_list.nim) For lists of 10 to 1,000,000+ rows rendered inside a baked data-viewport: maxScroll = max(0.0'f32, float32(itemCount) * rowHeight-rect.h) 06_RENDERER_AND_PLATFORM_SPEC.md write_file("docs/06_RENDERER_AND_PLATFORM_SPEC.md", """ architecture, src/backends/ is the 1. Abstract DrawCmd Contract (src/contracts/draw_cmd.nim) Every screen frame reduces to a flat list of 5 primitive command kinds:|On mouseJustPressed inside nkTextInput: find nearest rune boundary using TextMeasurer midpoint test (localX < (prevW + curW) * 0.5), set caret = anchor = idx. While mouseDown and state.activeId == field.id: update caret = runeIndexAtX(...) leaving anchor fixed. Blink caret every 0.53'f32 seconds; reset caretBlinkTimer = 0.0'f32, caretVisible = true on any edit, cursor move, or focus gain. behind Mouse wheel: scrollY = clamp(scrollY-wheelDeltaY * rowHeight * 3.0'f32, 0.0'f32, maxScroll) Visible indices: firstIdx = max(0'i32, int32(floor(scrollY / rowHeight))), lastIdx = min(itemCount - 1, int32(ceil((scrollY + rect.h) / rowHeight))). Emit cmdClipPush(rect), draw only rows firstIdx .. lastIdx + slim proportional scrollbar thumb on right edge if maxScroll > 0, emit cmdClipPop. Mouse click inside viewport maps clickedRow = int32(floor((mouseY-rect.y + scrollY) / rowHeight)) and emits evListSelect. """) Renderer & Platform Backend Specification (src/backends/) only|text when isFocused and hasSelection(). layer permitted to call OS or GPU APIs. It consumes pure openArray[DrawCmd] and produces pure UiInputState / TextInputEvent structs|
|DrawCmdKind Fields||Meaning|
|cmdRect|rect, fillColor, borderColor, borderWidth, radius|Anti-aliased SDF rounded rectangle with optional border|
|cmdText cmdClipPush clipRect cmdClipPop (none)|x, y, text, fontSize, color, align|UTF-8 text string rendered via glyph atlas Push & intersect scissor clip region on stack Pop scissor clip region (disable scissor when stack empties)|
|cmdImage|rect, textureId, tint, radius|(MVP+ / Phase 7) Textured quad / icon / avatar|

**2.4 Mouse Click & Drag Selection**
**2.5 Exact DrawCmd Layering for nkTextInput**
2. cmdClipPush(contentRect).
6. cmdClipPop.
Under the **Ship-of-Theseus** defined in src/contracts/.

**2. OpenGL 3.3 Core SDF Renderer (src/backends/render_gl.nim)**
**2.1 Why SDF Rounded Rectangles?** Instead of tessellating dozens of triangles per rounded corner on the CPU, a single 2-triangle quad per cmdRect runs a 20-line GLSL 330 fragment shader computing the exact **Signed Distance Field** (sdRoundedBox), producing pixel-perfect anti-aliased rounded borders at any DPI scale (1x, 1.5x, 2x, 4K).
**2.2 Reference GLSL 330 Fragment Shader (Rounded Rect + Border)** #version 330 core in vec2 vLocalPos; // Center-relative pixel coordinate in [-halfSize, +halfSize] flat in vec2 vHalfSize; flat in float vRadius; flat in float vBorderWidth; flat in vec4 vFillColor; flat in vec4 vBorderColor; out vec4 FragColor; float sdRoundedBox(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + vec2(r); return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r; } void main() { float r = min(vRadius, min(vHalfSize.x, vHalfSize.y));
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 21/31

float d = sdRoundedBox(vLocalPos, vHalfSize, r); float aa = max(fwidth(d), 0.75); // Outer shape alpha float outerAlpha = 1.0 - smoothstep(-aa, aa, d); if (outerAlpha <= 0.001) discard; // Inner fill vs border transition vec4 color = vFillColor; if (vBorderWidth > 0.0) { float innerMask = 1.0 - smoothstep(-aa, aa, d + vBorderWidth); color = mix(vBorderColor, vFillColor, innerMask); } FragColor = vec4(color.rgb, color.a * outerAlpha); }

**2.3 Scissor Stack (cmdClipPush / cmdClipPop)** Maintain clipStack: seq[Rect] in logical pixels. On cmdClipPush(r): intersect r with clipStack[^1] (if non-empty) so nested clips never expand past parent bounds! Convert top of stack to OpenGL bottom-left physical pixels: let sx = GLint(floor(top.x * dpiScale)) let sy = GLint(floor((logicalH - (top.y + top.h)) * dpiScale)) let sw = GLsizei(max(0.0'f32, ceil(top.w * dpiScale))) let sh = GLsizei(max(0.0'f32, ceil(top.h * dpiScale))) glEnable(GL_SCISSOR_TEST) glScissor(sx, sy, sw, sh) On cmdClipPop: pop stack; if empty call glDisable(GL_SCISSOR_TEST), else re-apply new top.
**2.4 Alpha Blending State** Enable standard non-premultiplied alpha blending once per frame: glEnable(GL_BLEND) glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
**3. UTF-8 Font Engine & Dynamic Glyph Atlas (src/backends/font_stb.nim)** Uses pinned single-header **vendor/stb_truetype.h** (MIT / Public Domain) compiled directly into the Nim binary via {.compile: ...} or {.emit: "#define STB_TRUETYPE_IMPLEMENTATION\n#include ...".} — **zero external font DLLs required**! Embed a clean open-source font (e.g., Inter or Noto Sans Regular .ttf, ~150–300 KB, covering Latin + Latin Extended accents ç ã é ü €) via staticRead or load from assets/fonts/. **Lazy Shelf-Packed Atlas (1024 x 1024 GL_R8 texture)**: Cache key: (codepoint: int32, pixelHeightRounded: int32). On cache miss: rasterize glyph via stbtt_GetCodepointBitmapBox + stbtt_MakeCodepointBitmap, upload sub-rect via glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, w, h, GL_RED, GL_UNSIGNED_BYTE, buf), store UV coordinates + advance width + bearing offsets. Text fragment shader samples .r channel as alpha: FragColor = vec4(vColor.rgb, vColor.a * texture(uAtlas, vUv).r);. **Implements TextMeasurer contract**: measureTextWidth(text: string, fontSize: float32): float32 iterates UTF-8 runes via std/unicode.runes(text) and sums scaled advanceWidth + kernAdvance.
**4. Platform Adapter (src/backends/platform_sdl.nim)** Encapsulates SDL2 behind a clean facade: **Window creation**: SDL_WINDOW_OPENGL | SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI, OpenGL 3.3 Core Profile (SDL_GL_CONTEXT_MAJOR_VERSION = 3, MINOR = 3, PROFILE_CORE). **Event-driven sleep**: waitEventTimeout(ms: int32) + drain remaining events with SDL_PollEvent. **IME / Accented Dead-Keys**: When focusedId enters an nkTextInput, call SDL_StartTextInput() and SDL_SetTextInputRect(addr sdlRect) so dead-keys (~ + a = ã) and OS IME popups work natively. When focus leaves nkTextInput, call SDL_StopTextInput(). **Clipboard (ClipboardOps)**: getText: SDL_GetClipboardText() -> copy to Nim string -> **must call SDL_free(raw)**. setText: SDL_SetClipboardText(text.cstring). **System Cursors**: Cache SDL_SYSTEM_CURSOR_ARROW, SDL_SYSTEM_CURSOR_HAND, SDL_SYSTEM_CURSOR_IBEAM; call SDL_SetCursor only when cursorKind changes; destroy cursors on shutdown.
**5. Ship-of-Theseus Backend Swap Path (Post-MVP)** Because src/core/ knows nothing about SDL2 or OpenGL: **Swap Windowing (Phase 11)**: Replace platform_sdl.nim with platform_win32.nim + platform_wayland.nim + platform_cocoa.nim -> **0 external DLLs on Windows/Linux/macOS**. **Swap Renderer (Phase 10)**: Add render_software.nim (for headless golden screenshot regression tests & VMs without OpenGL 3.3) or render_vulkan.nim / render_d3d11.nim. **Swap Font Shaper (Phase 9)**: Replace font_stb.nim with font_harfbuzz.nim for Arabic/Hebrew BiDi, emoji fallback, and complex ligatures. """) print("Chunk 3 complete: docs 00 through 06 created.") ```text?code_stdout&code_event_index=3 Chunk 3 complete: docs 00 through 06 created. MVP selection rule for count: int32: If count == 0 and "zero" exists -> use "zero". Else if abs(count) == 1 and "one" exists -> use "one". Else -> use "other". *(Automatically injects ("count", $count) into interpolation params.)*
**3. Solving the Baked-Layout Text Expansion Problem** Because English is unusually compact ("Save" = 4 chars -> Portuguese "Salvar" = 6 chars, German "Speichern" = 9 chars), src/core/i18n.nim enforces three explicit OverflowPolicy modes on cmdText before emitting DrawCmds:

|OverflowPolicy|Default For|Exact Runtime Behavior|
|---|---|---|
|opEllipsis|nkButton, nkPanel|If measureTextWidth(text, fontSize) <= maxWidth : draw unchanged. Otherwise binary-search/trim runes from the end (via std/unicode) and append "..." (or "…" U+2026) until total width <= maxWidth.|
|opClip|nkTextInput (paired with horizontal scroll)|Emit cmdClipPush(contentRect) and let glScissor clip cleanly at box edges.|
|opShrinkToFit|Optional (data- overflow="shrink")|Step fontSize down in 0.5 px increments down to minFontSize (default 10.0 px) until text fits maxWidth. If still wider at minFontSize, fall back to opEllipsis.|

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 22/31

**Design Tip for Non-Coders**: When designing buttons in ui/main.html, give buttons ~30% extra horizontal breathing room (padding: 0 18px; min-width: 110px;) so Portuguese, Spanish, German, and French fit comfortably without shrinking or truncating!

**4. Bidirectional (RTL) & Complex Script Roadmap** **MVP (Phases 0–6)**: Full UTF-8 support for Left-to-Right (LTR) Latin, Latin Extended (pt-BR, es-ES, fr-FR, de-DE, it-IT), Cyrillic, and Greek scripts via stb_truetype. Every ScreenIR and LocaleCatalog already includes a "direction": "ltr" | "rtl" metadata field. **Post-MVP (Phase 9 — WebView Parity)**: Swap font_stb.nim for font_harfbuzz.nim (HarfBuzz + FreeType + Unicode UAX #9 BiDi) to support Arabic, Hebrew, Devanagari, and CJK fallback fonts. When catalog.direction == dirRtl, mirror horizontal anchors automatically (x_rtl = windowWidth - (x + w)) and flip textAlign (left <-> right) without needing separate RTL HTML templates! """)
## 08_MVP_ROADMAP_ZERO_TO_SHIP.md

write_file("docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md", """

## Ultra-Fast MVP Roadmap: Zero to Working Single Binary (Phases 0–6)

This roadmap gets shapeshifter from an empty directory to a **complete, interactive, localized, ~1 MB native Nim desktop application** as rapidly as possible while preserving 100% strict quality for long-term AI maintenance. Every phase maps 1-to-1 to a ready-to-paste LLM prompt inside prompts/. **Timeline Overview (LLM-Assisted Execution)**

|Phase|Deliverable|Estimated Effort|Gate / Proof of Completion|
|---|---|---|---|
|Phase 0|Repo bootstrap, nim.cfg, shapeshifter.nimble, pure src/contracts/|Day 1 (2–4 hrs)|Compiles with 0 warnings under --warningAsError:on|
|Phase 1|100% Pure-Nim Chrome/Chromium CDP Extractor + IR Validator|Days 2–4|shapeshifter extract ui/main.html produces valid .ssir.json with 2-res anchors & :hover/:active/:focus|
|Phase 2|Pure Headless Core (ir_loader, anchor_solver, i18n, interaction, text_input, virtual_list, draw_builder)|Days 5–8|nimble check passes 100% of unit tests + all 4 JSON conformance suites headlessly|
|Phase 3|Swappable Backends (platform_sdl.nim, render_gl.nim SDF, font_stb.nim)|Days 9–12|Live GPU window opens, renders crisp rounded rects, clips text, renders UTF-8 accents (ação) at 60+ FPS|
|Phase 4|Unified shapeshifter CLI (extract, validate, build -nim, check) + Demo App (src/app/main.nim)|Days 13–15|End-to-end demo app with sidebar, search input, 10,000-row VirtualList, live EN/PT language switch|
|Phase 5|Polish: HiDPI, IME dead-keys, clipboard, mouse drag-select, idle CPU < 0.5%, binary size tuning|Days 16–18|Release binary < 2 MB, idle RAM < 20 MB, 0 warnings, zero memory leaks|
|Phase 6|MVP Sign-Off & Tag v0.1.0|Day 19|Non-coder walkthrough succeeds from clean clone using only docs/00_NON_CODER_GUIDE.md|

**Detailed Phase Acceptance Criteria** **Phase 0 — Strict Foundation & Pure Contracts** Copy nim.cfg, AGENTS.md, CONTRIBUTING_LLM.md, PROGRESS.md, shapeshifter.nimble, ui/main.html, locales/en-US.json, locales/pt-BR.json. Implement all pure value-type modules in src/contracts/ mirroring spec/*.json. **Gate**: nim c --check src/contracts/nodes.nim exits 0 with 0 warnings. **Phase 1 — Pure-Nim Chrome/Chromium CDP Extractor (tools/extractor/)** browser_detect.nim: Finds Chrome/Chromium/Edge on Linux, Windows, macOS. ws_client.nim: Zero-dependency RFC 6455 WebSocket client (std/net + std/sha1 + std/base64) handling 7-bit, 16-bit, and 64-bit payload lengths, masking, fragmentation, and Ping/Pong. cdp_session.nim: Connects to --headless=new --remote-debugging-port=<port>, runs DOM, CSS.forcePseudoState, Emulation.setDeviceMetricsOverride, and Runtime.evaluate. Guarantees browser termination in defer:. anchor_infer.nim: Computes (ax, ay, aw, ah) across 1000x700 & 1200x800 with clean fraction snapping (0.002 tolerance). ir_validator.nim: Enforces all spec/ir_schema_v1.json invariants with plain-English error messages. **Gate**: Extracting templates/ui_starter_main.html produces a valid .ssir.json with exact inferred anchors and distinct normal/hover/active/focus styles. **Phase 2 — Headless Core Engine & Universal Conformance (src/core/)** ir_loader.nim, anchor_solver.nim, i18n.nim, interaction.nim, text_utf8.nim, text_input.nim, virtual_list.nim, draw_builder.nim. Implement tests/mocks/ (deterministic monospace TextMeasurer = 8.0 * fontSize / 16.0 per rune + in-memory ClipboardOps). Implement tests/test_conformance.nim executing ALL files in spec/conformance/. **Gate**: nimble check passes 100% headlessly with 0 warnings; boundary audit confirms zero C/SDL/GL imports in src/contracts/ and src/core/. **Phase 3 — GPU Renderer & SDL2 Platform Backend (src/backends/)** Vendor pinned vendor/stb_truetype.h + open-source UTF-8 font (e.g., Inter/NotoSans Regular .ttf). font_stb.nim: Dynamic 1024×1024 GL_R8 glyph atlas + TextMeasurer implementation. render_gl.nim: OpenGL 3.3 Core SDF rounded-rect shader, textured glyph shader, nested glScissor clip stack, DPI-aware viewport. platform_sdl.nim: Resizable HiDPI window, event-driven SDL_WaitEventTimeout, SDL_StartTextInput/SDL_SetTextInputRect, system cursors, ClipboardOps. **Gate**: Live window renders ui/main.html visually indistinguishable from Chrome preview! **Phase 4 — Unified shapeshifter CLI & MVP Demo App** src/cli/shapeshifter_cli.nim: Implements extract, validate, build -nim [--release], check -nim, and clean stub messaging for future target flags (-rust, -py, -go, -odin, -zig). src/app/main.nim: Embeds build/main.ssir.json + locales/*.json via staticRead, wires live search filtering over a 10,000-item VirtualList, clickable sidebar tabs, status counter, and instant EN/PT language switcher. **Gate**: nimble dev runs end-to-end cleanly. **Phase 5 — Footprint, UTF-8 & Reliability Hardening** Verify nimble release produces a stripped binary < 2.0 MB. Stress test: rapid window resize from 640x480 to 2560x1440, typing/selecting/copying/pasting "ação coração über €100", scrolling 100,000 rows in VirtualList, idle CPU < 0.5%, idle RAM < 20 MB. **Phase 6 — MVP Sign-Off (v0.1.0)** Clean checkout test following ONLY docs/00_NON_CODER_GUIDE.md. Update PROGRESS.md and tag v0.1.0. """)

[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 23/31

## 09_WEBVIEW_PARITY_VISION.md

write_file("docs/09_WEBVIEW_PARITY_VISION.md", """

## Long-Term Vision: Full WebView Parity in Pure Compiled Nim (Phases 7–12)

The MVP proves that build-time baked HTML/CSS + pure native rendering delivers extraordinary speed and tiny binaries. Because shapeshifter is engineered on the **Ship-of-Theseus** pattern, it does **not** stop at static forms — it scales cleanly toward **full WebView feature parity while remaining 100% pure compiled native Nim with zero browser runtime**. Every phase below extends spec/ first, adds golden conformance vectors, and upgrades isolated modules without breaking existing apps. **Post-MVP Evolution Matrix (Phases 7–12)**

|Phase|Capability Domain|WebView Parity Unlocked|Spec / Module Impact|
|---|---|---|---|
|Phase 7|Rich Visuals & Media|Box shadows (SDF soft Gaussian), linear/radial gradients, PNG/JPEG/WebP images (stb_image), baked vector SVG paths (tessellated at build time via Chrome/Nim), custom scrollbars, opacity groups|ir_schema_v2, cmdImage, cmdShadow, cmdGradient, cmdPath in render_gl.nim|
|Phase 8|CSS Transitions, Keyframes & Micro-Animations|Smooth GPU-interpolated transitions (transition: all 200ms cubic-bezier(...)), hover/focus easing, spinners, slide-in drawers/modals, tooltips & z-layer popovers|src/core/animator.nim + extracted CSS timing curves in IR|
|Phase 9|Rich Typography, Multi-Line Text & Full i18n/BiDi|<textarea> multi-line editing (word-wrap, line numbers, Undo/Redo stack), inline spans (bold/italic/links), HarfBuzz + FreeType shaping, Unicode BiDi (Arabic/Hebrew RTL mirroring), emoji & CJK font fallback|src/core/multiline_text.nim, optional src/backends/font_harfbuzz.nim|
|Phase 10|Hybrid Dynamic Layout Engine (Runtime Flexbox/Grid)|True dynamic DOM-like container reflow at runtime (expanding accordions, dynamic tags/chips, responsive breakpoints, live show/hide pushing siblings) using a pure-Nim Flexbox/Grid solver (~800 LOC, zero C)|src/core/flex_solver.nim + ir_schema_v2 container layout rules|
|Phase 11|Zero-Dependency Native OS Backends & Accessibility|Replace SDL2 with pure-Nim OS adapters (platform_win32.nim, platform_wayland.nim, platform_cocoa.nim), native file dialogs, system tray, drag-and-drop files, native Accessibility trees (UI Automation / AT-SPI / NSAccessibility), and optional Vulkan/Direct2D/Metal/Software renderers|New modules in src/backends/ — 0 lines changed in src/core/|
|Phase 12|Reactive State, Multi- Window & Complete Web- Ergonomics|Reactive data binding (data-bind="user.name"), compiled CSS selectors/classes (addClass/removeClass toggling pre-baked style variants), native multi-window & docking, built-in DevT ools Inspector overlay (compiled in debug builds)|src/core/reactive.nim, src/core/inspector.nim|

**How Full WebView Parity Stays < 5 MB & < 30 MB RAM** Why will even a Phase 12 full-parity shapeshifter binary stay orders of magnitude lighter than Chromium/WebView2?

1. **Zero Dead Web Legacy**: No Quirks Mode, no XSLT, no WebRTC, no WebAudio, no Service Workers, no HTTP/3 cache, no multi-process sandbox manager, no V8 JIT compiler (~40 MB alone).
2. **Dead-Code Elimination (Tree-Shaking at Compile Time)**: Because Nim compiles ahead-of-time with LTO (--gc-sections), an app that doesn't use SVG, multi-line editors, or HarfBuzz pays **zero bytes** for them in the final executable.
3. **Compile-Time Style Resolution**: Even when dynamic class toggling (addClass("selected")) is added in Phase 12, Chrome resolves the CSS cascade at **build time** into compact numeric style deltas — the runtime never runs a CSS selector parser or specificity engine! """)
## 10_MULTI_LANGUAGE_TARGET_SPEC.md

write_file("docs/10_MULTI_LANGUAGE_TARGET_SPEC.md", """

## Multi-Language Target Architecture (-nim, -rust, -py, -go, -odin, -zig) — Zero Bindings

shapeshifter is designed from Day 1 as a **multi-language ecosystem** controlled by one unified CLI (shapeshifter), **without ever generating FFI or C-ABI bindings between languages**.

**1. The Zero-Bindings Principle** Traditional multi-language GUI frameworks write a massive C++ core and generate brittle bindings for Rust, Go, Python, and Nim. That approach creates memory-ownership bugs, build nightmares, and painful LLM maintenance. shapeshifter flips the model: **What is Shared Across ALL Languages (100% Universal)**:
1. The shapeshifter build-time CLI & pure-Nim Chrome/Chromium CDP extractor (shapeshifter extract).
2. The formal specifications (spec/ir_schema_v1.json, spec/draw_cmd_schema_v1.json, spec/i18n_catalog_schema_v1.json).
3. The user's UI assets (ui/*.html, build/*.ssir.json, locales/*.json).
4. The Golden Conformance Suite (spec/conformance/*.json).
**What is Native Per Language (targets/<lang>/)**: A clean, idiomatic, compact (~1,500–2,500 LOC) native implementation of the core engine + renderer backend, verified to **100% mathematical parity** by executing spec/conformance/*.json.

**2. Unified CLI Target Flag Specification** The shapeshifter CLI accepts either shorthand target flags (-nim, -rust, -py, -go, -odin, -zig, -c) or explicit --target=<lang>: # Universal (target-independent) commands: shapeshifter extract ui/main.html -o build/main.ssir.json shapeshifter validate build/main.ssir.json # Target-specific build, test, and scaffold commands: shapeshifter init my_app -nim # Scaffolds a strict Nim project (MVP) shapeshifter build -nim --release # Builds native Nim executable shapeshifter check -nim # Runs Nim unit + conformance suite # Future clean-room native targets (identical IR, identical UX): shapeshifter init my_app -rust shapeshifter build -rust --release shapeshifter check -rust shapeshifter init my_app -odin shapeshifter build -odin --release shapeshifter init my_app -go shapeshifter build -go --release shapeshifter init my_app -py shapeshifter check -py In the MVP, src/cli/shapeshifter_cli.nim parses all target flags cleanly via an exhaustive TargetLang enum (tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig, tlC). Selecting -nim executes the full pipeline; selecting an unimplemented future target prints a helpful message pointing to docs/10_MULTI_LANGUAGE_TARGET_SPEC.md and prompts/07_prompt_port_new_language_target.md.
**3. Target Repository Layout (Multi-Target Ready)** shapeshifter/ ├── spec/ # Universal IR, DrawCmd, i18n schemas + golden conformance JSONs ├── tools/extractor/ # Universal 100% pure-Nim Chrome/Chromium CDP extractor ├── src/ # Flagship Nim target (MVP) — or symlinked/organized under targets/nim/ └── targets/ # Future clean-room native ports (zero bindings!) ├── rust/ # Cargo crate: pure Rust core + winit/glow or sdl2 + fontdue ├── odin/ # Pure Odin core + vendor:sdl2 + vendor:OpenGL + vendor:stb/truetype ├── go/ # Pure Go core + Ebitengine / Gio-gl or SDL2
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 24/31

├── zig/ # Pure Zig core + mach/glfw + OpenGL + stb_truetype └── py/ # Pure Python core + PySDL2/ModernGL (rapid scripting target)

**4. Exact Type Mapping Table for Clean-Room Ports** Because src/contracts/ uses strictly fixed-width value types, every future language port maps 1-to-1 with zero ambiguity: **Spec Type (spec/*.json) Nim (-nim) Rust (-rust) Odin (-odin) Go (-go) Zig (-zig) Python (-py)** float32 float32 f32 f32 float32 f32 float (round to f32 in tests) int32 int32 i32 i32 int32 i32 int uint8 (0..255) uint8 u8 u8 uint8 u8 int string (UTF-8) string + std/unicode String + .chars() string + unicode/utf8 string + []rune []const u8 + std.unicode str (native codepoints) DrawCmd (tagged union) case kind object variant enum DrawCmd union interface / tagged struct union(enum) @dataclass union Strict Warnings Flag--warningAsError:on #![deny(warnings)]-vet -strict-style go vet + staticcheck Zig compiler errors mypy --strict + ruff
**5. Certifying a New Language Target (3-Step Clean-Room Certification)** An AI agent porting shapeshifter to Rust, Odin, Go, Zig, or Python certifies parity by completing 3 steps:
1. Implement the 6 pure core modules (ir_loader, anchor_solver, i18n, interaction, text_input, virtual_list, draw_builder) natively under that language's strictest warnings-as-errors flags.
2. Write a thin conformance runner that reads spec/conformance/*.json and executes every vector.
3. Achieve **100% pass rate on all conformance vectors** + **0 compiler warnings**. At that point, the target is officially registered in src/cli/shapeshifter_cli.nim! """)
## 11_TESTING_AND_CONFORMANCE.md

write_file("docs/11_TESTING_AND_CONFORMANCE.md", """

## Testing Strategy & Universal Conformance Suite

Because shapeshifter is maintained long-term by LLMs, automated tests are not optional — they are the feedback loop that keeps AI edits 100% reliable.

**1. The 4-Layer Test Pyramid** **Layer Location Runs Headlessly (No GPU)? Purpose**
**1. Universal** spec/conformance/*.json + **YES (100%** Proves exact mathematical & behavioral parity across Nim and all future language targets (-rust, -go, - **Conformance Suite** tests/test_conformance.nim **headless)** odin, -py, -zig).
**2. Core Unit Tests** tests/test_*.nim (invoked by **YES (100%** Tests edge cases in ws_client.nim frame encoding/decoding, anchor_infer.nim,
tests/test_all.nim) **headless)** ir_validator.nim, virtual_list.nim, draw_builder.nim.

**3. Extractor Integration YES (headless** Runs shapeshifter extract against templates/ui_starter_main.html and asserts valid schema, **Test** tests/test_extractor_cdp.nim **Chrome)** anchor values, and distinct :hover/:active/:focus colors.
**4. Visual / Manual** nimble dev Requires Desktop Verifies crisp SDF rounded borders, HiDPI scaling, live IME accents (ação), clipboard (Ctrl+C/V), and **Smoke Test** GPU smooth resizing.
**2. Deterministic Headless Mocks (tests/mocks/)** To test text selection, horizontal scroll, click-to-caret, ellipsis truncation, and clipboard without opening an SDL2/OpenGL window, tests/mocks/ provides two deterministic mocks matching src/contracts/i18n_types.nim:
1. **Mock TextMeasurer (Exact Specification for Conformance Parity)**: Every Unicode rune (regardless of byte length: 'a', 'ç', 'ã', '€', '日') has exact deterministic width:
width(text, fontSize) = float32(runeLen(text)) × (fontSize × 0.5) At fontSize = 16.0, every rune is exactly **8.0 px** wide! All spec/conformance/*.json vectors assume this exact mock measurer, guaranteeing identical floating-point results in Nim, Rust, Go, Odin, Zig, and Python.

2. **Mock ClipboardOps**: Backed by a simple in-memory var clipText: string = "".
**3. Golden Conformance Suites Included in spec/conformance/**
1. **test_anchor_solver_v1.json**: Verifies 2-resolution anchor inference (R1=1000x700, R2=1200x800), clean-fraction snapping (0.002 tolerance), and runtime resize evaluation for pinned-left, pinned-right, centered (0.5), full-stretch (1.0), 50/50 split columns, and minW/minH clamping.
2. **test_interaction_v1.json**: Verifies reverse Z-order hit-testing (overlapping modal button beats background button), disabled/panel skip, evMouseEnter/evMouseLeave, valid click (press + release inside), cancelled click (press inside + drag outside + release), focus/blur transitions, and CSS style resolution priority (active > hover > normal).
3. **test_utf8_text_editing_v1.json**: Verifies multi-byte UTF-8 typing ("ação"), Backspace/Delete without byte corruption, Left/Right/Home/End, Shift+Arrows selection, Ctrl+A/Ctrl+C/Ctrl+X/Ctrl+V (including newline sanitization on paste), replacing selection by typing, and click-to-caret midpoint math.
4. **test_i18n_v1.json**: Verifies catalog key lookup, {param} interpolation, escaped {{braces}}, zero/one/other pluralization, fallback chain (active -> base lang -> fallback -> htmlFallback -> rawKey), and UTF-8-safe ellipsis + shrinkToFit overflow handling.
**4. Floating-Point Comparison Tolerance** In tests/test_conformance.nim, compare float32 coordinates and dimensions using abs(actual-expected) <= 0.01'f32 to avoid harmless IEEE-754 ULP differences across CPUs and target languages. """)
## 12_TROUBLESHOOTING_AND_FAQ.md

write_file("docs/12_TROUBLESHOOTING_AND_FAQ.md", """

## Troubleshooting & FAQ (Plain English)

Quick, exact answers to the most common problems encountered by humans and AI agents.

**1. Build & Compiler Issues** **Q: Nim compilation fails with Error:... [UnusedImport] or [ResultShadowed]!**
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 25/31

**Why**: nim.cfg sets --warningAsError:on on purpose so bugs and dead code never sneak in. **Fix**: Remove the unused import or rename the shadowing variable. **Never** turn off --warningAsError:on. **QA Linker fails with cannot find-lSDL2 or SDL.h: No such file or directory.** **Fix**: Install the SDL2 development headers for your OS: **Ubuntu/Debian**: sudo apt install libsdl2-dev **Fedora**: sudo dnf install SDL2-devel **Arch**: sudo pacman -S sdl2 **Windows (MSYS2 MinGW64)**: pacman -S mingw-w64-x86_64-SDL2 **macOS**: brew install sdl2 **QA Release binary is larger than 2 MB.** **Check**:

1. Did you build with nimble release (which passes -d:release, --opt:size, -flto, --gc-sections, -s)? Debug builds include full debug symbols and can be 6–10 MB — that's normal for debug!
2. Did you embed a huge 10 MB multi-script font file via staticRead? For MVP Latin/Portuguese/English, embed a compact TTF subset (~150–300 KB).
**2. Pure-Nim Chrome/Chromium CDP Extractor Issues** **Q: shapeshifter extract says No Chrome, Chromium, or Edge binary found.** **Fix**: Install Google Chrome or Chromium, OR tell shapeshifter where your browser lives: build/bin/shapeshifter extract ui/main.html --browser="/path/to/chrome" # Or set environment variable once: export SHAPESHIFTER_BROWSER="/usr/bin/chromium" **Q: Extraction times out waiting for [http://127.0.0.1:](http://127.0.0.1:)<port>/json.** **Common causes**:
1. Your Chrome version is very old and doesn't support --headless=new -> try fallback --headless.
2. On Linux inside Docker/CI as root, Chromium requires --no-sandbox -> pass --no-sandbox via SHAPESHIFTER_CHROME_NO_SANDBOX=1 (supported in browser_detect.nim).
3. A firewall or stale port conflict -> cdp_session.nim should pick a free ephemeral port (0 bound then released, or randomized 9222..9999) automatically.
**Q: My :hover or :active color wasn't extracted (looks identical to normal color).** **Common causes**:

1. Did your HTML have transition: background-color 0.2s? Confirm cdp_session.nim injects * { transition: none !important; animation: none !important; } before reading styles.
2. Did you put the :hover rule on a child <span> instead of the tagged [data-id="..."] element? In MVP, put :hover, :active, and :focus styles directly on the tagged element.
**3. Runtime Visual & UTF-8 Text Issues** **Q: Accented letters (ç, ã, é) appear as blank boxes or ?.** **Fix**: Check that font_stb.nim iterates UTF-8 runes (for r in runes(text)) instead of raw ASCII bytes (for ch in text), and that your .ttf font file includes the Latin-1 Supplement (U+0080..U+00FF) block. **Q: Clicking a button seems offset from where the button is drawn (on a 4K / 150% / 200% display).** **Fix**: HiDPI coordinate mismatch! Verify: Mouse coordinates from SDL2 are in **logical pixels**. OpenGL orthographic projection uses (logicalW, logicalH). ONLY glViewport and glScissor multiply by dpiScale = float32(drawableW) / float32(logicalW). **Q: Text or scrolling list rows spill outside their container box.** **Fix**: Verify glScissor flips the Y axis! OpenGL's scissor origin (0, 0) is **bottom-left**, while UI coordinates (0, 0) are **top-left**: scissorY = int32(floor((logicalH - (rect.y + rect.h)) * dpiScale)).
**4. FAQ** **Q: Do my end users need Chrome, Nim, or SDL2 installed?** End users **never** need Chrome or Nim. On Windows, you ship your ~1 MB .exe alongside SDL2.dll (or link statically), and in Phase 11 (native Win32/Wayland/Cocoa backend) even SDL2.dll disappears! **Q: Can I design my HTML using Tailwind CSS or Bootstrap?** **Yes**, as long as you use the CSS properties listed in spec/css_supported_subset.md (Flexbox, Grid, padding, colors, borders, border-radius, font-size, :hover, :active, :focus). Chrome evaluates the final computed pixel styles at build time regardless of how you wrote the CSS! **Q: Can I port my existing ui/main.html and locales/*.json to Rust or Odin later?** **100% unchanged!** build/main.ssir.json and locales/*.json are completely language-agnostic. """) print("Chunk 4 complete: docs 07 through 12 created.") ```text?code_stdout&code_event_index=4 Chunk 4 complete: docs 07 through 12 created.
3. **Never let an agent bypass --warningAsError:on** or introduce Python/Node.js scripts. """)
write_file("prompts/01_prompt_phase0_bootstrap.md", """

## Prompt 01 — Phase 0: Repository Bootstrap & Strict Pure Contracts

Copy and paste everything inside the code block into your AI coding agent: Read AGENTS.md, CONTRIBUTING_LLM.md, nim.cfg, docs/02_ARCHITECTURE.md, docs/03_STRICT_COMPILATION_AND_QUALITY.md, and spec/ir_schema_v1.json completely before writ Task (Phase 0 — Bootstrap & Pure Contracts):

1. Initialize the standard repository folder structure defined in AGENTS.md (`src/contracts/`, `src/core/`, `src/backends/`, `src/cli/`, `src/app/`, `tools/extract
2. Copy `shapeshifter.nimble.template` -> `shapeshifter.nimble`, `PROGRESS.md.template` -> `PROGRESS.md`, `templates/ui_starter_main.html` -> `ui/main.html`, `temp
3. Using `templates/contracts_reference.nim` and `spec/*.json` as reference, create the pure, fixed-width value-type modules inside `src/contracts/`:
- `geometry.nim` (Rect, Color, EdgeInsets, AnchorSpec)
- `style.nim` (TextAlign, OverflowPolicy, CursorKind, VisualStyle)
- `nodes.nim` (NodeKind, LayoutDirection, InteractiveNode, ScreenIR)
- `events.nim` (UiEventKind, UiEvent, KeyAction, TextInputEvent, UiInputState)
- `draw_cmd.nim` (DrawCmdKind, DrawCmd)
- `i18n_types.nim` (PluralEntry, LocaleCatalog, TextMeasurer, ClipboardOps)
- `target_types.nim` (TargetLang: tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig, tlC)
4. Create `tests/test_contracts.nim` verifying default constructors, exhaustive enum coverage, and zero OS/C imports in `src/contracts/`. Verification Gate:
- Compile and run `nim c -r tests/test_contracts.nim` using the repo `nim.cfg` (`--warningAsError:on`).
- Confirm 0 warnings, 0 errors, every file under 350 lines, and update `PROGRESS.md`.
- Summarize what was created in plain English for a non-programmer. """)
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 26/31

write_file("prompts/02_prompt_phase1_pure_nim_cdp_extractor.md", """

## Prompt 02 — Phase 1: 100% Pure-Nim Chrome/Chromium CDP Extractor (Zero Node, Zero Python)

Copy and paste everything inside the code block into your AI coding agent: Read AGENTS.md, PROGRESS.md, docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md, spec/ir_schema_v1.json, spec/css_supported_subset.md, and templates/cdp_extractor_skeleton.nim Task (Phase 1 — 100% Pure-Nim Chrome/Chromium CDP Extractor): Build the complete HTML/CSS baked-layout extractor in `tools/extractor/` using ONLY Nim 2.x standard library (ZERO Node.js, ZERO Python, ZERO Playwright, ZERO exte

1. `tools/extractor/browser_detect.nim`:
- Auto-detect Chrome, Chromium, Brave, or Edge across Linux, Windows, and macOS, honoring `--browser=<path>` and `SHAPESHIFTER_BROWSER`.
- Emit a clear plain-English error if no browser binary is found.
2. `tools/extractor/ws_client.nim`:
- Minimal, strict RFC 6455 client-only WebSocket over `std/net` + `std/base64` + `std/sha1`.
- Support client frame masking, 7-bit / 16-bit / 64-bit payload lengths, fragmented server frames (`FIN=0`), Ping->Pong replies, and Close frames.
- Add headless unit tests in `tests/test_ws_client.nim` testing frame encoding/decoding across small (<126B), medium (1KB), and large (>64KB) payloads.
3. `tools/extractor/anchor_infer.nim`:
- Implement exact 2-resolution linear anchor inference `(ax, ay, aw, ah)` with `0.002` tolerance snapping to `{0.0, 0.25, 0.333333, 0.5, 0.666667, 0.75, 1.0}`.
4. `tools/extractor/cdp_session.nim` & `tools/extractor/extractor_main.nim`:
- Launch Chrome/Chromium with `--headless=new --remote-debugging-port=<ephemeralPort> --user-data-dir=<tempDir> --no-first-run --disable-gpu`.
- Guarantee child process termination and temp directory cleanup inside `defer:`.
- Inject transition-disabling `<style>` before sampling.
- Sample R1 (1000x700), extract `normal` + forced `:hover`, `["hover","active"]`, and `:focus` styles via `CSS.forcePseudoState` for tagged nodes (`data-panel`,
- Sample R2 (1200x800), run `anchor_infer.nim`, and write `build/main.ssir.json`.
5. `tools/extractor/ir_validator.nim`:
- Validate all rules in `spec/ir_schema_v1.json` (version, unique IDs, non-zero interactive bounds, color 0..255, monotonic zOrder) with plain-English error mes Verification Gate:
- All files strictly under 350 LOC; 0 warnings under `--warningAsError:on`.
- Run `tests/test_ws_client.nim` and `tests/test_extractor_cdp.nim` (extracting `ui/main.html` -> `build/main.ssir.json` and validating it).
- Update `PROGRESS.md` and explain results in plain English. """) write_file("prompts/03_prompt_phase2_core_engine_and_i18n.md", """
## Prompt 03 — Phase 2: Pure Headless Core Engine, UTF-8 Text, i18n & Conformance Suite

Copy and paste everything inside the code block into your AI coding agent: Read AGENTS.md, PROGRESS.md, docs/05_INTERACTION_AND_TEXT_ENGINE.md, docs/07_I18N_AND_L10N_SPEC.md, docs/11_TESTING_AND_CONFORMANCE.md, and all 4 JSON files inside Task (Phase 2 — Pure Headless Core Engine & Universal Conformance): Implement the pure, zero-OS, zero-C-FFI engine modules in `src/core/`:

1. `src/core/ir_loader.nim` — Parse `*.ssir.json` into `ScreenIR` (validating required fields cleanly).
2. `src/core/anchor_solver.nim` — O(N) runtime resize evaluation clamped to `minW`/`minH` and `minWindow`.
3. `src/core/i18n.nim` — Load `locales/*.json`, resolve fallback chain (`active -> baseLang -> fallbackLocale -> htmlFallback -> key`), `{param}` interpolation wit
4. `src/core/interaction.nim` — Reverse Z-order hit-testing (honoring `parentClipId`, `disabled`, `visible`), hover/active/focus state machine, click-drag-out canc
5. `src/core/text_utf8.nim` & `src/core/text_input.nim` — Rune-indexed UTF-8 editing, `caretRuneIdx` + `selectionAnchor`, Shift+Arrows/Home/End, Ctrl+A/C/X/V (newl
6. `src/core/virtual_list.nim` — O(visible) row renderer + mouse wheel scroll + scrollbar thumb + row selection.
7. `src/core/draw_builder.nim` — Emit reusable `var cmds: seq[DrawCmd]` in strict painter's order with zero per-frame allocations after warm-up.
8. `tests/mocks/mock_backends.nim` — Deterministic monospace `TextMeasurer` (`runeLen * fontSize * 0.5`) and in-memory `ClipboardOps`.
9. `tests/test_conformance.nim` & `tests/test_all.nim` — Execute 100% of `spec/conformance/*.json` plus edge-case unit tests. Verification Gate:
- Confirm ZERO imports of SDL2, OpenGL, or `importc` inside `src/contracts/` and `src/core/`.
- Run `nimble check` -> 0 warnings, 0 errors, 100% pass on every conformance vector and unit test.
- Keep every file under 350 LOC, update `PROGRESS.md`, and summarize in plain English. """) write_file("prompts/04_prompt_phase3_renderer_and_sdl2.md", """
## Prompt 04 — Phase 3: OpenGL 3.3 SDF Renderer, stb_truetype Atlas & SDL2 Backend

Copy and paste everything inside the code block into your AI coding agent: Read AGENTS.md, PROGRESS.md, docs/06_RENDERER_AND_PLATFORM_SPEC.md, and docs/03_STRICT_COMPILATION_AND_QUALITY.md before writing code. Task (Phase 3 — Swappable Platform & GPU Renderer Backends): Implement the isolated C FFI backend layer in `src/backends/` (communicating ONLY via `src/contracts/`):

1. Vendor `vendor/stb_truetype.h` (pinned upstream single-header, MIT/Public Domain) and an open-source Latin+Extended UTF-8 font in `assets/fonts/` (e.g., Inter-R
2. `src/backends/font_stb.nim`:
- Lazy 1024x1024 `GL_R8` dynamic glyph atlas keyed by `(rune, physicalPixelHeight)`.
- Rasterize glyphs at `fontSize * dpiScale` for sharp HiDPI/Retina text.
- Expose `TextMeasurer` callback matching `src/contracts/i18n_types.nim` using full UTF-8 rune iteration (`std/unicode.runes`).
3. `src/backends/render_gl.nim`:
- OpenGL 3.3 Core Profile renderer consuming `openArray[DrawCmd]`.
- GLSL 330 SDF rounded-rectangle + anti-aliased border shader (`sdRoundedBox`).
- GLSL 330 textured R8 glyph quad shader with alpha blending (`GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA`).
- Nested `cmdClipPush` / `cmdClipPop` scissor stack intersecting rects and flipping Y to OpenGL bottom-left physical coordinates.
4. `src/backends/platform_sdl.nim`:
- Thin SDL2 wrapper: resizable HiDPI OpenGL 3.3 window, event-driven `SDL_WaitEventTimeout` loop (< 0.5% idle CPU), translation of SDL2 mouse/wheel/keyboard/tex
- OS IME lifecycle (`SDL_StartTextInput`, `SDL_StopTextInput`, `SDL_SetTextInputRect`), cached system cursors (`default`/`pointer`/`text`), and `ClipboardOps` (
- Any unavoidable C FFI warning MUST be isolated in a minimal `{.push warning[Specific]: off.} ... {.pop.}` block with a 1-line justification comment; NEVER dis Verification Gate:
- Compile all backend modules cleanly under `nim.cfg` (0 warnings, 0 errors).
- Run `nimble check` to confirm headless core tests still pass 100%.
- Update `PROGRESS.md` and report clearly. """) write_file("prompts/05_prompt_phase4_cli_and_mvp_app.md", """ **Prompt 05 — Phase 4 & 5: Unified shapeshifter CLI (-nim), MVP Demo App & Release Hardening** Copy and paste everything inside the code block into your AI coding agent: Read AGENTS.md, PROGRESS.md, docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md, and docs/10_MULTI_LANGUAGE_TARGET_SPEC.md before writing code. Task (Phase 4 & 5 — Unified CLI, Demo App & Release Hardening):
1. Implement `src/cli/shapeshifter_cli.nim`:
- Commands:
- `shapeshifter extract <input.html> [-o <out.ssir.json>] [--browser=<path>]`
- `shapeshifter validate <file.ssir.json>`
- `shapeshifter build -nim [--release]` (also accept `--target=nim` and future flags `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c` with clear informative roadm
- `shapeshifter check -nim`
- Clean, beginner-friendly `--help` output.
2. Implement `src/app/main.nim` (MVP Flagship Demo App):
- Embed `build/main.ssir.json`, `locales/en-US.json`, `locales/pt-BR.json`, and the TTF font via `staticRead` so the release binary is a true self-contained nat
- Populate `data-viewport="itemList"` with a 10,000-item `VirtualList` live-filtered by `data-input="searchBox"` (UTF-8 case-insensitive substring match).
- Wire sidebar tab buttons (`btnTabAll`, `btnTabFavorites`, `btnTabSettings`), live EN/PT language switcher buttons (`btnLangEn`, `btnLangPt`), and status bar l
3. Run full verification:
- `nimble extract`
- `nimble check` (0 warnings, 0 errors, 100% unit + conformance pass)
[https://gemini.google.com/app/50f9b291a9391418?pli=1](https://gemini.google.com/app/50f9b291a9391418?pli=1) 27/31

- `nimble release` -> measure and report the exact stripped release binary size (target < 2.0 MB).
4. Update `PROGRESS.md` marking MVP Phases 0–5 complete, and give me the single command to launch and enjoy my new native app! """) write_file("prompts/06_prompt_design_new_screen.md", """
## Prompt 06 — For Non-Coders: Design & Wire a New Screen or Feature

Whenever you want to change the visual layout or add a new button, text field, list, or language to your app, copy-paste this template and fill in the [BRACKETS]: Read AGENTS.md, spec/css_supported_subset.md, and ui/main.html first. Please update my app interface with the following design: [DESCRIBE YOUR SCREEN IN PLAIN ENGLISH HERE — e.g.: "Add a top toolbar with a 'New Project' button and 'Export' button on the right, a dark left sidebar (220px wide) with 3 navigation tabs, a UTF-8 search box above Strict requirements:

1. Use ONLY CSS properties listed in `spec/css_supported_subset.md` so the native rendering matches Chrome 1:1.
2. Tag every visible panel (`data-panel`), button (`data-id`), text field (`data-input`), and dynamic list/canvas (`data-viewport`) with clear, unique IDs.
3. Add `data-i18n` (and `data-i18n-placeholder` for inputs) to every visible text element, and update BOTH `locales/en-US.json` and `locales/pt-BR.json` with natur
4. Give buttons generous horizontal padding so Portuguese translations fit cleanly without truncation, and set `data-overflow="ellipsis"` as safety fallback.
5. Wire the new buttons/inputs in `src/app/main.nim` to perform: [DESCRIBE WHAT EACH BUTTON SHOULD DO].
6. Run `nimble extract` and `nimble check` until there are 0 warnings, 0 errors, and 100% passing tests.
7. Tell me in 2 plain-English sentences what changed and confirm I can run `nimble dev` to see it. """) write_file("prompts/07_prompt_port_new_language_target.md", """
## Prompt 07 — Clean-Room Multi-Language Target Port (-rust, -odin, -go, -zig, -py)

Use this prompt in the future to generate an identical native implementation of shapeshifter for any other programming language — with **zero bindings** and **100% conformance parity**: Read AGENTS.md, adr/ADR-003-multi-target-zero-bindings-architecture.md, docs/10_MULTI_LANGUAGE_TARGET_SPEC.md, docs/11_TESTING_AND_CONFORMANCE.md, and all files in Task: Build a clean-room native `shapeshifter` target for language `<TARGET_LANG>` (e.g., Rust / Odin / Go / Zig / Python) under `targets/<target_lang>/`:

1. ZERO FFI bindings to Nim — implement the compact core natively in idiomatic `<TARGET_LANG>` using fixed-width types matching `spec/ir_schema_v1.json` and `spec/
2. Enforce `<TARGET_LANG>`'s strictest warnings-as-errors compiler/linter configuration (e.g., `#![deny(warnings)]` in Rust, `-vet -strict-style` in Odin, `mypy --
3. Implement the 7 pure headless core modules:
- `ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`.
4. Implement the deterministic mock `TextMeasurer` (`runeLen * fontSize * 0.5`) and `ClipboardOps`, plus a conformance runner that loads and executes EVERY file in
5. Run the conformance suite until 100% of vectors pass with 0 warnings.
6. Register the new target inside `src/cli/shapeshifter_cli.nim` under its CLI flag (`-<target_lang>`) so `shapeshifter check -<target_lang>` and `shapeshifter bui """)
## ==============================================================================

## TEMPLATES (REFERENCE NIM CONTRACTS, PURE-NIM CDP SKELETON, STARTER HTML, I18N)

## ==============================================================================

write_file("templates/contracts_reference.nim", """ **Reference Pure Contracts for shapeshifter (src/contracts/)** **Zero OS, SDL2, OpenGL, or C FFI imports allowed in this layer.** **Compiles cleanly under Nim 2.x with --warnings:on --warningAsError:on.** type Rect* = object x*: float32 y*: float32 w*: float32 h*: float32 Color* = object r*: uint8 g*: uint8 b*: uint8 a*: uint8 EdgeInsets* = object top*: float32 right*: float32 bottom*: float32 left*: float32 AnchorSpec* = object ax*: float32 ay*: float32 aw*: float32 ah*: float32 minW*: float32 minH*: float32 TextAlign* = enum taLeft taCenter taRight OverflowPolicy* = enum opEllipsis opClip opShrinkToFit CursorKind* = enum ckDefault ckPointer ckText LayoutDirection* = enum ldLtr ldRtl VisualStyle* = object bgColor*: Color borderColor*: Color textColor*: Color selectionColor*: Color borderWidth*: float32 radius*: float32 fontSize*: float32 fontWeight*: int32 opacity*: float32 padding*: EdgeInsets textAlign*: TextAlign NodeKind* = enum nkPanel nkButton nkTextInput nkViewport InteractiveNode* = object id*: string kind*: NodeKind zOrder*: int32 parentClipId*: string baseRect*: Rect rect*: Rect anchor*: AnchorSpec styleNormal*: VisualStyle styleHover*: VisualStyle styleActive*: VisualStyle styleFocus*: VisualStyle text*: string i18nKey*: string placeholder*: string placeholderI18nKey*: string placeholderColor*: Color overflowPolicy*: OverflowPolicy minFontSize*: float32 cursor*: CursorKind disabled*: bool visible*: bool # Editable UTF-8 text input state (nkTextInput) caretRuneIdx*: int32 selectionAnchor*: int32 scrollOffsetX*: float32 ScreenIR* = object schemaVersion*: string screenId*: string title*: string titleI18nKey*: string direction*: LayoutDirection backgroundColor*: Color refW1*: float32 refH1*: float32 refW2*: float32 refH2*: float32 minWindowW*: float32 minWindowH*: float32 nodes*: seq[InteractiveNode] UiEventKind* = enum evClick evMouseEnter evMouseLeave evFocus evBlur evChange evSubmit evListSelect UiEvent* = object kind*: UiEventKind targetId*: string rowIndex*: int32 KeyAction* = enum kaNone kaBackspace kaDelete kaLeft kaRight kaHome kaEnd kaEnter kaTab kaCopy kaCut kaPaste kaSelectAll TextInputEvent* = object textInput*: string keyAction*: KeyAction shiftDown*: bool ctrlDown*: bool UiInputState* = object mouseX*: float32 mouseY*: float32 wheelDeltaY*: float32 mouseDown*: bool mouseJustPressed*: bool mouseJustReleased*: bool hoveredId*: string activeId*: string focusedId*: string caretBlinkTimer*: float32 caretVisible*: bool DrawCmdKind* = enum cmdRect cmdText cmdClipPush cmdClipPop cmdImage DrawCmd* = object case kind*: DrawCmdKind of cmdRect: rect*: Rect fillColor*: Color borderColor*: Color borderWidth*: float32 radius*: float32 of cmdText: x*: float32 y*: float32 text*: string fontSize*: float32 color*: Color of cmdClipPush: clipRect*: Rect of cmdClipPop: discard of cmdImage: imgRect*: Rect textureId*: uint32 tint*: Color imgRadius*: float32 TextMeasurer* = proc(text: string, fontSize: float32): float32 {.closure.} ClipboardOps* = object getText*: proc(): string {.closure.} setText*: proc(text: string) {.closure.} TargetLang* = enum tlNim tlRust tlPy tlGo tlOdin tlZig tlC """) write_file("templates/cdp_extractor_skeleton.nim", """ **Reference Skeleton: 100% Pure-Nim Chrome/Chromium CDP Extractor** **Zero Node.js, Zero Python, Zero external Nimble packages!** **Uses only Nim 2.x standard library (std/os, std/osproc, std/net, std/httpclient, std/json, std/math).**

https://gemini.google.com/app/50f9b291a9391418?pli=1 28/31

import std/[os, osproc, httpclient, json, math, strformat, strutils, times] type BrowserConfig* = object browserBin*: string port*: int w1*: int h1*: int w2*: int h2*: int func snapAnchorCoeff*(raw: float32): float32 = **Snaps sub-pixel browser rounding noise to clean CSS layout fractions.** const targets = [ 0.0'f32, 0.25'f32, 0.333333'f32, 0.5'f32, 0.666667'f32, 0.75'f32, 1.0'f32] for t in targets: if abs(raw-t) <= 0.002'f32: return t return raw proc detectBrowser*(overridePath: string = ""): string = **Finds locally installed Chrome, Chromium, Brave, or Edge.** if overridePath.len > 0 and fileExists(overridePath): return overridePath let envBrowser = getEnv("SHAPESHIFTER_BROWSER") if envBrowser.len > 0 and fileExists(envBrowser): return envBrowser when defined(windows): let candidates = [ r"C:\Program Files\Google\Chrome\Application\chrome.exe", r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe", getEnv("LOCALAPPDATA") / r"Google\Chrome\Application\chrome.exe", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"] for path in candidates: if fileExists(path): return path for exe in ["chrome.exe", "chromium.exe", "msedge.exe"]: let found = findExe(exe) if found.len > 0: return found elif defined(macosx): let candidates = [ "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Chromium.app/Contents/MacOS/Chromium", "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"] for path in candidates: if fileExists(path): return path else: for exe in ["chromium", "chromium-browser", "google-chrome", "google-chrome-stable", "brave-browser", "microsoft-edge"]: let found = findExe(exe) if found.len > 0: return found for path in ["/usr/bin/chromium", "/usr/bin/google-chrome", "/snap/bin/chromium"]: if fileExists(path): return path raise newException( IOError, "No Chrome, Chromium, or Edge binary found. Install Chromium/Chrome or pass --browser=." ) proc waitForDevToolsWsUrl*(port: int, timeoutMs: int = 8000): string = **Polls Chrome DevTools HTTP endpoint until the target page WebSocket URL is ready.** let client = newHttpClient(timeout = 1000) defer: client.close() let deadline = epochTime() + float(timeoutMs) / 1000.0 let endpoint = fmt"http://127.0.0.1:{port}/json" while epochTime() < deadline: try: let body = client.getContent(endpoint) let tabs = parseJson(body) if tabs.kind == JArray: for tab in tabs: if tab.hasKey("type") and tab["type"].getStr() == "page" and tab.hasKey("webSocketDebuggerUrl"): return tab["webSocketDebuggerUrl"].getStr() except CatchableError: sleep(50) raise newException(IOError, fmt"Timed out waiting for Chrome DevTools at {endpoint}.") proc launchHeadlessChrome*(cfg: BrowserConfig, htmlPath: string): tuple[process: Process, profileDir: string] = let absHtml = absolutePath(htmlPath).replace("\", "/") let fileUrl = if absHtml.startsWith("/"): "file://" & absHtml else: "file:///" & absHtml let profileDir = getTempDir() / ("shapeshifter_cdp_" & $getCurrentProcessId()) createDir(profileDir) var args = @[ "--headless=new", fmt"--remote-debugging-port={cfg.port}", fmt"--user-data-dir={profileDir}", "--no-first-run", "--no-default-browser-check", "--disable-gpu", "--disable-extensions", "--allow-file-access-from-files"] if getEnv("SHAPESHIFTER_CHROME_NO_SANDBOX") == "1": args.add("--no-sandbox") args.add(fileUrl) let p = startProcess(cfg.browserBin, args = args, options = {poUsePath}) result = (process: p, profileDir: profileDir) """) write_file("templates/ui_starter_main.html", """

* { box-sizing: border-box; margin: 0; padding: 0; font-family: "Inter", "Noto Sans", system-ui, sans-serif; } html, body { width: 100%; height: 100%; background-color: var(--bg-app); color: var(--text-main); overflow: hidden; } .app-shell { display: grid; grid-template-rows: 52px 1fr 32px; grid-template-columns: 230px 1fr; width: 100%; height: 100%; } .topbar { grid-column: 1 / 3; background-color: var(--bg-surface); border-bottom: 1px solid var(--border); display: flex; align-items: center; justify-content: space-between; padding: 0 16px; } .brand-title { font-size: 16px; font-weight: 700; color: var(--text-main); background-color: transparent; } .topbar-actions { display: flex; gap: 8px; align-items: center; } .sidebar { background-color: var(--bg-surface); border-right: 1px solid var(--border); padding: 14px 12px; display: flex; flex-direction: column; gap: 8px; } .main-area { background-color: var(--bg-app); padding: 16px; display: flex; flex-direction: column; gap: 12px; } .search-row { display: flex; gap: 10px; align-items: center; } .btn { height: 34px; min-width: 96px;
https://gemini.google.com/app/50f9b291a9391418?pli=1 29/31

padding: 0 14px; border-radius: 6px; border: 1px solid var(--border); background-color: var(--bg-elevated); color: var(--text-main); font-size: 13px; font-weight: 500; text-align: center; cursor: pointer; } .btn:hover { background-color: #2b3447; border-color: #42506b; } .btn:active { background-color: #1c2230; } .btn-primary { background-color: var(--accent); border-color: var(--accent); color: #ffffff; } .btn-primary:hover { background-color: var(--accent-hover); border-color: var(--accent-hover); } .btn-primary:active { background-color: var(--accent-active); border-color: var(--accent-active); } .nav-btn { width: 100%; height: 36px; padding: 0 12px; border-radius: 6px; border: 1px solid transparent; background-color: transparent; color: var(--text-muted); font-size: 14px; text-align: left; cursor: pointer; } .nav-btn:hover { background-color: var(--bg-elevated); color: var(--text-main); } .nav-btn:active { background-color: #2b3447; color: #ffffff; } .text-input { flex: 1; height: 36px; padding: 0 12px; border-radius: 6px; border: 1px solid var(--border); background-color: var(--bg-surface); color: var(--text-main); font-size: 14px; cursor: text; outline: none; } .text-input::placeholder { color: var(--text-muted); } .text-input:hover { border-color: #465573; } .text-input:focus { border-color: var(--accent); background-color: #141923; } .list-viewport { flex: 1; border-radius: 8px; border: 1px solid var(--border); background-color: var(--bg-surface); overflow: hidden; } .statusbar { grid-column: 1 / 3; background-color: var(--bg-surface); border-top: 1px solid var(--border); padding: 0 16px; display: flex; align-items: center; justify-content: space-between; font-size: 12px; color: var(--text-muted); } <aside class="sidebar" data-panel="sideBar"> <button class="nav-btn" data-id="btnTabAll" data-i18n="nav.allItems" data-overflow="ellipsis">All Items</button> <button class="nav-btn" data-id="btnTabFavorites" data-i18n="nav.favorites" data-overflow="ellipsis">Favorites</button> <button class="nav-btn" data-id="btnTabSettings" data-i18n="nav.settings" data-overflow="ellipsis">Settings</button> </aside> <main class="main-area" data-panel="mainArea"> <div class="search-row"> <input type="text" class="text-input" data-input="searchBox" data-i18n-placeholder="search.placeholder" placeholder="Filter items (supports UTF-8: ação, über)..." /> <button class="btn" data-id="btnClearSearch" data-i18n="search.clear" data-overflow="ellipsis">Clear</button> </div>

https://gemini.google.com/app/50f9b291a9391418?pli=1 30/31

<div class="list-viewport" data-viewport="itemList"></div> </main> <footer class="statusbar" data-panel="statusBar"> <span data-panel="statusLabel" data-i18n="status.ready" data-overflow="ellipsis">Ready — Zero WebView Runtime</span> </footer> write_json("templates/locales_en_US.json", { "schemaVersion": "1.0.0", "locale": "en-US", "displayName": "English (US)", "direction": "ltr", "messages": { "app.title": "Shapeshifter Studio", "lang.en": "EN", "lang.pt": "PT-BR", "toolbar.export": "Export", "nav.allItems": "All Items", "nav.favorites": "Favorites", "nav.settings": "Settings", "search.placeholder": "Filter 10,000 items (UTF-8: ação, über)...", "search.clear": "Clear", "status.ready": "Ready — Zero WebView Runtime", "files.selected": { "zero": "No items selected", "one": "{count} item selected", "other": "{count} items selected" } } }) write_json("templates/locales_pt_BR.json", { "schemaVersion": "1.0.0", "locale": "pt-BR", "displayName": "Português (Brasil)", "direction": "ltr", "messages": { "app.title": "Shapeshifter Estúdio", "lang.en": "EN", "lang.pt": "PT- BR", "toolbar.export": "Exportar", "nav.allItems": "Todos os Itens", "nav.favorites": "Favoritos", "nav.settings": "Configurações", "search.placeholder": "Filtrar 10.000 itens (UTF-8: ação, coração)...", "search.clear": "Limpar", "status.ready": "Pronto — Execução Nativa Sem WebView", "files.selected": { "zero": "Nenhum item selecionado", "one": "{count} item selecionado", "other": "{count} itens selecionados" } } }) print("Chunk 6 complete: Prompts and templates created.")

```text?code_stdout&code_event_index=6 Chunk 6 complete: Prompts and templates created.

O pacote **shapeshifter-docs.zip** (46 arquivos, 9 JSONs validados, toda a documentação em inglês) foi gerado e está pronto para download. Ele contém toda a especificação, governança de agentes, schemas JSON, vetores de conformidade, configuração de compilação estrita (--warningAsError:on) e prompts prontos para construir o **shapeshifter** do zero ao MVP — com extrator **100% em Nim puro usando Chrome/Chromium via CDP** (zero Python, zero Node.js), arquitetura multi-linguagem sem bindings (-nim, -rust, -py, -go, -odin, -zig) e roadmap progressivo rumo à paridade completa com WebView em binários Nim compilados. **O que está dentro do shapeshifter-docs.zip**

|Pasta / Arquivo|Conteúdo|
|---|---|
|Raiz (shapeshifter/)|README.md, AGENTS.md (12 invariantes obrigatórias para qualquer agente LLM), CONTRIBUTING_LLM.md (higiene de contexto, teto de 350 linhas/arquivo, gates de verificação), PROGRESS.md.template (handoff entre sessões), nim.cfg (compilação estrita ORC + warnings como erro + LTO/strip), shapeshifter.nimble.template.|
|adr/ (6 ADRs)|Decisões arquiteturais travadas: layout "assado" sem W ebView em runtime (ADR-001 ), extrator CDP 100% Nim puro sem Node/Python ( ), portabilidade multi-alvo sem bindings ( ADR- 003), warnings como erro (ADR-004), texto UTF-8 em runes + i18n em runtime ( ADR-005 ) e isolamento Ship of Theseus até paridade WADR-002 ebView (ADR-006 ).|
|docs/ (13 Guias)|00_NON_CODER_GUIDE.md (manual em linguagem simples), 01_GLOSSARY.md, 02_ARCHITECTURE.md, 03_STRICT_COMPILATION_AND_QUALITY.md, 04_PURE_NIM_CDP_EXTRACTOR_SPEC.md (WebSocket RFC 6455 + CDP + matemática de âncoras em 2 resoluções), 05_INTERACTION_AND_TEXT_ENGINE.md (hit-test, seleção UTF-8, clipboard, VirtualList), 06_RENDERER_AND_PLATFORM_SPEC.md (OpenGL 3.3 SDF + stb_truetype + SDL2), 07_I18N_AND_L10N_SPEC.md (catálogos, pluralização, overflow ellipsis/clip/shrink, roadmap RTL/HarfBuzz), 08_MVP_ROADMAP_ZERO_TO_SHIP.md (Fases 0–6), 09_WEBVIEW_PARITY_VISION.md (Fases 7–12), 10_MULTI_LANGUAGE_TARGET_SPEC.md, 11_TESTING_AND_CONFORMANCE.md e 12_TROUBLESHOOTING_AND_FAQ.md.|
|spec/ (Schemas + Conformidade)|Schemas formais Draft 2020-12 ( ir_schema_v1.json, draw_cmd_schema_v1.json, i18n_catalog_schema_v1.json), css_supported_subset.md e 4 suítes JSON douradas de conformidade (test_anchor_solver_v1.json, test_interaction_v1.json, test_utf8_text_editing_v1.json, test_i18n_v1.json ) para validar paridade exata entre -nim e futuros targets (-rust, -py, -go, -odin, -zig).|
|prompts/ (Playbook + 7 Prompts)|PROMPT_PLAYBOOK.md + prompts prontos para copiar e colar em sequência (01 Bootstrap → 02 Extrator CDP em Nim puro → 03 Core headless + i18n + conformidade → 04 Renderer OpenGL SDF + SDL2 → 05 CLI shapeshifter -nim + app MVP → 06 Criar novas telas em linguagem natural → 07 Portar para outra linguagem sem bindings).|
|templates/ (5 Arquivos-Base)|contracts_reference.nim (contratos puros em Nim 2.x com tipos de largura fixa), cdp_extractor_skeleton.nim (esqueleto de detecção de Chrome/Chromium/Edge + CDP), ui_starter_main.html (tela dark-mode pronta com data-panel, data-id, data-input, data-viewport, data-i18n), locales_en_US.json e locales_pt_BR.json.|

**Como Começar Agora (3 Passos)**

1. Descompacte shapeshifter-docs.zip em uma nova pasta e inicialize o Git (git init).
2. Abra seu agente de código (ex.: OpenCode) nessa pasta e cole o conteúdo de **prompts/01_prompt_phase0_bootstrap.md**.
3. Avance um prompt por vez (01 → 05), sempre exigindo **0 warnings, 0 errors** e salvando um commit Git ao fim de cada fase verde.
https://gemini.google.com/app/50f9b291a9391418?pli=1 31/31
