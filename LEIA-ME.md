# Minhas Finanças

App local para controlar entradas e saídas por categoria. Os dados ficam só no seu computador, separados por perfil em `perfis/<nome>/` (lançamentos em `dados/financas.db` e extratos em `extratos/`).

## Como abrir (Windows)

**Jeito mais fácil:** baixe o instalador em https://github.com/Leonardolga/minhas-financas/releases/latest/download/Instalar-Minhas-Financas.exe, dê dois cliques e siga o assistente (Avançar, Instalar, Concluir). Ele instala em Documentos\Financas, cria os atalhos e não pede administrador. Para desinstalar, use "Adicionar ou remover programas" do Windows; os dados (pasta perfis) e os backups não são apagados.

**Sem instalador (ZIP):**

1. Não precisa instalar o Python. Dê dois cliques em `iniciar.bat` (só na primeira vez).
   - Se o Windows mostrar "O Windows protegeu o computador", clique em **Mais informações** e depois em **Executar assim mesmo**.
   - Se o computador já tiver Python 3.11 ou mais novo, ele é usado. Se não tiver, o `iniciar.bat` baixa um Python portátil que fica só dentro da pasta `ferramentas` do app (não instala nada no Windows e não pede administrador). Precisa de internet nessa primeira vez.
   - Ele prepara o ambiente (leva alguns minutos) e cria o atalho **Minhas Finanças** na área de trabalho.
2. Depois, abra sempre pelo atalho. O app abre no navegador em http://localhost:8501 e roda escondido, sem janela preta.
   - Se o app já estiver aberto, o atalho só abre o navegador nele.
   - Para desligar de vez, use **⏻ Fechar o app** na barra lateral. Se só fechar a aba, o app se desliga sozinho 10 minutos depois (menos com o acesso pelo celular ligado).

## O que já tem

