import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('Estoque insuficiente apresenta mensagem amigavel', () {
    final erro = PostgrestException(
      message: 'Estoque insuficiente. Disponível: 3.000, necessário: 7.000.',
      code: 'P0001',
    );

    expect(
      mensagemErroMavica(erro),
      'Estoque insuficiente. Disponível: 3, necessário: 7.',
    );
  });

  test('Erro interno nao expoe detalhes tecnicos', () {
    final erro = Exception('Detalhes internos do servidor');

    expect(
      mensagemErroMavica(erro),
      'Tente novamente em instantes.',
    );
  });

  test('Erro de permissao nao expoe detalhes do banco', () {
    final erro = PostgrestException(
      message: 'permission denied',
      code: '42501',
    );

    expect(
      mensagemErroMavica(erro),
      'Tente novamente em instantes.',
    );
  });
}
