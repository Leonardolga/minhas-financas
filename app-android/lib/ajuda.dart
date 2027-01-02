// Textos do tour de boas-vindas e das perguntas frequentes. Ao mudar uma tela, atualizar aqui.

/// (emoji, título, texto) de cada passo do tour.
const passosTour = [
  ('👋', 'Bem-vindo ao Minhas Finanças',
      'Aqui você anota o que entra e o que sai e vê para onde vai o dinheiro. Tudo fica só neste celular, '
          'criptografado, protegido pelo seu PIN.'),
  ('📥', 'Traga o extrato do banco',
      'Toque em "+ Adicionar" › Importar extrato e escolha o arquivo OFX, CSV ou PDF que o app do seu '
          'banco gera. O app separa tudo por categoria sozinho e não importa nada duas vezes.'),
  ('💳', 'Fatura do cartão',
      'Importe também o PDF da fatura: cada compra entra na categoria certa, no mês em que a fatura vence (ou no do pagamento, se paga num mês anterior), sem contar '
          'em dobro com o pagamento da fatura.'),
  ('🏠', 'Início: o mês',
      'Mostra quanto entrou, saiu e sobrou, para onde foi o dinheiro e avisos (orçamento estourando, cobrança '
          'em dobro, transferência entre suas contas). Troque o mês nas setas do topo.'),
  ('🎯', 'Planeje',
      'Em Planejar você define um orçamento por categoria, cria metas (viagem, reserva), vê no '
          'Calendário o que entra e sai em cada dia (com a projeção do próximo mês) e usa a calculadora '
          'para ver se o dinheiro do mês cobre as contas.'),
  ('☁️', 'Não perca seus dados',
      'Em Ajustes › Cópia de segurança você guarda uma cópia criptografada no seu Google Drive. Se já usa o app no '
          'computador, gere lá o arquivo "Levar para o celular" e restaure aqui.'),
];