- **Ajuda dentro do app:** no primeiro acesso de cada perfil aparece um tour rápido de boas-vindas (dá para pular e rever em ❓ Ajuda). A página **❓ Ajuda** tem perguntas frequentes com busca, e cada página tem um botão **❓ Como usar** no canto de cima. Páginas sem dados explicam o que fazer e levam direto ao próximo passo.
- **Perfis:** ao abrir, escolha de quem são as finanças (ex.: Ana, Vó) ou crie um perfil novo, que começa do zero. Para trocar, use "Trocar perfil" na barra lateral. Cada perfil pode ter senha (na barra lateral, "Proteger com senha"). Com senha, o banco de dados e os extratos/faturas do perfil ficam **criptografados** no disco (arquivos `.cripto`, AES-256): fora do app ninguém consegue ler. Ao criar a senha o app mostra uma **chave de recuperação** uma única vez; anote. Se esquecer a senha, use "Esqueci a senha" com essa chave. Sem a senha e sem a chave, os dados não podem ser recuperados.
- **Painel:** resumo do mês com variação em relação ao mês anterior, despesas por categoria, gráfico mês a mês (entradas x saídas) e comparação ano a ano pela média mensal, sempre com % de melhora ou piora.
- **Lançamentos:** cadastrar entradas e saídas com data, valor, descrição e categoria; ver o mês com totais de entradas, saídas e saldo; editar e excluir.
- **Contas (vários bancos):** cada extrato fica ligado a uma conta (banco + número, que vem no OFX), com nome editável em Ajustes › Contas. Com duas contas ou mais, a barra lateral ganha o filtro **Conta**, que vale para todas as páginas. O Resumo mostra o quadro **Por conta** (entradas, saídas e o saldo do último extrato). Quando o mesmo valor sai de uma conta sua e entra em outra em até 2 dias, o app pergunta se é transferência entre contas; confirmada, ela sai dos totais. A mesma transação em bancos diferentes não é mais confundida com repetida.
- **Gráficos (1.14):** Painel com Ritmo do mês (gasto somado dia a dia x média x previsão), mapa de calor que compara cada categoria com a própria média, Sobrou ou faltou, Contas fixas x dia a dia por mês, Saldo das contas ao longo do tempo, PIX por pessoa (mês ou ano) e gráfico de cada meta no tempo.
- **Correção (1.14.1):** o app não abria num PC novo porque o Streamlit fazia, escondido, a pergunta de e-mail do primeiro uso. Agora ela está desligada; se a preparação parou no meio, o atalho refaz; se o app não responder em 3 minutos aparece um aviso, e o registro fica em app.log.
- **Correção (1.14.2):** se a preparação parou no meio (erro "failed to locate pyvenv.cfg"), ela apaga o ambiente quebrado e cria de novo; se o Python do PC não servir, usa o Python portátil. Os detalhes ficam em preparar.log. Testado automaticamente num Windows do GitHub a cada mudança.
- **Calculadora (1.15):** nova página (Dia a dia › 🧮 Calculadora) para cadastrar saldo/entradas e contas do mês, editar ou excluir cada item, ver quanto sobra ou falta e um gráfico de pizza. Pode trazer as contas que se repetem nos extratos. Não mexe nos lançamentos.
- **Correção (1.15.1):** a preparação dentro do instalador falhava em PCs sem Python. Agora o instalador roda em 64 bits, a preparação sempre usa um cmd e um Python portátil de 64 bits e o uv é extraído sem depender do Expand-Archive. Testado no Windows do GitHub instalando de verdade, com e sem Python, em pasta com acento e espaço.
- **Correção (1.15.2):** causa real achada pelo preparar.log: a proteção RedirectionGuard do instalador (herdada pela preparação) bloqueava os atalhos de pasta do Python portátil (erro 448, comum com Documentos no OneDrive). O instalador agora desliga essa proteção e roda a preparação como o usuário.
- **Usar a sobra (1.16):** a Calculadora ganhou abas. Na aba "Usar a sobra" você cadastra reservas e gastos extras (editar e excluir), vê quanto já tem destino, quanto ainda está livre, uma pizza da divisão e um aviso se os planos passarem da sobra.
- **Tour (1.16.1):** novo passo "5. Planeje o mês" (Orçamento, Metas, Calculadora e Usar a sobra). Quem já tinha visto o tour recebe uma vez a janela "O que há de novo" (ajuda.TOUR_VERSAO / NOVIDADES).
- **1.16.2:** some do app.log o aviso inofensivo "Could not get FontBBox" do leitor de PDF.
- **1.16.3:** volta o menu ⋮ (canto de cima, à direita) com a troca de tema claro/escuro, que tinha sumido com a barra minimalista.
- **Vários de uma vez (1.17):** em Lançamentos dá para marcar várias linhas e trocar a categoria de todas (ou excluir), com opção de lembrar como regra nas próximas importações.
- **1.17.1:** o atalho agora abre o navegador ele mesmo (pelo Windows) quando o app responde, em vez de depender do Streamlit escondido; plano B lendo o app.log se a checagem pela rede falhar.
- **Filtro de cartão (1.18):** a aba Cartão de crédito do Painel ganha o filtro Cartão (Todos ou um cartão: banco + final) quando há faturas de mais de um cartão. Corrige também a aba Evolução, que dava erro desde a 1.16 (nome de cor repetido em graficos.py; agora há teste para isso).
- **Fatura de qualquer banco (1.19):** faturas em PDF que não são do Itaú passam por um leitor genérico (data, descrição, valor, parcela, estorno; banco, final do cartão, vencimento e total quando achados). Antes de importar a pessoa confere numa tabela editável e marca "Conferi"; o app avisa quando a soma não bate com o total. Testado só com PDFs inventados.
- **1.19.1:** nomes de categoria sempre com a primeira letra maiúscula (as antigas são corrigidas ao abrir) e categorias criadas pela pessoa ganham ícone pelo nome (💈 cabeleireiro/salão/barbearia, 🏋️ academia, ⛽ combustível, ✈️ viagem etc.) em vez da etiqueta genérica.
- **1.19.2:** instalação mais rápida: as bibliotecas são instaladas com o uv (baixa em paralelo) e só quando o requirements.txt muda; ao abrir o app não roda mais o pip toda vez. No Windows de teste do GitHub a preparação caiu de ~40 s para ~18 s e a instalação completa de ~55 s para ~30 s.
- **1.20.0:** instalador completo: traz o Python e as bibliotecas dentro (instalador\embutir.ps1 monta no GitHub; ~85 MB). Instalar não baixa nada; o preparar.bat cria o .venv a partir de ferramentas\embutido com --system-site-packages. Sem a pasta embutido (iniciar.bat, versões antigas) continua o caminho pela internet.
- **1.21.0:** leitor genérico entende fatura com vários cartões (titular + adicionais): cada bloco "cartão final XXXX" vira uma fatura separada (filtro Cartão do Painel), confere o total de cada cartão, ignora a seção de parcelas das próximas faturas e lê páginas em duas colunas (acha a divisa sozinho). Testado com faturas inventadas de 3 cartões (tests/faturas_falsas.py).
- **1.22.0:** acesso pelo celular no Wi-Fi de casa (Ajustes › Celular, celular.py): desligado por padrão; com código de acesso (PBKDF2, bloqueio após 5 erros), QR code (segno) e token no endereço para "Adicionar à tela inicial"; abrir.vbs usa 0.0.0.0 só quando config.json tem celular_ligado; o próprio PC entra direto; botão Reiniciar o app; Fechar o app só no PC.
- **1.23.0:** modo celular (e_celular pelo User-Agent; ?celular=1/0 força): barra no topo com mês ◀ ▶ e ➕ novo lançamento, cabeçalho compacto (❓ guarda a explicação), cartões do Resumo e de Lançamentos 2 por linha sem mini-gráficos (CSS em .st-key-kpis), filtros de Lançamentos recolhidos e tabela só com data, descrição e valor. No PC nada muda.
- **1.23.1:** página em branco no Windows: o servidor parava de aceitar conexões depois de um "WinError 64" (conexão derrubada antes de ser aceita; o laço Proactor do asyncio fecha a porta). O app agora abre por rodar.py, que usa o laço Selector no Windows. Pasta app-android/ (app Android) fica fora do instalador e do atualizador.
- **1.25.0:** Regras gerais novas (valem para lançamentos novos, não mudam os já importados): Credicard e Itaú Visa = Cartão de crédito; CPFL/luz e juros do limite = Contas e serviços; seguros = Seguro; Receita Federal/DARF = Impostos; saque = Saque em dinheiro; capitalização = Poupança; Mercadão = Mercado; Magalu = Compras. PIX pago com cartão de crédito (o crédito liberado e o PIX) fica fora dos totais, porque o gasto aparece na fatura. App Android 0.3.4 com as mesmas regras.
- **1.25.1:** Lançamentos: o filtro "Categorias" mostra todas as categorias, não só as que já têm lançamento no período.
- **1.26.0:** Categorias › Compartilhar / trazer: "Trazer regras de um arquivo" lê um arquivo de regras (de outra pessoa, do celular ou preparado para o perfil), cria as categorias que faltam, grava as regras e os nomes que não contam (entre contas) e recategoriza o que estava em Outras ou PIX. App Android 0.3.7 com o mesmo botão (Mais › Compartilhar ou trazer regras).
- **1.27.1:** a aba "Compartilhar / trazer" de Categorias passou a se chamar "📤 Exportar / importar categorias" (mesmo nome no celular, em Mais). App Android 0.3.10.
- **1.28.0:** encerramento (encerrar.py): botão **⏻ Fechar o app** à vista na barra lateral e na tela de perfis; tela de despedida no lugar do aviso de conexão perdida; sem nenhuma aba conectada por 10 minutos seguidos (20 verificações de 30 s, então suspensão do PC e recarregar a página não derrubam), o app se desliga sozinho, menos com o acesso pelo celular ligado. Na próxima abertura ele passa pela atualização.
- **1.29.0:** fatura do cartão **Nubank** em PDF com leitor próprio (confere a soma das compras com "Total de compras" + "Outros lançamentos" do resumo; titular e adicional viram cartões separados, cartões virtuais ficam no do titular) e extrato do **Banco do Brasil** em PDF (histórico + detalhe; nome do titular cortado no Pix vira o nome inteiro; saldo final do extrato). Conferidos com um PDF real de cada (67 compras; 32 lançamentos com saldo final batendo). Nomes do titular agora comparam sem "de/da/do". App Android 0.3.12 com os mesmos leitores (o extrato do BB é lido na ordem de texto do pdfium).
- **1.30.0:** metas com **parte da poupança** (migração v18, metas.parte em %): cada meta soma só a parte escolhida de cada transferência para a poupança (ex.: 60% Viagem, 40% Reserva); o formulário sugere o que sobra e avisa se as metas passam de 100%. "Levar para o celular" manda o valor inicial e como somar. App Android 0.3.13: metas também somam a poupança sozinhas (banco v4: usar_poupanca, parte, criada).
- **1.31.0:** página **📅 Calendário** (Dia a dia, calendario.py): cada dia do mês com o que entrou (+), o que saiu (−) e o saldo no fim do dia (verde positivo, vermelho negativo), a partir do saldo das contas (OFX/BB) ou, sem saldo, a sobra acumulada do mês; escolher um dia mostra os lançamentos. Aba **🔮 Projeção** do mês seguinte pelos 3 meses completos anteriores: o que se repete cai no dia de costume (🔒 fixa ou 🔀 variável), o resto pela média por dia, aviso do dia em que o saldo fica negativo. App Android 0.3.14: Planejar › Calendário com o mesmo cálculo.
- **1.32.0:** **emoji à escolha** em cada categoria (migração v19, categorias.icone; visual.EMOJIS com 200+ emojis em 10 grupos; visual.icone usa a escolha do perfil aberto): seletor ao criar e "Trocar o emoji de uma categoria"; o emoji vai junto em Exportar categorias e em Levar para o celular. Calendário: sem saldo do banco, o mês começa com o **saldo final do mês anterior** (tudo o que entrou − saiu antes), e a projeção parte dele. App Android 0.3.15: o mesmo (banco v5, seletor de emoji em Categorias).
- **1.68.0:** Telas mais limpas e rápidas. No Início, o guia vira uma linha e os números aparecem primeiro. Título menor no topo. Sem o saldo do banco, o Calendário não estima saldo. A previsão calcula mais rápido, Gráficos monta só a aba aberta e, no celular, Lançamentos não busca tudo de novo a cada toque (Android 0.3.57).
- **1.67.0:** Um lápis só para um ou vários lançamentos: marque na coluna ✔ e clique em ✏️ Editar. Com vários, a janela muda a categoria, o "Esse gasto é" ou exclui, e o quadro que ficava embaixo da lista saiu. No celular é igual (Android 0.3.56).
- **1.66.0:** Lançamentos mais fácil de usar. No PC a lista aparece primeiro, a categoria é trocada na própria linha (dá para criar uma nova ali), o ✏️ abre a edição numa janela e os filtros extras ficam em "Mais filtros". No celular os filtros ficam no botão "Filtros" (com Entradas e Saídas) e a categoria aparece primeiro em cada linha (Android 0.3.55).
- **1.65.0:** Restaurar um backup não é mais desfeito pela sincronização. Lançamento feito à mão não duplica ao importar o extrato. A mesma conta com nomes diferentes no PC e no celular não duplica. Botão para desfazer a última sincronização. A senha e o acesso do Drive ficam trancados pelo Windows.
- **1.64.1:** A pergunta de frequência aparece também nas entradas ("Essa entrada é"), e a previsão respeita a resposta.
- **1.64.0:** Telas padronizadas: criar categoria é igual em todo o app (nome e emoji), a pergunta "Esse gasto é" tem as mesmas quatro respostas em todo lugar, excluir pede confirmação. Corrigido erro ao categorizar depois de sincronizar.
- **1.63.2:** Nos grupos, dá para marcar a frequência de todas as compras de uma vez e depois ajustar as diferentes.
- **1.63.1:** Em grupos com várias compras, a frequência agora é marcada compra por compra.
- **1.63.0:** Ao categorizar pendentes, dá para dizer se o gasto é de todo mês, do dia a dia ou só desta vez.
- **1.62.1:** A tela do navegador depois do login no Google ganhou um visual claro.
- **1.62.0:** Sincronização automática pelo Google Drive no PC e no celular: entre com o Google uma vez (Ajustes, Sincronizar) e escolha uma senha; depois atualiza sozinho ao abrir e a cada mudança. Não precisa mais de pasta nem de botão.
- **1.61.1:** O app abre sempre no Início; o orçamento fica como passo sugerido.
- **1.61.0:** Categorizar pendentes (um grupo de cada vez, PC e celular); importação de extrato grande muito mais rápida; números grandes não são mais cortados no Início.
- **1.60.0:** Botão Sincronizar no PC e no celular: junta os dados por um arquivo trancado com senha no seu Google Drive (vale a mudança mais recente; dá para desfazer).
- **1.59.0:** Fechamento do mês (Planejar): o que o app previa x o que aconteceu, conta por conta, e marcar o que foi exceção para não entrar nas próximas projeções.
- **1.58.0:** conferência do saldo: diz se os lançamentos fecham com o banco (em Contas e depois de importar) e onde olhar quando não fecham.
- **1.57.0:** em "Falta pagar neste mês" dá para pesquisar uma conta já paga e repetir, ou escrever uma nova.
- **1.56.0:** projeção do próximo mês só conta despesa que veio nos 2 últimos meses; as outras ficam como sugestão para incluir.
- **1.55.2:** colunas de valores das tabelas ordenam pelo número ao clicar no título.
- **1.55.1:** clicar no título da coluna de mês ou de data nas tabelas ordena na ordem do calendário.
- **1.55.0:** menu novo com 5 lugares (Início, Lançamentos, Planejar, Gráficos e avisos, Ajustes e ajuda), páginas em abas, mês e Importar no topo.
- **1.54.0:** aviso de carregando por cima da tela enquanto lê e importa extrato ou fatura.
- **1.53.0:** calendário põe cada conta no dia certo: dia fixo, N-ésimo dia útil ou dia da semana do mês.
- **1.52.0:** previsão do mês = já gasto + lista "Falta pagar neste mês", que dá para desmarcar, corrigir e completar.
- **1.51.1:** previsão de gastos conta até o último gasto do extrato, não até hoje, quando o extrato está atrasado.
- **1.51.0:** projeção do calendário olha 6 meses, parte do total de um mês típico e não conta salário em dobro.
- **1.50.1:** ao responder "É a mesma" em Nomes parecidos (e ao usar a sobra na Calculadora), a tela não volta mais para a primeira aba.
- **1.50.0:** reconhece a mesma empresa escrita de jeitos diferentes: junta o certo, pergunta a dúvida, tem revisão em Categorias › Nomes parecidos e a categoria vale para o grupo.
- **1.49.0:** separa a compra de todo mês dos pedidos extras na mesma loja; dá para marcar o lançamento como conta fixa ou dia a dia (celular 0.3.34).
- **1.48.0:** projeção do próximo mês mais certeira: 4 meses, salário em duas partes, compra grande que não se repete fica de fora (celular 0.3.33).
- **1.47.0:** calendário maior e com legenda (▲ entrou, ▼ saiu, saldo); Resumo, Painel e Insights bem mais rápidos com muitos meses de extrato (celular 0.3.31).
- **1.46.2:** se o extrato da conta for enviado na aba da fatura (ou a fatura na aba do extrato), o app avisa em vez de tentar ler (celular 0.3.30).
- **1.46.1:** corrige o erro ao escolher um dia do próximo mês no Calendário.
- **1.46.0:** aplicação e resgate de CDB reconhecidos (inclusive nos já importados), fora dos gastos e da renda, com o quadro Investimentos no Resumo; categoria Depósito, de entrada e de saída (celular 0.3.29).
- **1.45.0:** Criar categoria ao mudar lançamento: formulário (novo/editar/calendário) tem campo "Ou crie uma categoria nova"; vários marcados têm "Criar categoria nova". Celular 0.3.28: item na lista de categorias de editar, marcados e fatura.
- **1.44.0:** Vários extratos de uma vez (app.revisar_extratos: uma conta por banco/número, linhas repetidas entre arquivos marcadas como já importadas; "Da pasta extratos" continua um a um). Celular 0.3.27: escolhe vários e confere um por vez.
- **1.43.0:** Trocar a categoria leva junto os lançamentos de mesma descrição, antigos inclusive (db.mudar_iguais / Banco.mudarIguais): só os que estavam na categoria antiga ou em "Outras" (exceções ficam), PIX sem nome fica de fora, vira regra, botão para desfazer. Android 0.3.26.
- **1.42.0:** Revisão do extrato com "Agrupar por" (descrição, pessoa, categoria): marcar Importar ou trocar a categoria vale para o grupo (app.revisar_lancamentos; celular: chips Lista/Por descrição/Por categoria com caixa por grupo, Android 0.3.25). Fatura em CSV: vencimento tirado do nome do arquivo (faturas.vencimento_do_nome) quando combina com as compras. "Criar categoria" na própria revisão (popover no PC, item no topo da lista no celular) já associando.
- **1.72.0:** Fatura volta a contar no mês do VENCIMENTO, como o "Controle de Gastos" do banco (escolha do Leo); o pagamento sai do mês em que aparece no extrato (pago_em).
- **1.41.0:** Fatura conta no mês em que foi paga (escolha do Leo): analise.datas_de_pagamento casa cada fatura com o pagamento no extrato (±20 dias, mesmo valor primeiro); listar_faturas/itens_fatura trazem conta_em (sem pagamento = vencimento), usado em com_faturas e gastos_detalhados. A aba do cartão continua por vencimento. Android 0.3.24: datasDePagamento / faturasQueContam.
- **1.40.0:** Correção: o pagamento de um cartão sem fatura importada (ex.: Porto) sumia dos gastos quando havia fatura de outro cartão no mês. Agora só sai o pagamento da fatura importada (analise.pagamento_coberto: emissor na descrição, valor igual ou descrição genérica). Android 0.3.23: pagamentoCoberto.
- **1.39.0:** Avaliação das telas (pedido do Leo): analise.com_faturas / Banco.lancamentos_com_faturas = regra única (pagamento do cartão sai, compras da fatura entram na categoria) em Resumo, Painel, Orçamento, média do orçamento e relatório; Lançamentos avisa as compras do cartão fora da lista. Menu com expanded=True (sem "View more"), CSS_GERAL (envio de arquivo em português, barra do orçamento colorida), "Sobrou/Faltou no mês", previsão laranja no Ritmo do mês, tabela de lançamentos maior com dia da semana e sem "Outros" no tipo, modo celular (título, rótulos, "Ver" na linha), Insights junta nomes iguais e nome_exibicao nas parcelas. Android 0.3.22: abas de Planejar roláveis, botão + redondo com letra grande, saldo do calendário "2,4k", cartões de Importar com ícone ao lado do título.
- **1.38.0:** Fatura do Itaú com cartões adicionais: o leitor parava no subtotal "Lançamentos no cartão (final X)" do titular e perdia os adicionais; agora segue bloco a bloco ("NOME (final X)" = cartão do item, subtotais guardados) e lê também "Lançamentos: produtos e serviços". Testes com arquivos grandes inventados (tests/arquivos_grandes.py: 1 ano de extrato em 9 formatos e faturas de 4 cartões em PDF e CSV; os mesmos arquivos em app-android/test/amostras/grandes). Android 0.3.21: o mesmo.
- **1.37.0:** Mais bancos: extrato em CSV do Inter, C6 Bank, Mercado Pago e PicPay (importador.CABECALHOS_CSV/ler_csv_conhecido, com saldo quando o arquivo traz) e fatura do cartão em CSV do Nubank, Inter, C6 e XP (faturas.ler_fatura_csv; vencimento = última compra + 7 dias, para conferir). Fatura escolhida na aba do extrato gera aviso. Formatos de projetos abertos, testados com arquivos inventados (tests/test_outros_bancos.py). Android 0.3.20: o mesmo (outros_bancos_test.dart).
- **1.36.0:** Calendário do mês de hoje: o que se repete todo mês (projecao dos 3 meses anteriores) e cai depois de hoje, mas ainda não veio, entra nos dias que faltam como 🔁 esperado (calendario.esperados_do_mes; conta no saldo previsto, não nos totais). Android 0.3.19: esperadosDoMes.
- **1.35.0:** Calendário com saldo de verdade: o PDF do Itaú passa a trazer o saldo (linha de saldo do dia mais recente); ao abrir o Calendário, uma vez por perfil, o app lê o saldo dos extratos já guardados (config saldos_guardados_lidos); botão "Informar o saldo de hoje da conta" (db.definir_saldo_conta); reabrir um extrato também atualiza o saldo. Dias que ainda não chegaram mostram o saldo previsto (tracejado). Valores abaixo de R$ 10 com centavos (+0,03 em vez de +0). Android 0.3.18: o mesmo (menos a leitura dos guardados).
- **1.34.0:** Painel › 🏦 Contas bancárias (contas_bancarias.py): cada conta separada (entrou, saiu, sobrou, saldo no fim do mês ou hoje, categorias, mês a mês, transferências entre contas à parte) e todas lado a lado. App Android 0.3.17: Mais › Contas bancárias (lib/contas_bancarias.dart).
- **1.33.0:** Calendário editável: em qualquer dia dá para adicionar, editar (✏️) ou excluir (🗑️) entradas e saídas. Dia que já chegou = lançamento de verdade; dia futuro = **previsto** (migração v20, tabela previstos), que entra no saldo do calendário (dias tracejados) e na projeção, mas não nos totais do mês. Clicar no quadrinho do dia abre o dia (componente st.components.v2). "Levar para o celular" leva os previstos. App Android 0.3.16: o mesmo (banco v6, previstos; tocar num lançamento do dia abre a edição).
- **1.24.0:** Backup e atualizações › 📱 Levar para o celular: gera um arquivo .mfbk criptografado (senha da pessoa, PBKDF2 150 mil + AES-GCM) com os dados do perfil no formato do app Android, que restaura em Mais › Cópia de segurança. App Android 0.3.0: contas por banco, PIX por pessoa, transferências entre contas fora dos totais, gráficos, cobranças para conferir, marcar vários lançamentos, tour, ajuda e perfis.
- **Previsão (1.13):** a previsão de gastos mistura o ritmo do mês com a média dos meses anteriores, conta as fixas pela média (inclui parcelas), não deixa compra grande isolada inflar o resto do mês e mostra a margem de erro (± %) medida nos seus próprios meses anteriores.
- **Layout (1.12):** Resumo mais curto (previsão no topo, barra "Do que entrou, para onde foi", quadros que só aparecem quando têm conteúdo), avisos sem repetição, Categorias em abas com busca nas regras, Lançamentos com o valor ao lado da descrição, Orçamento com o gasto do mês e a barra de uso.
- **Planejar o mês:** no Resumo, a **previsão** de como o mês deve fechar no ritmo atual (com as contas fixas que ainda faltam), o quadro **Contas fixas x dia a dia** (quanto sobra depois das fixas; a lista de fixas se ajusta em Categorias), aviso de orçamento que deve estourar e o botão **📄 Baixar o relatório do mês (PDF)**. Em Insights, **Cobranças para conferir**: cobrança em dobro, conta bem acima do normal e assinatura nova. Em **Metas**, objetivos como uma viagem: quanto já juntou (somando as transferências para a poupança) e quanto guardar por mês.
- **Categorias:** categorias iniciais prontas, com opção de criar, renomear e excluir.
- **Importar › Fatura do cartão:** PDFs das faturas do cartão Itaú (uma por mês; pode escolher várias de uma vez). Cada fatura fica guardada em extratos/ano/mês do vencimento e aparece no **Painel › 💳 Cartão de crédito** do mês em que vence, com gráfico por categoria, evolução das faturas no ano e a lista de compras (categoria editável). Importar a mesma fatura de novo apenas a atualiza.
- **Importar › Extrato do banco:** OFX, CSV ou Excel (.xlsx) de qualquer banco (Santander, Bradesco, Banco do Brasil, Caixa, Nubank, Itaú...) e PDF do Itaú. O OFX reconhece o banco pelo código e aceita arquivos em Windows-1252. Planilha de formato novo: na primeira vez o app pergunta quais colunas são data, descrição e valor, e guarda o formato. PIX, boleto, débito e o nome da pessoa são reconhecidos no jeito de escrever de cada banco. Você revisa as categorias antes de salvar, e o app aprende suas escolhas para as próximas vezes. Lançamentos já importados não entram duas vezes.
- **Pasta de extratos:** cada extrato importado é guardado em `perfis/<nome>/extratos/ANO/MM - Mês/`. Se você soltar um extrato direto na pasta do app, o botão "Guardar nos extratos" na tela de importação move ele para a pasta do perfil aberto.
- **Base de empresas (1.27):** o gasto que nenhuma regra reconhece é procurado pelo nome (ou CNPJ de MEI) em `empresas.bin`, um resumo de cerca de 32 MB dos dados públicos de CNPJ da Receita Federal. Nome claro ganha a categoria; nome duvidoso vira palpite em "Ajude a categorizar"; pessoa ou nome vago fica como estava. As regras da pessoa valem antes, e a consulta é toda no aparelho. Em Lançamentos, "Reconheci N gastos" oferece arrumar os antigos.

