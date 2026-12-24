import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_financas/nomes.dart';

void main() {
  test('certo, dúvida e diferente, igual ao computador', () {
    expect(parecidos('PADARIAZINHA CENTRAL', 'PADARIAZINHACENTRAL'), 'certo');
    expect(parecidos('CONSTRUTORA AZU', 'CONSTRUTORA AZULAO'), 'certo');
    expect(parecidos('OFICINA ZEZE LTDA', 'OFICINA ZEZE'), 'certo');
    expect(parecidos('NETFLIX', 'NETFLIX COM'), 'certo');
    expect(parecidos('SUPERMERCADO BOA', 'SUPERMERCADO BELA'), null);
    expect(parecidos('ACADEMIA SMART', 'ACADEMIA TESTE'), null);
    expect(parecidos('ZANZIBAR ROSA', 'ZANZIBAR LIRIO'), 'duvida');
    expect(parecidos('PESSOA ANA SILVA SOUZA', 'PESSOA ANA SILVA SOUSA'), 'duvida');
    expect(chaveNome('COMPRA DEBITO Loja Zeta 1234'), 'LOJA ZETA');
    final (mapa, duvidas) = agrupar({'CONSTRUTORA AZU': 1, 'CONSTRUTORA AZULAO': 2, 'ZANZIBAR ROSA': 1, 'ZANZIBAR LIRIO': 1});
    expect(mapa['CONSTRUTORA AZU'], 'CONSTRUTORA AZULAO');
    expect(duvidas.length, 1);
    expect(agrupar({'CONSTRUTORA AZU': 1, 'CONSTRUTORA AZULAO': 2}, sozinhos: {'CONSTRUTORA AZU'}).$1['CONSTRUTORA AZU'],
        'CONSTRUTORA AZU');
  });
}