/// (pergunta, resposta).
const perguntas = [
  ('De onde vem a previsão de gastos do mês?',
      'É o que você já gastou mais o que falta pagar. Em Gráficos › Avisos, previsão e relatório PDF você vê a lista, em contas certas (somam), pode acontecer (marque a que vai ter) e parou de vir: desmarque o que não vai '
          'ter, toque para corrigir o valor ou inclua o que faltou. O dia a dia dos dias que faltam não entra.'),
  ('A mesma empresa aparece com nomes diferentes. Dá para juntar?',
      'Sim. O app junta sozinho quando o nome só foi cortado, abreviado ou grudado, e pergunta quando há dúvida. Em '
          'Ajustes › Nomes parecidos você responde, separa o que juntou errado e troca a categoria do grupo inteiro. '
          'Juntar à mão o que ele não percebeu é pelo computador.'),
  ('Consigo ver cada conta bancária separada?',
      'Sim. Em Gráficos › Contas bancárias, "Todas lado a lado" compara as contas; tocando numa conta você vê o que '
          'entrou, saiu e sobrou nela, o saldo, no que foi gasto e o mês a mês. Transferências entre as suas '
          'contas não contam como entrada nem saída.'),
  ('Como importo o extrato do banco?',
      'No app do banco, exporte o extrato em OFX (melhor), CSV ou PDF (Itaú e Banco do Brasil). Aqui, toque em "+ Adicionar" › Importar, '
          'escolha o arquivo, confira as categorias e toque em Importar. Pode importar o mesmo período de novo: o '
          'que já existe fica de fora. '
      'Escolhendo um mês que ainda não chegou, o Início mostra o que deve entrar, as contas fixas, os boletos e a fatura previstos. Clique numa linha para mudar ou tirar, ou use Nova entrada e Nova conta: vale no Calendário, e as contas vão para Contas a pagar. Lá também aparecem as que se repetem, as anotadas e a fatura, sem cadastrar. '
      'Ao abrir o arquivo, o app confere o que tem com o que o banco diz e mostra o que sobra ou falta; só apaga se você mandar.'),
  ('Meu banco não aparece / o CSV não foi reconhecido',
      'Na primeira vez com um CSV diferente o app pergunta qual coluna é a data, a descrição e o valor. Ele '
          'lembra a resposta para as próximas vezes.'),
  ('Como a meta vai enchendo? Preciso atualizar na mão?',
      'Não precisa. Com "Somar as transferências para a poupança" ligado, o que cair em Poupança depois de criar '
          'a meta soma nela sozinho. Com várias metas, escolha quanto de cada transferência vai para cada uma (ex.: '
          '60% Viagem, 40% Reserva). "Guardei mais" serve para o dinheiro guardado por fora.'),
  ('Como escolho o emoji de uma categoria?',
      'Em Ajustes › Categorias e regras, ao criar uma categoria toque no emoji ao lado do nome e escolha um dos grupos '
          '(comida, casa, transporte, saúde, lazer…). Para trocar depois, toque no emoji da categoria na lista.'),
  ('Como vejo o que cai em cada dia e o saldo da conta?',
      'Em Planejar › Calendário, ▲ verde é o que entrou no dia, ▼ vermelho o que saiu e o quadro de baixo é o '
          'saldo no fim do dia (vermelho se negativo). Toque num dia para ver os lançamentos (toque num deles para mudar ou excluir) e em "Adicionar" '
          'para pôr uma entrada ou saída. O ✏️ numa conta ainda não paga muda o valor (só neste mês ou deste mês '
          'em diante) ou tira da previsão. Em dia que ainda não chegou, a entrada ou saída fica como prevista e já conta no saldo '
          'e na projeção. O saldo de verdade aparece quando o extrato traz o saldo '
          'do banco (OFX ou PDF do Banco do Brasil); sem ele, aparece só o que entrou e saiu: informe o saldo de hoje para ver o de cada dia.'),
  ('Como o app projeta o próximo mês?',
      'Em Calendário › Projeção, o app olha os 6 meses completos anteriores. O que se repete todo mês (salário, '
          'aluguel, internet, fatura) cai no dia certo: dia fixo, dia útil ou dia da semana (como a 2ª terça). O dia a dia completa o que você costuma gastar num mês. '
          'Cada conta vem marcada como 🔒 Fixa (quase o mesmo valor) ou 🔀 Variável (o valor muda). Se o saldo '
          'previsto ficar negativo, aparece um aviso com o dia. Despesa que não veio nos 2 últimos meses fica fora e aparece em 💡 Sugestões, para incluir se quiser.'),
  ('Como importo a fatura do cartão?',
      'Importe o PDF da fatura pelo mesmo botão. As do Itaú e do Nubank são lidas direto. De outros bancos, confira a soma com '
          'o total da fatura e marque "Conferi" antes de importar. Fatura em CSV do Nubank, Inter, C6 e XP também '
          'funciona: confira o vencimento, que o CSV não traz.'),
  ('Quais bancos o app reconhece sozinho em CSV?',
      'Extrato: Inter, C6 Bank, Mercado Pago, PicPay, Nubank e Bradesco (o Inter e o Mercado Pago trazem o saldo). '
          'Fatura do cartão: Nubank, Inter, C6 Bank e XP. Os formatos vêm de projetos abertos e foram testados com '
          'arquivos inventados.'),
  ('Como o app sabe a categoria de uma loja nova?',
      'Primeiro valem as suas regras. Depois ele procura o nome numa lista de empresas feita com os dados públicos '
          'da Receita Federal, que vem dentro do app: nada do seu extrato vai para a internet. Na dúvida, mostra '
          'só um palpite para você confirmar.'),
  ('Por que um lançamento caiu em "Outras"?',
      'Nenhuma regra nem a lista de empresas reconheceu a descrição. Toque nele, escolha a categoria e ligue "Lembrar": da próxima vez '
          'já vem certo. Na importação, mudar um muda todos com a mesma descrição.'),
  ('Como mudo a categoria de vários de uma vez?',
      'Em Lançamentos, segure o dedo num lançamento para marcar, toque nos outros e use "Editar" (o lápis) no topo para trocar a categoria ou dizer como é o gasto. '
          'Também dá para excluir vários juntos.'),
  ('Como vejo só uma categoria ou o ano todo?',
      'Em Lançamentos, toque em "Filtros", abaixo da busca: dá para ver só entradas ou saídas, o ano inteiro, uma categoria ou uma conta.'),
  ('O que é "Transferência entre contas"?',
      'Dinheiro passando de uma conta sua para outra (PIX para você mesmo, de um banco para outro). Não é gasto '
          'nem renda, então fica fora dos totais. O nome do titular do extrato entra sozinho; outros nomes você '
          'acrescenta em Ajustes › Contas.'),
  ('O app achou uma transferência entre minhas contas que não é',
      'No aviso, toque em "Não é". Se já confirmou, abra o lançamento e toque em "Não é" no quadro da '
          'transferência.'),
  ('O que é "Provável poupança"?',
      'Transferência enviada sem nome, que costuma ser para a sua poupança. Continua contando como saída; troque '
          'a categoria se não for.'),
  ('Onde vejo os PIX de cada pessoa?',
      'Em Gráficos › PIX por pessoa: quanto recebeu e enviou para cada um, '
          'no mês ou no ano.'),
  ('O que são as "cobranças para conferir"?',
      'Avisos de algo estranho no mês: a mesma cobrança duas vezes em poucos dias, uma conta que veio bem acima '
          'do normal ou uma assinatura nova.'),
  ('Como funciona o orçamento?',
      'Em Planejar › Orçamento você define quanto quer gastar por mês em cada categoria. Toque numa categoria para '
          'mudar o valor (de um mês em diante, ou só nele) e ver os gastos dela: dá para mover para outra categoria, '
          'adicionar e apagar o que foi anotado à mão. O Início avisa quando uma passa de 80% e quando estoura.'),
  ('Como funciona a previsão de gastos?',
      'Em Gráficos › Avisos, previsão e relatório PDF, junta o que já foi gasto, as contas fixas que ainda faltam e o ritmo do dia a dia. No começo '
          'do mês pesa mais a média dos meses anteriores; no fim, o ritmo do próprio mês.'),
  ('Como faço a cópia de segurança no Google Drive?',
      'Ajustes › Cópia de segurança › Fazer cópia agora, e escolha o Google Drive na tela que abrir. O arquivo vai '
          'criptografado com a sua senha da cópia. Sem essa senha ninguém abre, nem você.'),
  ('Como passo os dados do computador para o celular?',
      'No computador: Backup e atualizações › Levar para o celular, crie uma senha e baixe o arquivo. Passe o '
          'arquivo para o celular (cabo USB ou Google Drive) e aqui use Ajustes › Cópia de segurança › Restaurar. '
          'Restaurar troca tudo o que estava no perfil aberto.'),
  ('Troquei de celular. Como levo meus dados?',
      'No celular antigo faça a cópia no Google Drive. No novo, instale o app e use Ajustes › Cópia de segurança › '
          'Restaurar com a mesma senha.'),
  ('Dá para separar os dados de cada pessoa da casa?',
      'Sim: Ajustes › Perfis › Perfil. Cada perfil tem os próprios lançamentos, contas e orçamento, '
          'e o seu próprio PIN: ao abrir o app, escolha o perfil e digite o PIN dele.'),
  ('Como exporto ou importo as categorias que ensinei ao app?',
      'Ajustes › Exportar / importar categorias. O arquivo exportado leva só "loja → categoria", sem '
          'valores, datas ou nomes de pessoas.'),
  ('Esqueci o PIN',
      'Cada perfil tem o seu PIN. Se a digital estiver ligada naquele perfil, entre com ela e troque o PIN em '
          'Ajustes. Sem PIN e sem digital, só reinstalando o app (os dados se perdem); por isso mantenha a cópia '
          'de segurança em dia.'),
  ('Meus dados vão para a internet?',
      'Só se você usar Sincronizar ou salvar a cópia na nuvem. No aparelho os dados ficam criptografados. A cópia '
          'de segurança e o arquivo de sincronização vão para onde você escolher, trancados com a sua senha. Quem fez '
          'o app não recebe os seus dados.'),
  ('Como apago todos os meus dados?',
      'Em "Quem está usando?", abra o menu do perfil e toque em Apagar (para o perfil aberto agora, troque antes '
          'para outro). Desinstalar o app também apaga tudo o que está no aparelho. Apague à parte as cópias e o '
          'arquivo de sincronização que você salvou na nuvem.'),
  ('Como mudo para o tema escuro?',
      'Ajustes › Aparência e PIN: Igual ao celular, Claro ou Escuro.'),
];