## Atualizações automáticas

O código fica no GitHub (sem nenhum dado pessoal). Toda vez que o app abre pelo atalho, ele compara o arquivo `VERSAO` com o do GitHub e, se houver versão nova, baixa e troca só os arquivos do programa que mudaram. Nunca mexe em `perfis/`, `config.json`, `regras_pessoais.json` nem nos backups. Os arquivos antigos ficam em `.versoes/<versão>/`. Sem internet, o app abre normalmente na versão atual. O que aconteceu fica anotado em `atualizacao.log`.

- **Em outro computador:** baixe o código do GitHub (Code > Download ZIP), descompacte em Documentos e dê dois cliques em `iniciar.bat`. Não precisa instalar o Python.
- **Repositório privado:** cada computador precisa de um token de leitura (Backup > Atualizações > Acesso ao repositório).
- **Regras pessoais de categoria:** ficam em `regras_pessoais.json`, só no seu computador (lista de `["PALAVRA", "Categoria"]`).
- **Regras da comunidade:** em Categorias › Exportar / importar categorias, cada usuário gera um arquivo só com loja → categoria (sem valores, datas, entradas ou nomes de pessoas). Para juntar os arquivos recebidos: `python scripts/juntar_regras.py --gravar arquivo1.json arquivo2.json` (grava em `regras_comunidade.json`; conflitos ficam de fora para decidir à mão). Na versão seguinte, as regras novas valem só para o que cada pessoa ainda não decidiu.
- **Para publicar uma versão nova:** aumente o número em `VERSAO` e envie para o ramo `main`.

