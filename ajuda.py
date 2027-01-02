"""Textos de ajuda do app: tour de boas-vindas, "para que serve" de cada página e perguntas frequentes.

Tudo em linguagem simples, para quem nunca usou o app e não tem ninguém para perguntar.
"""
import unicodedata

# ---- Tour de boas-vindas (aparece uma vez por perfil; dá para rever na página Ajuda) ----
TOUR = [
    ("👋", "Bem-vindo ao Minhas Finanças",
     "Aqui você vê **quanto entrou, quanto saiu e para onde foi o seu dinheiro**, mês a mês.\n\n"
     "🔒 Seus dados ficam **só neste computador**. Nada vai para a internet.\n\n"
     "Leva menos de um minuto. Se preferir, pule agora e reveja quando quiser em **❓ Ajuda**."),
    ("📥", "1. Traga seus gastos",
     "O jeito mais rápido é **importar o extrato do banco**: clique em **📥 Importar extrato ou fatura**, na barra da esquerda.\n\n"
     "- **Qualquer banco** (Santander, Bradesco, BB, Caixa, Nubank...): baixe em **OFX**, CSV ou Excel.\n"
     "- **Itaú** e **Banco do Brasil**: também aceitam o PDF.\n"
     "- **Fatura do cartão** (qualquer banco): em PDF, na aba *Fatura do cartão*.\n\n"
     "Não tem o arquivo? Dá para anotar à mão no botão **➕ Novo lançamento**, na barra da esquerda."),
    ("🏷️", "2. O app separa por categoria",
     "Cada gasto ganha uma categoria (Mercado, Saúde, Transporte...).\n\n"
     "Quando o app **não tem certeza**, ele pergunta na hora de importar. Responder é opcional, "
     "e cada resposta vira uma regra: da próxima vez ele já acerta sozinho.\n\n"
     "Errou alguma? Em **📒 Lançamentos**, clique na categoria da linha e escolha outra."),
    ("📅", "3. Escolha o mês na barra da esquerda",
     "Todas as páginas mostram o **mês escolhido no alto da barra lateral**.\n\n"
     "Use as setas **◀ ▶** para andar entre os meses, ou clique no nome do mês para escolher outro.\n\n"
     "Tem conta em **mais de um banco**? Importe o extrato de cada um: o filtro **Conta**, logo abaixo do "
     "mês, mostra um banco só ou todos juntos."),
    ("📊", "4. Veja para onde foi o dinheiro",
     "- **🏠 Início**: o mês numa olhada só, com a **previsão** de como o mês deve fechar, quanto foi para "
     "contas fixas e para o dia a dia, e o botão **📄 Relatório PDF**.\n"
     "- **📊 Gráficos**: gráficos e comparação com o mês e o ano anteriores. "
     "Verde é melhora, vermelho é piora.\n"
     "- **💡 Avisos**: cobranças para conferir, gastos fora do normal e onde dá para economizar."),
    ("🧮", "5. Planeje o mês",
     "- **🎯 Orçamento**: quanto você quer gastar em cada categoria. O app avisa antes de passar.\n"
     "- **🏁 Metas**: junte para uma viagem ou uma reserva; o app diz quanto guardar por mês.\n"
     "- **🧮 Calculadora**: cadastre o saldo e as contas do mês e veja na hora se **sobra ou falta**, "
     "com um gráfico de pizza. Na aba **🎯 Usar a sobra**, divida o que sobrou entre **reservas** e "
     "**gastos extras**.\n"
     "- **📅 Calendário**: o que entra e sai em cada dia, o saldo da conta (verde ou vermelho) e a "
     "**projeção do próximo mês**, com as contas fixas e variáveis marcadas.\n\n"
     "Tudo dá para **editar** (✏️) ou **excluir** (🗑️) depois."),
    ("❓", "Pronto!",
     "Comece importando um extrato. Se tiver dúvida, abra **❓ Ajuda** no menu: lá tem as perguntas "
     "mais comuns, com busca.\n\n"
     "Em cada página, o botão **❓** no canto de cima explica o que dá para fazer ali."),
]

