// O dinheiro que voltou de uma compra do mesmo mês abate a compra (analise.abater_estornos no computador).
import 'formato.dart';

final _estorno = RegExp(r'ESTORN|REEMBOLS|DEVOLU|DEVOLVID', caseSensitive: false);
const _genericas = {'PIX', 'COMPRA', 'ENVIADO', 'RECEBIDO', 'TRANSFERENCIA', 'DEBITO', 'CARTAO', 'PAGAMENTO', 'PARA'};

Set<String> _quem(String d) => {
      for (final p in normalizar(d).split(' '))
        if (p.length >= 4 && !_genericas.contains(p) && !_estorno.hasMatch(p)) p
    };

/// Posição na lista -> valor que sobrou (0 = não conta). Só aparecem as posições que mudam.
Map<int, double> abaterEstornos(List<({DateTime data, String descricao, double valor, String tipo})> l) {
  final novos = <int, double>{};
  bool mesmoMes(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;
  for (var n = 0; n < l.length; n++) {
    final e = l[n];
    if (e.tipo != 'entrada' || !_estorno.hasMatch(normalizar(e.descricao))) continue;
    final quem = _quem(e.descricao);
    int? melhor;
    for (var m = 0; m < l.length; m++) {
      final c = l[m];
      if (c.tipo != 'saida' || !mesmoMes(c.data, e.data) || (novos[m] ?? c.valor) < e.valor - 0.005) continue;
      if (quem.intersection(_quem(c.descricao)).isEmpty) continue;
      if (melhor == null) {
        melhor = m;
        continue;
      }
      final igual = (c.valor - e.valor).abs() < 0.005, antes = (l[melhor].valor - e.valor).abs() < 0.005;
      if ((igual && !antes) || (igual == antes && c.data.isAfter(l[melhor].data))) melhor = m;
    }
    if (melhor == null) continue;
    novos[melhor] = (((novos[melhor] ?? l[melhor].valor) - e.valor) * 100).round() / 100;
    novos[n] = 0;
  }
  return novos;
}