## Para desenvolvedores

```
pip install -r requirements.txt pytest
pytest tests
```

**Renovar a base de empresas** (umas duas vezes por ano; baixa 6,5 GB e leva uns 40 min, em Linux ou WSL):

```
pip install duckdb numpy
python scripts/montar_empresas.py /tmp/cnpj
pytest tests/test_empresas.py
```

Depois rode os testes do app Android com o arquivo novo: `test/amostras/empresas.tsv` guarda respostas da base de dezembro/2026 e precisa ser refeito junto.

## Backup

Todo dia, ao abrir, o app guarda uma cópia de todos os perfis num `.zip` em `Documentos\Financas Backups` (fica com os 14 mais recentes). No menu **Backup** dá para fazer um backup na hora, trocar a pasta (OneDrive ou pen drive protegem também contra defeito no PC) e restaurar um backup. Ao restaurar, os dados atuais não são apagados: ficam em `perfis-antes-da-restauracao-<data>`. Perfis com senha ficam criptografados também dentro do backup.

## Acesso pelo celular (Tailscale)

O app só aceita conexões do próprio PC. Para abrir de fora, sem expor nada na internet:

1. Crie uma conta em tailscale.com (entrando com Google ou Microsoft, **com verificação em duas etapas ligada** nessa conta).
2. Instale o Tailscale no PC e no celular e entre com a mesma conta nos dois.
3. Com o app aberto no PC, rode uma vez no Prompt de Comando: `tailscale serve --bg 8501`. Ele mostra o endereço, do tipo `https://nome-do-pc.xxxx.ts.net`. Se pedir para ativar HTTPS, autorize.
4. No celular, com o Tailscale ligado, abra esse endereço.