# Suba TOUR_VERSAO quando o tour mudar: quem já viu o tour antigo recebe uma vez o aviso de NOVIDADES.
TOUR_VERSAO = 24
NOVIDADES = (
    "- **🧭 Menu novo, com 5 lugares**: Início, Lançamentos, Planejar, Gráficos e avisos, Ajustes e ajuda. Dentro de "
    "cada um, as páginas viram abas no topo. O antigo Painel agora é **Gráficos**, e os Insights são **Avisos**.\n"
    "- **📅 Dia certo no calendário**: conta que cai sempre no mesmo dia, no mesmo dia útil ou no mesmo dia da "
    "semana (como a 2ª terça) agora aparece nesse dia.\n"
    "- **🧾 Falta pagar neste mês**: a previsão do Resumo agora é o já gasto mais essa lista, que você ajusta: "
    "desmarque, corrija o valor ou inclua uma conta. " "Vem separado em contas certas (somam), pode acontecer (marque a que vai ter) e parou de vir.\n"
    "- **🔮 Projeção recalculada**: agora olha 6 meses, parte do que você costuma gastar num mês e não conta o "
    "salário em dobro quando o extrato muda o nome.\n"
    "- **🏪 Nomes parecidos**: a mesma empresa escrita de jeitos diferentes agora conta como uma só. O app junta o "
    "que é certo, pergunta na dúvida, e trocar a categoria de um vale para o grupo. Revise em "
    "**Categorias › Nomes parecidos**.\n"
    "- **🛒 Compra do mês x pedido extra**: na mesma loja, o app separa a compra que se repete dos pedidos fora "
    "da rotina. Para mudar, edite o lançamento em **Esse gasto é**\n"
    "- **🔮 Projeção mais certeira**: olha 4 meses, separa o salário pago em duas partes e deixa de fora compra "
    "grande que não se repete.\n"
    "- **📅 Calendário mais claro**: quadrinhos maiores, ▲ verde para o que entrou, ▼ vermelho para o que saiu e "
    "o saldo identificado, com legenda.\n"
    "- **⚡ Mais rápido** para quem tem muitos meses importados.\n"
    "- **📈 Investimentos**: aplicação e resgate de CDB são reconhecidos no extrato, ficam fora dos gastos e "
    "da renda e aparecem num quadro no Resumo (dá para voltar a contar lá mesmo).\n"
    "- **🏧 Depósito**: lançamento com \"depósito\" no extrato já vai para essa categoria, de entrada ou de saída.\n"
    "- **➕ Categoria nova em Lançamentos**: ao editar um lançamento ou marcar vários, crie a categoria ali "
    "mesmo e ela já fica aplicada.\n"
    "- **📥 Vários extratos de uma vez**: escolha os arquivos de vários meses juntos em Importar. O que se "
    "repete entre eles não entra duas vezes.\n"
    "- **🔁 Trocou uma, muda as iguais**: os lançamentos de mesma descrição acompanham, inclusive os antigos. "
    "O que você classificou de outro jeito fica, e dá para desfazer.\n"
    "- **🗂️ Agrupar na revisão do extrato**: junte por descrição, pessoa ou categoria e marque ou troque o "
    "grupo inteiro de uma vez.\n"
    "- **➕ Categoria na hora**: não achou uma que sirva? Crie ali mesmo na revisão e os lançamentos já vão "
    "para ela.\n"
    "- **📅 Fatura em CSV**: quando o nome do arquivo traz a data, o app já preenche o vencimento.\n"
    "- **👯 Aviso antes de contar em dobro**: a mesma fatura em outro formato, a compra que você já anotou e a "
    "conta do mês que vem com outro nome. O app mostra e pergunta, sem apagar nada sozinho.\n"
    "- **💳 Fatura referente ao mês anterior**: a que vence em janeiro traz as compras de dezembro.\n"
    "- **💳 Fatura no mês do vencimento**: as compras do cartão contam no mês em que a fatura vence; paga num "
    "mês anterior, contam no mês do pagamento.\n"
    "- **📊 Mesmos números em todas as telas**: Resumo, Painel, Orçamento e relatório agora contam as compras "
    "do cartão em cada categoria (no lugar do pagamento da fatura), como os Insights já faziam.\n"
    "- **Telas mais claras**: menu inteiro à vista, \"Sobrou/Faltou no mês\", orçamento em vermelho quando passa, "
    "lançamentos com dia da semana e mais linhas, e ajustes para quem abre no celular.\n"
    "- **💳 Fatura do Itaú com cartão adicional**: as compras de cada cartão (titular e adicionais) agora "
    "entram todas, separadas por cartão.\n"
    "- **🏦 Mais bancos reconhecidos**: extrato em CSV do Inter, C6 Bank, Mercado Pago e PicPay, e fatura do "
    "cartão em CSV do Nubank, Inter, C6 Bank e XP.\n"
    "- **🔁 Contas que se repetem** (como um PIX de todo fim de mês) aparecem nos dias que faltam do mês e "
    "entram no saldo previsto até o lançamento de verdade chegar.\n"
    "- **🏦 Saldo de verdade no calendário**: o app lê o saldo do PDF do Itaú (também dos extratos já guardados) "
    "e você pode informar o saldo de hoje. Os dias que ainda não chegaram mostram o saldo previsto.\n"
    "- **🏦 Contas bancárias** (Painel): cada conta separada, como o cartão, e todas lado a lado.\n"
    "- **📅 Calendário editável**: em qualquer dia, adicione, edite ou exclua entradas e saídas. Nos dias que "
    "ainda não chegaram, elas ficam como previstas e já entram no saldo e na projeção.\n"
    "- **🎨 Emoji à sua escolha** em cada categoria: em Categorias, escolha entre mais de 200 emojis.\n"
    "- **📅 Calendário** (no menu, em Dia a dia): o que entra e sai em cada dia do mês e o saldo da conta, "
    "em verde ou vermelho.\n"
    "- **🔮 Projeção do próximo mês** pelos 3 meses anteriores, com cada conta marcada como fixa ou variável "
    "e aviso se o saldo for ficar negativo.\n"
    "- **🏁 Metas automáticas**: as transferências para a poupança entram sozinhas, divididas entre as metas.\n\n"
    "O tour completo continua em **❓ Ajuda › Rever o tour de boas-vindas**."
)

# ---- "Para que serve" e "como usar" de cada página ----
PAGINAS = {
    "pagar": ("O que você tem para pagar no mês: o que já foi pago, o que falta e o que atrasou.", [
        "Em **➕ Nova conta a pagar**, diga se é **só uma vez**, **todo mês** ou **por um número de meses** "
        "(parcelas): depois da última ela some sozinha.",
        "Aparecem junto, sem cadastrar, as contas que **se repetem**, o que você anotou no calendário e a fatura "
        "do cartão. **Paguei** ou ✏️ passam a linha para as suas contas.",
        "Clique em **Paguei** e diga **quando pagou**. Em **dinheiro**, o app já lança o gasto. No banco, só marca.",
        "Quando o extrato trouxer um pagamento com o **mesmo nome**, o app marca como paga e avisa (dá para "
        "desfazer em **Não é essa**). Na dúvida, ele pergunta. Nunca conta duas vezes.",
        "No **Calendário**, a conta atrasada aparece em vermelho no dia de hoje até ser paga.",
        "No **Calendário**, o ✏️ ao lado de uma conta ainda não paga muda o valor (só neste mês ou deste mês em "
        "diante) ou tira da previsão.",
        "As atrasadas e as que vencem em até 7 dias aparecem no **Início** e em **Avisos**.",
        "O que falta pagar entra no calendário, na projeção e na previsão de gastos.",
    ]),
    "fechamento": ("O que o app previa para o mês x o que aconteceu, conta por conta.", [
        "A previsão é a que o app faria no dia 1º, com os meses anteriores.",
        "Marque **Só desta vez** no que não vai se repetir: continua nos totais, mas sai das próximas projeções.",
        "Desmarcar desfaz.",
    ]),
    "resumo": ("O mês numa olhada só: quanto entrou, quanto saiu, para onde foi e se está dentro do orçamento.", [
        "Troque o mês nas setas ◀ ▶ da barra da esquerda.",
        "A faixa do saldo mostra quanto **veio do mês anterior** e onde o mês chegou. Ao lado, o total "
        "**guardado e investido** somando todos os meses.",
        "Clique em **Ver**, ao lado de uma categoria, para ver os gastos dela.",
        "A linha pequena dentro de cada número mostra os últimos 6 meses.",
        "**📄 Relatório PDF**, no canto de cima, baixa o resumo do mês para guardar ou imprimir.",
    ]),
    "painel": ("Gráficos dos seus gastos e a comparação com o mês e o ano anteriores.", [
        "**Verde** quer dizer que melhorou (gastou menos ou recebeu mais). **Vermelho**, que piorou.",
        "Clique numa linha da tabela para ver os lançamentos daquela categoria.",
        "A aba **💳 Cartão de crédito** mostra o que tem dentro da fatura (precisa importar a fatura). "
        "Com mais de um cartão, escolha **Todos** ou um cartão só no filtro **Cartão**.",
        "Em **Para onde foi o dinheiro**, o cartão começa numa fatia só: use **Ver o que tem no cartão** para "
        "abrir as categorias dele, ou **Por categoria** para somar cada compra na categoria dela.",
        "A aba **🏦 Contas bancárias** separa cada conta: o que entrou, saiu e sobrou, o saldo e no que foi "
        "gasto. Em **Todas lado a lado** você compara as contas.",
        "**Ritmo do mês**: se a linha azul passa da cinza, você está gastando mais rápido que o normal.",
        "No mapa de calor, :orange[laranja] é mês acima da média daquela categoria e :blue[azul], abaixo.",
    ]),
    "insights": ("Avisos automáticos: gastos acima do normal, contas que se repetem e onde dá para economizar.", [
        "Os avisos comparam o mês escolhido com a média dos 3 meses anteriores.",
        "Quanto mais meses importados, melhores os avisos.",
        "Nada aqui muda os seus dados: são só leituras.",
    ]),
    "lancamentos": ("Todos os seus gastos e recebimentos. Aqui você busca, corrige e cadastra à mão.", [
        "Escolhendo um mês que ainda não chegou, o Início mostra o que deve entrar, as contas fixas, os boletos e a fatura previstos.",
        "Nesse mês, **clique numa linha** para mudar ou tirar, e use **➕ Nova entrada** ou **➕ Nova conta**. Vale "
        "no Calendário, e as contas vão para **Contas a pagar**.",
        "Ao escolher um extrato em Importar, o app confere o que tem com o que o banco diz: mostra o que sobra ou falta e só apaga se você mandar.",
        "Se a mesma compra entrar duas vezes (dois arquivos do banco escrevem o nome de jeitos diferentes), aparece o aviso de repetidos com o botão Conferir.",
        "**Clique na categoria** de uma linha para trocar na hora, ou criar uma nova na própria lista.",
        "**Marque na coluna ✔** e clique em **✏️ Editar**: com um abre o lançamento, com vários muda todos juntos.",
        "Use a **busca** para achar um gasto pelo nome, pessoa ou categoria.",
        "Em **⚙️ Mais filtros** dá para ver o **ano inteiro** ou buscar em todos os meses.",
        "Itens em **Outras** são os que o app não soube classificar: vale revisar.",
    ]),
    "importar": ("Traga os lançamentos do banco sem digitar nada: extrato (OFX, CSV ou Excel de qualquer banco) ou fatura.", [
        "Baixe o extrato no site ou app do banco (de preferência em OFX) e escolha o arquivo aqui.",
        "Planilha de formato novo? Na primeira vez, o app pergunta quais colunas são data, descrição e valor.",
        "Antes de gravar, o app mostra tudo numa tabela para você conferir.",
        "Fatura de banco que não é o Itaú: o app tenta ler sozinho e pede para você conferir os itens antes.",
        "Importar o mesmo extrato duas vezes não duplica nada.",
        "O arquivo original fica guardado na pasta do seu perfil.",
    ]),
    "orcamento": ("O seu plano de gastos: quanto você quer gastar por mês em cada categoria (mercado, "
                  "alimentação, carro…) e quanto já gastou.", [
        "**Cada quadro é uma categoria:** mostra o gasto do mês, o orçamento e a porcentagem usada. "
        "**⚠️** quer dizer que passou do limite.",
        "**Abrir:** mostra tudo o que entrou na categoria no mês. Lá você muda o valor, move um gasto para "
        "outra categoria, adiciona um que faltou ou apaga o que anotou à mão.",
        "**Valor por mês:** o que você mudar vale do mês escolhido em diante (ou só nele). Os meses "
        "anteriores continuam como estavam.",
        "**Definir várias categorias de uma vez:** uma tabela para digitar tudo junto. A coluna **Média "
        "gasta/mês** ajuda a escolher um valor realista. Deixe **0** no que não quer controlar.",
        "**Total do orçamento:** a soma dos limites do mês.",
        "Compras do cartão contam na categoria delas, no mês em que a fatura vence.",
        "Toda mudança de valor fica no **Histórico de alterações**.",
    ]),
    "categorias": ("Crie categorias e ensine o app a reconhecer seus gastos automaticamente.", [
        "**Regra** = \"quando a descrição tiver tal palavra, use tal categoria\".",
        "Ao criar uma regra, os lançamentos já importados também são corrigidos.",
        "**Nomes parecidos** junta a mesma empresa escrita de jeitos diferentes: revise, separe ou troque a "
        "categoria do grupo todo.",
        "Use as abas: categorias, nomes parecidos, regras (com busca), contas fixas, contas próprias e exportar / importar categorias.",
        "Transferências para você mesmo não contam como gasto: confira a aba **Entre contas próprias**.",
    ]),
    "metas": ("Objetivos de dinheiro, como uma viagem ou uma reserva. O app mostra quanto já juntou e quanto "
              "guardar por mês.", [
        "Dê um nome, o valor e, se quiser, o prazo.",
        "Marque **Somar as transferências para a poupança** para o progresso andar sozinho.",
        "O progresso também aparece no Início e no relatório em PDF.",
    ]),
    "calculadora": ("Planeje o mês: cadastre o dinheiro que tem e as contas que precisa pagar, e veja na hora "
                    "quanto sobra ou falta.", [
        "Em **Saldo e entradas**, coloque o saldo da conta, o salário ou outro dinheiro que vai usar.",
        "Em **Contas do mês**, coloque aluguel, luz, internet, cartão… O dia do vencimento é opcional.",
        "Para mudar um valor, clique em **Editar**; para tirar da lista, clique na 🗑️.",
        "Já importou extratos? Abra **Contas que se repetem nos seus extratos** e traga as contas fixas.",
        "Na aba **Usar a sobra**, diga para onde vai o que sobrou: **reservas** (guardar) ou **gastos extras**. "
        "O gráfico mostra quanto já tem destino e quanto ainda está livre.",
        "A calculadora é só para planejar: ela não mexe nos seus lançamentos.",
    ]),
    "simulador": ("Veja como ficam os próximos meses se você fizer uma compra, antes de comprar.", [
        "Informe o **valor**, em quantas **parcelas** e o mês da **primeira**. Não precisa salvar: nada é gravado.",
        "O **saldo no fim do mês de hoje** vem calculado; se você sabe um valor melhor, troque.",
        "A linha **sem a compra** é a previsão que o Calendário já faz; a **com a compra** desconta as parcelas.",
        "O aviso olha o **pior dia** de cada mês, não só o fim: a conta pode faltar antes do salário e fechar no azul.",
        "É uma **estimativa**: conta o salário, as contas que se repetem, as contas a pagar e o gasto do dia a "
        "dia dos últimos meses. O 13º e outros dinheiros incertos não entram.",
    ]),
    "calendario": ("Os dias do mês com o que entrou e saiu em cada um e o saldo da conta, mais a projeção do "
                   "mês seguinte.", [
        "Cada quadrinho é um dia: **▲ verde** é o que entrou, **▼ vermelho** é o que saiu e o quadro **saldo** "
        "é quanto fica na conta no fim do dia (vermelho quando fica negativo).",
        "**Clique no quadrinho do dia** (ou escolha o dia embaixo do calendário) para ver cada lançamento dele. Dá para **adicionar**, **editar** (✏️) "
        "ou **excluir** (🗑️) em qualquer dia.",
        "Em dia que ainda não chegou, o que você adiciona fica como **previsto** 🗓️: entra no saldo do calendário "
        "e na projeção, mas não nos totais do mês.",
        "O saldo de verdade aparece quando o extrato tem o saldo do banco (OFX ou PDF do Banco do Brasil). "
        "Sem ele, o calendário mostra só o que entrou e saiu: informe o saldo de hoje para ver o de cada dia.",
        "A aba **Projeção** usa os 6 meses anteriores: as contas que se repetem caem no dia de costume e o "
        "dia a dia completa o que você costuma gastar num mês (o gasto total do mês do meio). Despesa que não veio nos 2 últimos meses vira **💡 Sugestão**.",
        "🔒 **Fixa** = valor quase igual todo mês. 🔀 **Variável** = se repete, mas o valor muda (como a fatura "
        "do cartão), ou é gasto do dia a dia.",
    ]),
    "celular": ("Abra o app no celular pelo Wi-Fi de casa. Os dados continuam só neste computador.", [
        "Crie um código de acesso e ligue a opção. Na primeira vez o celular pede para confirmar o certificado.",
        "Aponte a câmera do celular para o QR code e digite o código.",
        "No celular, use **Adicionar à tela inicial** para virar um ícone que abre sem pedir o código.",
        "O computador precisa estar ligado e com o app aberto. Fora de casa não funciona.",
        "Perdeu o celular? Use **Desconectar todos os celulares** (ou troque o código).",
    ]),
    "contas": ("Cada banco ou conta que você usa. Dê nomes fáceis e veja o que entrou e saiu em cada uma.", [
        "As contas aparecem sozinhas ao importar o extrato de um banco.",
        "Crie contas sem extrato, como **Dinheiro**, para os gastos anotados à mão.",
        "Para ver só uma conta em todas as páginas, use o filtro **Conta** na barra da esquerda.",
    ]),
    "categorizar": ("Dar categoria ao que ficou sem, um grupo de cada vez.", [
        "Em \"Esse gasto é\", diga se a compra é de todo mês, do dia a dia ou só desta vez. Num grupo com várias compras, abra \"Alguma dessas compras foge da rotina?\" e mude só as diferentes. Sem mexer, o app decide.",
        "Os lançamentos da mesma empresa ou pessoa vêm juntos, começando por quem tem mais.",
        "Toque na categoria: vale para o grupo todo e para as próximas importações. Dá para desfazer.",
        "Não sabe? Use Pular este e volte depois.",
    ]),
    "sincronizar": ("Manter computador e celular iguais pelo seu Google Drive.", [
        "Entre com o Google uma vez em cada aparelho e use a mesma senha do arquivo.",
        "Depois não precisa fazer nada: atualiza ao abrir e depois de cada mudança.",
        "Se o mesmo item mudar nos dois, vale a mudança mais recente.",
    ]),
    "backup": ("Cópias de segurança dos seus dados e atualização do app.", [
        "O backup é feito sozinho, todo dia, ao abrir o app.",
        "Para levar os dados para outro computador, copie o arquivo .zip do backup.",
        "O app se atualiza sozinho quando sai uma versão nova.",
    ]),
    "ajuda": ("Perguntas frequentes sobre o app. Digite uma palavra na busca para achar a resposta.", []),
}