Para desligar o acesso: `tailscale serve reset`. Nunca use `tailscale funnel`: ele publica o app na internet aberta. O PC precisa estar ligado. Antes de ativar, coloque senha em todos os perfis.
- **1.73.0:** Conferência do app com o extrato (conferencia.extrato): ao ler um extrato, mostra o que sobra e o que falta por dia e valor, e apaga as sobras só com confirmação. Confere a leitura do PDF do Itaú com o saldo de cada dia (conferencia.leitura). Na mesma conta, importar vale por dia e valor, não pelo nome. A sincronização não duplica a mesma compra escrita de dois jeitos (sincronia.mesmas_compras).
- **1.74.0:** Mês futuro (calendario.mes_futuro): o Início mostra entradas de costume, contas fixas, boletos, anotados e fatura previstos; o Calendário mostra a projeção do próprio mês escolhido.
- **1.75.0:** A fatura aparece como "referente ao" mês anterior ao do vencimento (analise.referente_a); os totais continuam no mês do vencimento.
- **1.76.0:** Mês futuro editável: mudar, tirar e adicionar entradas e contas no Início (contas_pagar.mudar_item/tirar_item/adicionar_item). Conta mexida vira conta a pagar; mudanças por mês em pagmes_/pagdaqui_ e no que "costuma vir" em prevmud_ (viajam na sincronização).
- **1.77.0:** Contas a pagar mostra também o que se repete, o anotado e a fatura do mês (contas_pagar.a_vir); Paguei ou ✏️ passam a linha para as contas (assumir).
- **1.78.0:** Fatura paga num mês anterior ao do vencimento conta no mês em que foi paga, não no do vencimento (analise.conta_em).
- **1.79.0:** Aviso antes de contar em dobro: fatura igual em outro formato (repetidos.mesma_fatura), compra anotada x fatura, anotar o que já veio do extrato ou fatura, anotado x conta que se repete no mês futuro e no Falta pagar.
- O acesso pelo celular é por HTTPS (porta 8502, tls_celular.py) com certificado feito no próprio PC; o Streamlit fica sempre em 127.0.0.1.