# ---- Perguntas frequentes (tema, pergunta, resposta) ----
FAQ = [
    ("Começando", "Como marco o que já paguei e o que falta?",
     "Em **🎯 Planejar › 🧾 Contas a pagar**, cadastre a conta (uma vez, todo mês ou em parcelas) e clique em "
     "**Paguei** quando pagar. Se o extrato trouxer o pagamento com o mesmo nome, o app marca sozinho e avisa."),
    ("Começando", "Por onde eu começo?",
     "1. Na barra da esquerda, clique em **📥 Importar extrato ou fatura** e escolha o extrato do seu banco.\n"
     "2. Confira as categorias na tabela e clique em **Importar**.\n"
     "3. Vá em **🏠 Início** para ver o mês.\n"
     "4. Se quiser, defina um **🎯 Orçamento**."),
    ("Começando", "Como levo meus dados para o app do celular (Android)?",
     "Em **💾 Backup e atualizações › 📱 Levar para o celular**, crie uma senha e clique em **Gerar arquivo**. "
     "Passe o arquivo .mfbk para o celular (cabo USB ou seu Google Drive; não mande por WhatsApp nem e-mail). "
     "No app do celular: **Mais › Cópia de segurança › Restaurar**, escolha o arquivo e digite a senha. "
     "Restaurar troca tudo o que estava no perfil aberto do celular."),
    ("Começando", "Meus dados vão para a internet?",
     "Só se você ligar a sincronização. Tudo fica numa pasta do seu computador (Documentos\\Financas\\perfis). "
     "O app usa a internet para baixar atualizações do próprio programa, sem enviar nada seu, e, se você "
     "ligar **Sincronizar**, para guardar no **seu** Google Drive um arquivo trancado com a sua senha. O acesso "
     "pelo celular funciona só na rede da sua casa. Quem fez o app não recebe os seus dados."),
    ("Segurança", "Como apago todos os meus dados?",
     "Em **💾 Backup e atualizações**, abra **Apagar meus dados**, no fim da página, e escreva o nome do perfil "
     "para confirmar. Dá para apagar também das cópias de backup. Se você usa sincronização, apague o arquivo "
     "no seu Google Drive; no celular, apague o perfil em **Quem está usando?**."),
    ("Começando", "O que é um perfil?",
     "Cada pessoa da casa pode ter o seu perfil, com gastos, categorias e orçamento separados. "
     "Para trocar, clique no seu nome no pé da barra da esquerda e depois em **Trocar perfil**."),
    ("Bancos", "Em que formato eu baixo o extrato?",
     "Prefira **OFX**. Às vezes ele aparece com o nome **Money** ou **Quicken**. Funciona com qualquer banco e "
     "traz os lançamentos certinhos. Se o banco não tiver OFX, use **CSV** ou **Excel (.xlsx)**. PDF, por "
     "enquanto, só o do Itaú e o do Banco do Brasil.\n\n"
     "Dica: o **site do banco no computador** costuma ter mais opções de formato que o app do celular. Muitos "
     "bancos só deixam baixar uns 60 a 90 dias por vez."),
    ("Bancos", "Como baixo o extrato do Itaú?",
     "No app ou site do Itaú, abra **Extrato**, escolha o período (de preferência o mês inteiro) e toque em "
     "**Salvar em PDF** ou **Exportar**. O app aceita o PDF e também o OFX do Itaú."),
    ("Bancos", "Como baixo o extrato do Nubank?",
     "No app do Nubank, abra a conta, procure **Exportar extrato** (ou **Pedir extrato**), escolha o período "
     "e o formato **OFX** ou **CSV**. O Nubank manda o arquivo por e-mail: salve o anexo no computador."),
    ("Bancos", "Como baixo o extrato do Bradesco?",
     "No site do Bradesco (Internet Banking): **Saldos e Extratos › Extrato Mensal / Por Período**, escolha o "
     "período e clique em **Buscar**. Depois, **Salvar como arquivo › OFX (Money 2000 em diante)**."),
    ("Bancos", "Como baixo o extrato do Santander?",
     "No site do Santander (Internet Banking): **Conta corrente › Extrato (MoneY)**, escolha o período e salve. "
     "Esse é o arquivo OFX."),
    ("Bancos", "Como baixo o extrato do Banco do Brasil?",
     "No site do BB (Internet Banking): **Conta corrente › Extrato**, escolha o mês e procure o botão de "
     "**salvar/exportar**. Escolha o formato **OFX (Money)**. Se só aparecer CSV ou Excel, também serve."),
    ("Bancos", "Como baixo o extrato da Caixa?",
     "No site da Caixa (Internet Banking): **Minhas contas › Extrato**, escolha o período e procure "
     "**Exportar** ou **Salvar arquivo**. Prefira o formato **OFX**; CSV também serve."),
    ("Bancos", "Meu banco não está na lista. Funciona?",
     "Funciona, se o banco exportar **OFX, CSV ou Excel**, o que quase todos fazem. Na primeira vez com uma "
     "planilha de formato novo, o app pergunta qual coluna é a data, a descrição e o valor. Ele guarda a "
     "resposta e, nas próximas vezes, importa direto."),
    ("Bancos", "Quais bancos o app reconhece sozinho em CSV?",
     "Extrato da conta: **Inter**, **C6 Bank**, **Mercado Pago**, **PicPay**, **Nubank** e **Bradesco** "
     "(o Inter e o Mercado Pago trazem também o saldo). Fatura do cartão em CSV: **Nubank**, **Inter**, "
     "**C6 Bank** e **XP**; importe em **📥 Importar › 💳 Fatura do cartão** e confira o vencimento, que o "
     "CSV não traz. Se escolher a fatura na aba do extrato, o app avisa. Os formatos foram montados a partir "
     "de projetos abertos e testados com arquivos inventados: se algo sair estranho, conte para a gente."),
    ("Bancos", "O app pediu para eu indicar as colunas da planilha. O que faço?",
     "Olhe a amostra que aparece na tela e escolha: a coluna com a **data**, a com o **texto** do lançamento "
     "(histórico, descrição) e a do **valor**. Se o banco separa entradas e saídas em duas colunas, marque "
     "essa opção. É só na primeira vez com cada formato."),
    ("Contas", "Consigo ver cada conta bancária separada?",
     "Sim. Em **Gráficos › 🏦 Contas bancárias**, escolha **Todas lado a lado** para comparar as contas, ou uma "
     "conta para ver o que entrou, saiu e sobrou nela, o saldo, no que foi gasto e o mês a mês. Transferências "
     "entre as suas contas não contam como entrada nem saída. No celular: Mais › Contas bancárias."),
    ("Contas", "Tenho conta em mais de um banco. Posso importar os dois?",
     "Pode. Importe o extrato de cada banco normalmente: ao importar, o app pergunta de qual conta é o "
     "extrato (e já sugere). Na barra da esquerda aparece o filtro **Conta** para ver uma de cada vez, e o "
     "Início mostra o quadro **Por conta**."),
    ("Contas", "Passei dinheiro de um banco para outro. Conta como gasto?",
     "Não deveria, e o app ajuda: quando o mesmo valor sai de uma conta sua e entra em outra em até 2 dias, "
     "aparece o aviso **Encontrei possíveis transferências entre as suas contas**. Confirme e elas saem dos "
     "totais. Errou? Abra o lançamento e clique em **Não é transferência entre minhas contas**."),
    ("Contas", "Como mudo o nome de uma conta?",
     "Em **🏦 Contas** (em ⚙️ Ajustes e ajuda), troque o nome e clique em **Salvar**. Ex.: \"Itaú\" para "
     "\"Itaú salário\"."),
    ("Importar", "Como importo a fatura do cartão?",
     "Baixe a fatura em PDF (ou CSV do Nubank, Inter, C6 ou XP) e, em **📥 Importar**, abra a aba "
     "**💳 Fatura do cartão**. Dá para escolher "
     "várias faturas de uma vez. A do **Itaú** e a do **Nubank** são lidas com precisão (a do Nubank confere a soma com o resumo da fatura). A de **outros bancos** passa por um "
     "leitor genérico, que procura data, descrição e valor em cada linha: ele mostra o que achou, você "
     "corrige banco, final do cartão, vencimento e itens (dá para editar, apagar ou adicionar linhas), "
     "marca **Conferi** e importa. O app avisa quando a soma dos itens não bate com o total da fatura. "
     "Fatura com **vários cartões** (titular e adicionais) é separada por cartão: cada um vira uma fatura, "
     "e o filtro **Cartão** dos Gráficos mostra um de cada vez. Parcelas das próximas faturas ficam de fora."),
    ("Importar", "Se eu importar o mesmo extrato duas vezes, duplica?",
     "Não. O app reconhece os lançamentos que já existem e só grava os novos."),
    ("Importar", "A fatura do cartão conta em dobro com o pagamento do extrato?",
     "Não. O pagamento da fatura no extrato aparece como **Cartão de crédito**. A fatura importada só "
     "mostra **no que** esse dinheiro foi gasto, na aba **💳 Cartão de crédito** dos Gráficos e nos Avisos."),
    ("Importar", "O app perguntou a categoria de alguns gastos. Preciso responder?",
     "Não é obrigatório. Os que você pular ficam em **Outras** e dá para corrigir depois. Cada resposta vira "
     "uma regra, e o app passa a acertar sozinho nas próximas importações. O botão **💡 Usar os palpites** "
     "preenche as sugestões do app, mas confira antes de importar."),
    ("Categorias", "Como corrijo a categoria de um gasto?",
     "Em **📒 Lançamentos**, clique na categoria da linha e escolha outra. Se não achar a certa, use "
     "**➕ Criar categoria nova** na própria lista."),
    ("Categorias", "Como o app sabe a categoria de uma loja que nunca vi?",
     "Primeiro valem as suas regras. Se nenhuma serve, ele procura o nome numa lista de empresas feita com os "
     "dados públicos da **Receita Federal**, que vem dentro do app: **nada do seu extrato vai para a internet**. "
     "Se o nome é claro, a categoria já vem certa; se há dúvida, vira só um palpite para você confirmar. Pessoas e "
     "nomes vagos ficam em Outras ou PIX. Se errar, troque a categoria e crie uma regra: ela passa a valer antes."),
    ("Categorias", "O que é \"Outras despesas\"?",
     "São os gastos que o app não soube classificar. O menu mostra quantos há no mês, e em **📒 Lançamentos** "
     "o botão **Categorizar** mostra só esses."),
    ("Categorias", "Como faço o app acertar sozinho da próxima vez?",
     "Em **🏷️ Categorias › Regras**, crie uma regra: por exemplo, descrição com \"DROGASIL\" vai para "
     "Farmácia. Os gastos já importados com essa palavra também são corrigidos."),
    ("Categorias", "Por que uma transferência não aparece nos totais?",
     "Transferências para você mesmo (entre suas contas) não são gasto nem ganho, então ficam fora dos "
     "totais como **Transferência entre contas**. A lista de nomes considerados \"você\" fica em "
     "**🏷️ Categorias › Entre contas próprias**."),
    ("Categorias", "A mesma empresa aparece com nomes diferentes. Dá para juntar?",
     "Sim. O app junta sozinho quando o nome só foi cortado, abreviado ou grudado, e pergunta quando há dúvida. Em "
     "**🏷️ Categorias › Nomes parecidos** você responde, separa o que juntou errado, junta à mão o que ele não "
     "percebeu e troca a categoria do grupo inteiro."),
    ("Planejar", "De onde vem a previsão de gastos do mês?",
     "É o que você já gastou mais a lista **Falta pagar neste mês**, no Início: as contas que se repetem e ainda não "
     "apareceram no extrato, o cartão e o que você anotar. Vem separado em contas certas (somam), pode acontecer (marque a que vai ter) e parou de vir. Desmarque o que não vai ter, corrija o valor ou inclua o "
     "que faltou. O dia a dia dos dias que faltam não entra: aparece à parte, só para você saber."),
    ("Categorias", "Como crio uma categoria nova?",
     "Em **🏷️ Categorias**, na primeira aba, digite o nome, escolha se é Saída ou Entrada e clique em **Adicionar**. Nas outras telas, onde se escolhe "
     "categoria, use **➕ Criar categoria nova**: dá para escolher o emoji ali mesmo."),
    ("Categorias", "Como escolho o emoji de uma categoria?",
     "Em **🏷️ Categorias**, ao criar uma categoria clique em **Emoji** e escolha um dos grupos (comida, casa, "
     "transporte, saúde, lazer…), ou cole outro emoji. Para trocar o de uma categoria que já existe, abra "
     "**🎨 Trocar o emoji de uma categoria**. Sem escolher, o app põe um emoji pelo nome."),
    ("Planejar", "Como vejo o que cai em cada dia do mês e o saldo da conta?",
     "Abra **📅 Calendário** (em 🎯 Planejar). Cada dia mostra o que entrou (+), o que saiu (−) e o saldo no "
     "fim do dia (vermelho quando negativo), com ▲ o que entrou e ▼ o que saiu. Escolha um dia embaixo para ver, editar, excluir "
     "ou adicionar lançamentos. Em dias que ainda não chegaram, o que você adiciona fica como **previsto** e já "
     "entra no saldo e na projeção."),
    ("Planejar", "Como o app projeta o próximo mês?",
     "Na aba **🔮 Projeção** do Calendário, o app olha os 6 meses completos anteriores. O que se repete todo mês "
     "(salário, aluguel, internet, fatura) cai no dia certo: dia fixo, dia útil ou dia da semana (como a 2ª terça), "
     "pelo valor do meio. O dia a dia completa o "
     "que você costuma gastar num mês, um pouco por dia. Cada conta vem marcada como 🔒 **Fixa** (valor quase igual) ou 🔀 "
     "**Variável** (o valor muda). Se o saldo previsto ficar negativo, aparece um aviso com o dia. Despesa que não veio nos 2 últimos meses fica fora e aparece em **💡 Sugestões**, para incluir se quiser."),
    ("Planejar", "O que é \"contas fixas\" e \"dia a dia\"?",
     "**Contas fixas** são as que vêm todo mês: aluguel, luz, internet, assinaturas, parcelas e tudo que se "
     "repete com o mesmo valor. **Dia a dia** é o resto (mercado, lazer, delivery): é ali que dá para "
     "economizar. No Início, a barra **Do que entrou, para onde foi** mostra quanto foi para cada lado e quanto sobrou. Para escolher quais categorias "
     "são fixas, vá em **🏷️ Categorias › Contas fixas**."),
    ("Planejar", "Como funciona a previsão do mês?",
     "No mês atual, o cartão **Previsão de gastos**, no topo do Início, mostra quanto o mês deve fechar: o que já foi gasto, mais as contas que costumam "
     "vir todo mês e ainda não apareceram (inclusive parcelas, pela média), mais o dia a dia dos dias que "
     "faltam. No começo do mês o app confia mais na média dos meses anteriores; perto do fim, no ritmo do mês. "
     "Uma compra grande e isolada conta uma vez só, sem inflar o resto do mês. O **± %** ao lado mostra quanto "
     "a previsão errou, em média, nos seus meses anteriores no mesmo dia. Se alguma categoria do orçamento "
     "deve passar do limite, aparece um aviso antes de acontecer."),
    ("Planejar", "O que aparece em \"Para conferir\"?",
     "Em **💡 Avisos › Para conferir**, o app avisa quando a mesma cobrança aparece duas vezes em poucos dias, quando uma "
     "conta vem bem acima do normal (por exemplo, a luz 50% mais cara) quando surge uma assinatura nova ou quando uma categoria passa bem da média. Os principais também aparecem "
     "no quadro **Avisos** do Início."),
    ("Planejar", "Como a meta vai enchendo? Preciso atualizar na mão?",
     "Não precisa. Com **Somar as transferências para a poupança** marcado, toda transferência que cai em "
     "**Poupança** (ou **Provável poupança**) depois de criar a meta soma nela sozinha, a cada extrato importado. "
     "Com várias metas, escolha quanto de cada transferência vai para cada uma (ex.: 60% Viagem, 40% Reserva). "
     "O valor **Quanto já tem guardado** é o ponto de partida; mude-o se guardou dinheiro por fora."),
    ("Planejar", "Como crio uma meta de economia?",
     "Em **🏁 Metas**, clique em **Nova meta**, dê um nome, o valor e o prazo. O app mostra quanto já juntou "
     "e quanto guardar por mês para chegar lá."),
    ("Planejar", "Como baixo o relatório do mês em PDF?",
     "No **🏠 Início**, clique em **📄 Relatório PDF**, no canto de cima. Ele traz os números do mês, as contas "
     "fixas, as categorias, o orçamento, os últimos meses, os avisos e as metas."),
    ("Gráficos", "O que querem dizer o verde e o vermelho?",
     "**Verde** é melhora: gastou menos ou recebeu mais que no período comparado. **Vermelho** é piora. "
     "A porcentagem diz quanto mudou."),
    ("Gráficos", "Como vejo outro mês?",
     "Na barra da esquerda, use as setas **◀ ▶** ou clique no nome do mês. Todas as páginas passam a "
     "mostrar o mês escolhido."),
    ("Gráficos", "Como funciona o orçamento?",
     "Em **🎯 Orçamento** você define quanto quer gastar por mês em cada categoria. Clique em **Abrir** numa "
     "categoria para mudar o valor (de um mês em diante, ou só nele) e ver os gastos dela: dá para mover para "
     "outra categoria, adicionar e apagar o que foi anotado à mão. O Início e os gráficos usam os mesmos "
     "números."),
    ("Segurança", "Como coloco senha no meu perfil?",
     "Clique no seu nome, no pé da barra da esquerda, e abra **Senha**. Com senha, os dados e os extratos "
     "do perfil ficam criptografados. **Anote a chave de recuperação** que aparece: sem a senha e sem a "
     "chave, ninguém consegue abrir os dados, nem você."),
    ("Segurança", "Esqueci a senha. E agora?",
     "Na tela de entrada do perfil, clique em **Esqueci a senha** e digite a chave de recuperação que foi "
     "mostrada quando você criou a senha."),
    ("Segurança", "Onde ficam os backups?",
     "Em Documentos\\Financas Backups. O app faz um por dia, ao abrir, e guarda os 14 mais recentes. "
     "Dá para mudar a pasta em **💾 Backup e atualizações**."),
    ("Segurança", "Como levo meus dados para outro computador?",
     "Instale o app no outro computador. Depois, em **💾 Backup e atualizações**, use **Restaurar** com o "
     "arquivo .zip do backup (leve-o num pen drive, nunca por e-mail ou WhatsApp)."),
    ("Uso", "Como fecho o app?",
     "Clique em **⏻ Fechar o app**, no pé da barra da esquerda (ou na tela de perfis). Tudo já fica salvo a "
     "cada mudança. Se você só fechar a aba do navegador, o app se desliga sozinho uns 10 minutos depois "
     "(menos quando o acesso pelo celular está ligado, para o celular poder entrar)."),
    ("Uso", "Como atualizo o app?",
     "Não precisa fazer nada: ao abrir pelo atalho, o app procura e instala a versão nova sozinho. "
     "Seus dados não são tocados."),
    ("Uso", "O app não abre. O que faço?",
     "Abra o atalho **Minhas Finanças** de novo e espere alguns segundos. Se não abrir, reinicie o computador. "
     "Se continuar, rode o instalador outra vez: seus dados são mantidos."),
    ("Planejar", "Como sei se o dinheiro vai dar para as contas do mês?",
     "Abra **🧮 Calculadora**. Em **Saldo e entradas**, coloque quanto tem (ou vai receber). Em **Contas do mês**, "
     "coloque cada conta a pagar. O app mostra quanto sobra ou falta e um gráfico de pizza.\n\n"
     "Para corrigir um valor, clique em **Editar** ao lado dele; para tirar, clique na 🗑️. "
     "A calculadora não muda seus lançamentos: é só para planejar.\n\n"
     "Sobrou dinheiro? Na aba **🎯 Usar a sobra**, cadastre reservas (o que vai guardar) e gastos extras. "
     "O app mostra quanto ainda está livre e avisa se os planos passarem da sobra."),
    ("Uso", "Dá para abrir o app no celular?",
     "Sim, no Wi-Fi de casa. Em **⚙️ Ajustes e ajuda › 📱 Celular**, crie um código de acesso e ligue a opção. "
     "Se o Windows perguntar sobre o firewall, marque **Redes privadas** e permita. Depois aponte a câmera do "
     "celular para o QR code. A conexão é cifrada: na primeira vez o celular avisa que ela **não é particular** "
     "(o certificado é feito pelo próprio PC); toque em **Avançado** e **Continuar**. Digite o código e use **Adicionar à tela inicial**. O computador "
     "precisa estar ligado com o app aberto; nada passa pela internet."),
    ("Uso", "Como troco para o tema escuro (ou claro)?",
     "Clique nos **três pontinhos ⋮** no canto de cima, à direita, e escolha **Dark** (escuro), **Light** (claro) "
     "ou **System** (segue o Windows). O app lembra a escolha neste navegador."),
    ("Categorias", "Dá para trocar a categoria de vários lançamentos de uma vez?",
     "Sim. Em **📒 Lançamentos**, marque os quadradinhos da coluna ✔ nas linhas que quer mudar (use a busca para "
     "juntar parecidos, como \"99 RIDE\"). Clique em **✏️ Editar**, escolha a **categoria** e clique em **Salvar**. "
     "O app lembra a escolha nas próximas importações."),
]


def _normalizar(texto):
    sem_acento = unicodedata.normalize("NFKD", texto).encode("ascii", "ignore").decode()
    return sem_acento.lower()


def buscar(termo, faq=FAQ):
    """Perguntas que contêm todas as palavras do termo (sem diferenciar acento e maiúscula)."""
    palavras = _normalizar(termo).split()
    if not palavras:
        return list(faq)
    return [f for f in faq if all(p in _normalizar(f[1] + " " + f[2] + " " + f[0]) for p in palavras)]
