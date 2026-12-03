import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://xslvbtgzdwtcgpkxsova.supabase.co',
    publishableKey: 'sb_publishable_jXLumyz8xOFPgC-rqZoxlA_rdZXKfcI',
  );

  runApp(const MyApp());
}

final supabase = Supabase.instance.client;

String mensagemErroMavica(Object erro) {
  if (erro is PostgrestException && erro.code == 'P0001') {
    return erro.message.replaceAllMapped(
      RegExp(r'(\d+)\.0+\b'),
      (m) => m.group(1)!,
    );
  }

  return 'Tente novamente em instantes.';
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MAVICA ALIMENTOS',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFC62828),
        ),
        scaffoldBackgroundColor: const Color(0xFFFFFBF5),
      ),
      home: const HomePage(),
    );
  }
}

const bool vendasLiberadas = false;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey _produtosKey = GlobalKey();
  final ScrollController _homeScrollController = ScrollController();

  late Future<List<Map<String, dynamic>>> _bannerFuture;
  late Future<List<Map<String, dynamic>>> _cestasFuture;
  late Future<List<Map<String, dynamic>>> _produtosFuture;

  StreamSubscription<AuthState>? _assinaturaSessao;
  String? _usuarioCarrinhoId;

  @override
  void initState() {
    super.initState();

    _usuarioCarrinhoId = supabase.auth.currentUser?.id;

    _assinaturaSessao = supabase.auth.onAuthStateChange.listen((estado) {
      if (!mounted) return;

      final novoUsuarioId = estado.session?.user.id;

      if (_usuarioCarrinhoId == novoUsuarioId) return;

      final usuarioAnterior = _usuarioCarrinhoId;
      _usuarioCarrinhoId = novoUsuarioId;

      if (usuarioAnterior != null) {
        setState(() {
          carrinho.clear();
        });
      }
    });

    _bannerFuture = Future.value([
      {
        'image_url':
            'https://xslvbtgzdwtcgpkxsova.supabase.co/storage/v1/object/public/mavica-imagens/banner-mavica-final.webp',
      },
    ]);
    _carregarCatalogo();
  }

  void _carregarCatalogo() {
    _cestasFuture = supabase
        .rpc('get_baskets_with_availability')
        .then((data) => List<Map<String, dynamic>>.from(data as List));
    _produtosFuture = supabase
        .from('products')
        .select(
          'id, name, sale_price, stock_quantity, category, image_url, description',
        )
        .eq('is_active', true)
        .order('name');
  }

  Future<void> _atualizarCatalogo() async {
    if (!mounted) return;

    setState(() {
      _carregarCatalogo();
    });

    final cestasConsulta = _cestasFuture;
    final produtosConsulta = _produtosFuture;

    try {
      final resultados = await Future.wait([
        cestasConsulta,
        produtosConsulta,
      ]);

      if (!mounted ||
          cestasConsulta != _cestasFuture ||
          produtosConsulta != _produtosFuture) {
        return;
      }

      final estoques = <String, num>{};

      for (final cesta in resultados[0]) {
        estoques["basket:${cesta['id']}"] =
            (cesta['stock_quantity'] as num?) ?? 0;
      }

      for (final produto in resultados[1]) {
        estoques["product:${produto['id']}"] =
            (produto['stock_quantity'] as num?) ?? 0;
      }

      setState(() {
        for (final entrada in carrinho.entries) {
          entrada.value['estoque'] = estoques[entrada.key] ?? 0;
        }
      });
    } catch (erro) {
      debugPrint('Erro ao atualizar estoque: $erro');
    }
  }

  String categoriaSelecionada = 'Todos';

  final Map<String, Map<String, dynamic>> carrinho = {};

  final List<String> categorias = [
    'Todos',
    'Arroz, feijão e grãos',
    'Massas e farinhas',
    'Óleos e temperos',
    'Enlatados e conservas',
    'Biscoitos e doces',
    'Bebidas',
    'Higiene pessoal',
    'Limpeza',
    'Outros alimentos',
  ];

  int get totalItens {
    return carrinho.values.fold<int>(
      0,
      (total, item) => total + (item['quantidade'] as int),
    );
  }

  num get valorTotal {
    return carrinho.values.fold<num>(
      0,
      (total, item) =>
          total + (item['preco'] as num) * (item['quantidade'] as int),
    );
  }

  void adicionarProduto(
    String nome,
    num preco,
    num? estoque, {
    required String itemId,
    required String tipo,
  }) {
    final chave = '$tipo:$itemId';
    final itemAtual = carrinho[chave];

    final quantidadeAtual =
        itemAtual == null ? 0 : itemAtual['quantidade'] as int;

    if (estoque != null && quantidadeAtual + 1 > estoque) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Quantidade disponível em estoque atingida.',
          ),
        ),
      );
      return;
    }

    setState(() {
      if (itemAtual == null) {
        carrinho[chave] = {
          'nome': nome,
          'preco': preco,
          'estoque': estoque,
          'quantidade': 1,
          'item_id': itemId,
          'tipo': tipo,
        };
      } else {
        itemAtual['estoque'] = estoque;
        itemAtual['quantidade'] = quantidadeAtual + 1;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$nome adicionado ao carrinho!'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void diminuirProduto(String nome) {
    setState(() {
      final item = carrinho[nome];

      if (item == null) return;

      final quantidade = item['quantidade'] as int;

      if (quantidade <= 1) {
        carrinho.remove(nome);
      } else {
        item['quantidade'] = quantidade - 1;
      }
    });
  }

  void removerProduto(String nome) {
    setState(() {
      carrinho.remove(nome);
    });
  }

  void abrirCarrinho() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CartPage(
          carrinho: carrinho,
          onAdd: (chave) {
            final item = carrinho[chave];

            if (item != null) {
              adicionarProduto(
                item['nome'] as String,
                item['preco'] as num,
                item['estoque'] as num?,
                itemId: item['item_id'] as String,
                tipo: item['tipo'] as String,
              );
            }
          },
          onRemove: diminuirProduto,
          onDelete: removerProduto,
        ),
      ),
    ).then((_) {
      _atualizarCatalogo();
    });
  }

  Widget _buildMenuLateral() {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              color: Color(0xFFC62828),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'GRUPO MAVICA',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'MAVICA ALIMENTOS',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                Text(
                  'Economia e qualidade para sua família.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('Início'),
            onTap: () => Navigator.pop(context),
          ),
          ListTile(
            leading: const Icon(Icons.shopping_bag_outlined),
            title: const Text('Produtos'),
            onTap: () {
              Navigator.pop(context);
              final alvo = _produtosKey.currentContext;
              if (alvo != null) {
                Scrollable.ensureVisible(
                  alvo,
                  duration: const Duration(milliseconds: 400),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.shopping_cart_outlined),
            title: const Text('Carrinho'),
            onTap: () {
              Navigator.pop(context);
              abrirCarrinho();
            },
          ),
          ListTile(
            leading: const Icon(Icons.chat_outlined),
            title: const Text('Fale Conosco'),
            onTap: () async {
              Navigator.pop(context);
              final uri = Uri.parse('https://wa.me/5543996638995');
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Configurações'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => const SettingsPage()));
            },
          ),
          ListTile(
            leading: const Icon(Icons.groups_outlined),
            title: const Text('Grupo Mavica'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => const GrupoMavicaPage()));
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF0),
      drawer: _buildMenuLateral(),
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu),
            tooltip: "Abrir menu",
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
        title: const Text(
          'MAVICA ALIMENTOS',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Minha conta',
            onPressed: () {
              final usuario = supabase.auth.currentUser;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => usuario != null
                      ? const AccountPage()
                      : const RegisterPage(),
                ),
              ).then((_) {
                _atualizarCatalogo();
              });
            },
            icon: const Icon(
              Icons.person_outline,
              size: 27,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Meu carrinho',
              onPressed: abrirCarrinho,
              icon: Badge(
                label: Text('$totalItens'),
                child: const Icon(
                  Icons.shopping_cart,
                  size: 27,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _homeScrollController,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!vendasLiberadas) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFC62828),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Icon(Icons.campaign_outlined,
                        color: Colors.amber, size: 34),
                    SizedBox(height: 8),
                    Text(
                      'EM BREVE!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.amber,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Estamos preparando tudo para atender você! '
                      'Explore nosso catálogo. Preços ilustrativos '
                      'e compras disponíveis em breve.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF8),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: const Color(0xFFFFE0A3),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1C2),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: const Text(
                      'SEJA BEM-VINDO À NOSSA LOJA',
                      style: TextStyle(
                        color: Color(0xFF9A6200),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final telaLarga = constraints.maxWidth >= 650;

                      final textos = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'MAVICA',
                            style: TextStyle(
                              color: const Color(0xFFC62828),
                              fontSize: telaLarga ? 38 : 30,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                          const Text(
                            'ALIMENTOS',
                            style: TextStyle(
                              color: Color(0xFF333333),
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 3,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Economia e qualidade para sua família.',
                            style: TextStyle(
                              color: Color(0xFFC62828),
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Cestas básicas e alimentos com qualidade, preço justo e atendimento de confiança.',
                            style: TextStyle(
                              color: Color(0xFF666666),
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                        ],
                      );

                      final imagem = FutureBuilder(
                        future: _bannerFuture,
                        builder: (context, snapshot) {
                          final List<dynamic> dados = snapshot.data ?? [];

                          final imagemUrl = dados.isNotEmpty
                              ? dados.first['image_url']?.toString()
                              : null;

                          const imagemAlternativa = Center(
                            child: Icon(
                              Icons.shopping_basket_rounded,
                              size: 100,
                              color: Color(0xFFC62828),
                            ),
                          );

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                height: telaLarga
                                    ? 420
                                    : constraints.maxWidth
                                        .clamp(0.0, 420.0)
                                        .toDouble(),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: imagemUrl != null && imagemUrl.isNotEmpty
                                    ? Image.network(
                                        imagemUrl,
                                        width: double.infinity,
                                        height: double.infinity,
                                        fit: BoxFit.contain,
                                        alignment: telaLarga
                                            ? const Alignment(0.70, 0)
                                            : Alignment.center,
                                        errorBuilder:
                                            (context, error, stackTrace) {
                                          return imagemAlternativa;
                                        },
                                      )
                                    : imagemAlternativa,
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: telaLarga
                                    ? const Alignment(0.70, 0)
                                    : Alignment.center,
                                child: SizedBox(
                                  width: 420,
                                  child: const Text(
                                    'Imagem ilustrativa.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontStyle: FontStyle.italic,
                                      color: Color(0xFF757575),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );

                      if (telaLarga) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: 2,
                              child: textos,
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              flex: 6,
                              child: imagem,
                            ),
                          ],
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          textos,
                          const SizedBox(height: 20),
                          imagem,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  const Divider(color: Color(0xFFFFE0A3)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 10,
                    children: [
                      _destaqueBanner(
                        Icons.verified,
                        'Qualidade',
                      ),
                      _destaqueBanner(
                        Icons.sell,
                        'Preço justo',
                      ),
                      _destaqueBanner(
                        Icons.favorite,
                        'Confiança',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Nossas cestas',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: Color(0xFFC62828),
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 14),
            FutureBuilder(
              future: _cestasFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Text(
                    'Erro ao carregar cestas: ${snapshot.error}',
                  );
                }

                final cestas = [...(snapshot.data ?? [])]..sort((a, b) {
                    final precoA = (a['sale_price'] as num?) ?? 0;
                    final precoB = (b['sale_price'] as num?) ?? 0;
                    return precoA.compareTo(precoB);
                  });

                if (cestas.isEmpty) {
                  return const Text(
                    'Nenhuma cesta cadastrada.',
                  );
                }

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final largura = constraints.maxWidth;

                    final colunas = largura >= 900
                        ? 3
                        : largura < 600
                            ? 1
                            : 2;

                    final larguraCartao =
                        (largura - (colunas - 1) * 12) / colunas;

                    final alturaImagem = larguraCartao;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: cestas.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: colunas,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        mainAxisExtent: alturaImagem + 199,
                      ),
                      itemBuilder: (context, index) {
                        final cesta = cestas[index];

                        final nome = cesta['name'] as String;
                        final imagemUrl = cesta['image_url']?.toString();
                        final preco = (cesta['sale_price'] as num?) ?? 0;
                        final estoque = (cesta['stock_quantity'] as num?) ?? 0;

                        final descricaoBanco = cesta['description'] as String?;

                        final descricao = descricaoBanco != null &&
                                descricaoBanco.trim().isNotEmpty
                            ? descricaoBanco
                            : 'Uma opção para sua família.';

                        void abrirDetalhesCesta() {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => BasketDetailsPage(
                                cestaId: cesta['id'].toString(),
                                nome: nome,
                                preco: preco.toDouble(),
                                estoque: estoque.toDouble(),
                                imagemUrl: imagemUrl,
                                descricao: descricao,
                                onAdd: () {
                                  adicionarProduto(
                                    nome,
                                    preco,
                                    estoque,
                                    itemId: cesta['id'].toString(),
                                    tipo: 'basket',
                                  );
                                },
                              ),
                            ),
                          );
                        }

                        return Card(
                          color: Colors.white,
                          elevation: 1,
                          shadowColor: Colors.black12,
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(
                              color: Color(0xFFF1E8D8),
                              width: 0.8,
                            ),
                          ),
                          child: InkWell(
                            onTap: abrirDetalhesCesta,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: alturaImagem,
                                  width: double.infinity,
                                  child: imagemUrl != null &&
                                          imagemUrl.isNotEmpty
                                      ? Image.network(
                                          imagemUrl,
                                          fit: BoxFit.contain,
                                          errorBuilder:
                                              (context, error, stackTrace) {
                                            return Container(
                                              color: Colors.white,
                                              child: const Icon(
                                                Icons.shopping_basket_rounded,
                                                color: Color(0xFFC62828),
                                                size: 55,
                                              ),
                                            );
                                          },
                                        )
                                      : Container(
                                          color: Colors.white,
                                          child: const Icon(
                                            Icons.shopping_basket_rounded,
                                            color: Color(0xFFC62828),
                                            size: 55,
                                          ),
                                        ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Imagem ilustrativa.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontStyle: FontStyle.italic,
                                      color: Color(0xFF757575),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        11, 8, 11, 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              nome,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF292929),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              descricao,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'R\$ ${preco.toStringAsFixed(2).replaceAll('.', ',')}',
                                              style: const TextStyle(
                                                fontSize: 21,
                                                fontWeight: FontWeight.w900,
                                                color: Color(0xFFC62828),
                                              ),
                                            ),
                                            const SizedBox(height: 7),
                                            SizedBox(
                                              width: double.infinity,
                                              child: ElevatedButton.icon(
                                                onPressed: estoque <= 0
                                                    ? null
                                                    : () {
                                                        adicionarProduto(
                                                          nome,
                                                          preco,
                                                          estoque,
                                                          itemId: cesta['id']
                                                              .toString(),
                                                          tipo: 'basket',
                                                        );
                                                      },
                                                icon: const Icon(
                                                  Icons.add_shopping_cart,
                                                  size: 17,
                                                ),
                                                label: const Text('Adicionar'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFFC62828),
                                                  foregroundColor: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
            Text(
              'Nossos produtos',
              key: _produtosKey,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Color(0xFF333333),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: const Color(0xFFFFF1C2),
              child: ListTile(
                onTap: abrirCarrinho,
                leading: const Icon(
                  Icons.shopping_cart,
                  color: Color(0xFFC62828),
                ),
                title: const Text(
                  'Meu carrinho',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  'Itens: $totalItens | Total: R\$ ${valorTotal.toStringAsFixed(2)}',
                ),
                trailing: const Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: Color(0xFFC62828),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FutureBuilder(
              future: _produtosFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Text(
                    'Erro ao carregar produtos: ${snapshot.error}',
                  );
                }

                final produtos = [...(snapshot.data ?? [])]..sort((a, b) {
                    String normalizar(dynamic valor) {
                      var texto = valor.toString().toLowerCase();
                      const acentos = 'áàâãäéèêëíìîïóòôõöúùûüç';
                      const letras = 'aaaaaeeeeiiiiooooouuuuc';

                      for (var i = 0; i < acentos.length; i++) {
                        texto = texto.replaceAll(acentos[i], letras[i]);
                      }

                      return texto;
                    }

                    return normalizar(a['name'])
                        .compareTo(normalizar(b['name']));
                  });

                if (produtos.isEmpty) {
                  return const Text(
                    'Nenhum produto cadastrado.',
                  );
                }

                final produtosFiltrados = categoriaSelecionada == 'Todos'
                    ? produtos
                    : produtos.where((produto) {
                        return produto['category'] == categoriaSelecionada;
                      }).toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Categorias',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: categorias.map((categoria) {
                        final selecionada = categoriaSelecionada == categoria;

                        return ChoiceChip(
                          label: Text(categoria),
                          selected: selecionada,
                          selectedColor: const Color(0xFFC62828),
                          backgroundColor: Colors.white,
                          elevation: selecionada ? 2 : 0,
                          pressElevation: 3,
                          side: BorderSide(
                            color: selecionada
                                ? const Color(0xFFC62828)
                                : const Color(0xFFE0E0E0),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          labelStyle: TextStyle(
                            color: selecionada
                                ? Colors.white
                                : const Color(0xFFC62828),
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                          onSelected: (selecionado) {
                            setState(() {
                              categoriaSelecionada = categoria;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      categoriaSelecionada == 'Todos'
                          ? 'Todos os produtos'
                          : categoriaSelecionada,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF333333),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (produtosFiltrados.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'Nenhum produto encontrado nesta categoria.',
                        ),
                      ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final largura = constraints.maxWidth;

                        final colunas = largura >= 1000
                            ? 4
                            : largura >= 650
                                ? 3
                                : largura < 340
                                    ? 1
                                    : 2;

                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: produtosFiltrados.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: colunas,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            mainAxisExtent: 350,
                          ),
                          itemBuilder: (context, index) {
                            final produto = produtosFiltrados[index];

                            final nome = produto['name'] ?? 'Produto';
                            final preco = (produto['sale_price'] as num?) ?? 0;
                            final estoque =
                                (produto['stock_quantity'] as num?) ?? 0;
                            final imagemUrl = produto['image_url']?.toString();
                            final chave = nome.toString();

                            final quantidadeNoCarrinho =
                                carrinho["product:${produto['id']}"]
                                        ?['quantidade'] as int? ??
                                    0;

                            return Card(
                              color: Colors.white,
                              elevation: 1,
                              shadowColor: Colors.black12,
                              margin: EdgeInsets.zero,
                              clipBehavior: Clip.antiAlias,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: const BorderSide(
                                  color: Color(0xFFF1E8D8),
                                  width: 0.8,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  InkWell(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) =>
                                              ProductDetailsPage(
                                            nome: nome.toString(),
                                            preco: preco.toDouble(),
                                            estoque: estoque.toDouble(),
                                            imagemUrl: imagemUrl,
                                            descricao: produto['description']
                                                    ?.toString() ??
                                                '',
                                            onAdd: () {
                                              adicionarProduto(
                                                chave,
                                                preco,
                                                estoque,
                                                itemId:
                                                    produto['id'].toString(),
                                                tipo: 'product',
                                              );
                                            },
                                          ),
                                        ),
                                      );
                                    },
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          height: 170,
                                          width: double.infinity,
                                          child: imagemUrl != null &&
                                                  imagemUrl.isNotEmpty
                                              ? Image.network(
                                                  imagemUrl,
                                                  fit: BoxFit.contain,
                                                  errorBuilder: (context, error,
                                                      stackTrace) {
                                                    return Container(
                                                      color: Colors.white,
                                                      child: const Icon(
                                                        Icons
                                                            .shopping_basket_rounded,
                                                        color:
                                                            Color(0xFFC62828),
                                                        size: 55,
                                                      ),
                                                    );
                                                  },
                                                )
                                              : Container(
                                                  color: Colors.white,
                                                  child: const Icon(
                                                    Icons
                                                        .shopping_basket_rounded,
                                                    color: Color(0xFFC62828),
                                                    size: 55,
                                                  ),
                                                ),
                                        ),
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 4,
                                          ),
                                          child: Text(
                                            'Imagem ilustrativa.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontStyle: FontStyle.italic,
                                              color: Color(0xFF757575),
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 10, 12, 4),
                                          child: Text(
                                            nome.toString(),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF292929),
                                              height: 1.25,
                                              letterSpacing: 0.1,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          11, 2, 11, 10),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Icon(
                                                    estoque <= 0
                                                        ? Icons.cancel_outlined
                                                        : Icons
                                                            .check_circle_outline,
                                                    size: 14,
                                                    color: estoque <= 0
                                                        ? Colors.red
                                                        : Colors.green.shade700,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Expanded(
                                                    child: Text(
                                                      estoque <= 0
                                                          ? 'Indisponível'
                                                          : 'Disponível',
                                                      style: TextStyle(
                                                        color: estoque <= 0
                                                            ? Colors.red
                                                            : Colors
                                                                .green.shade700,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (quantidadeNoCarrinho > 0)
                                                Text(
                                                  'No carrinho: $quantidadeNoCarrinho',
                                                  style: TextStyle(
                                                    color: Colors.grey.shade600,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'R\$ ${preco.toStringAsFixed(2).replaceAll('.', ',')}',
                                                style: const TextStyle(
                                                  fontSize: 21,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFFC62828),
                                                  letterSpacing: -0.4,
                                                ),
                                              ),
                                              const SizedBox(height: 7),
                                              SizedBox(
                                                width: double.infinity,
                                                child: ElevatedButton.icon(
                                                  onPressed: estoque <= 0
                                                      ? null
                                                      : () {
                                                          adicionarProduto(
                                                            chave,
                                                            preco,
                                                            estoque,
                                                            itemId:
                                                                produto['id']
                                                                    .toString(),
                                                            tipo: 'product',
                                                          );
                                                        },
                                                  icon: const Icon(
                                                    Icons.add_shopping_cart,
                                                    size: 17,
                                                  ),
                                                  label: const Text(
                                                    'Adicionar',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFFC62828),
                                                    foregroundColor:
                                                        Colors.white,
                                                    disabledBackgroundColor:
                                                        Colors.grey.shade300,
                                                    disabledForegroundColor:
                                                        Colors.grey,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      vertical: 11,
                                                    ),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              12),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1C2),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFFFFD54F),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_shipping,
                    color: Color(0xFFC62828),
                    size: 34,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Receba em sua casa!',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFC62828),
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Entrega por R\$ 3,00 ou retirada gratuita.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF5D4930),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Center(
              child: Text(
                'MAVICA ALIMENTOS',
                style: TextStyle(
                  color: Color(0xFFC62828),
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _assinaturaSessao?.cancel();
    _homeScrollController.dispose();
    super.dispose();
  }
}

Widget _destaqueBanner(IconData icone, String texto) {
  return Container(
    padding: const EdgeInsets.symmetric(
      horizontal: 10,
      vertical: 8,
    ),
    decoration: BoxDecoration(
      color: const Color(0xFFC62828),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(
        color: const Color(0xFFFFD54F),
        width: 1,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icone,
          color: const Color(0xFFFFD54F),
          size: 16,
        ),
        const SizedBox(width: 5),
        Text(
          texto,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );
}

class ProductDetailsPage extends StatelessWidget {
  final String nome;
  final double preco;
  final double estoque;
  final String? imagemUrl;
  final String descricao;
  final VoidCallback onAdd;

  const ProductDetailsPage({
    super.key,
    required this.nome,
    required this.preco,
    required this.estoque,
    this.imagemUrl,
    required this.descricao,
    required this.onAdd,
  });

  static const Color _vermelho = Color(0xFFC62828);
  static const Color _fundo = Color(0xFFFFF8E8);

  Widget _imagemProduto(bool telaLarga) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: telaLarga ? 400 : 320,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFF1E8D8),
            ),
          ),
          child: imagemUrl != null && imagemUrl!.isNotEmpty
              ? Image.network(
                  imagemUrl!,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) {
                    return const Icon(
                      Icons.shopping_basket_rounded,
                      size: 110,
                      color: _vermelho,
                    );
                  },
                )
              : const Icon(
                  Icons.shopping_basket_rounded,
                  size: 110,
                  color: _vermelho,
                ),
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'Imagem meramente ilustrativa. Marcas e embalagens podem variar conforme a disponibilidade.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: Color(0xFF757575),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  Widget _informacoesProduto(bool telaLarga) {
    final disponivel = estoque > 0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(telaLarga ? 28 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFF1E8D8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'MAVICA ALIMENTOS',
            style: TextStyle(
              color: _vermelho,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            nome,
            style: TextStyle(
              fontSize: telaLarga ? 32 : 26,
              fontWeight: FontWeight.bold,
              color: const Color(0xFF252525),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'R\$ ${preco.toStringAsFixed(2).replaceAll('.', ',')}',
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.bold,
              color: _vermelho,
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: disponivel
                    ? const Color(0xFFE8F5E9)
                    : const Color(0xFFFFEBEE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    disponivel
                        ? Icons.check_circle_outline
                        : Icons.cancel_outlined,
                    size: 18,
                    color: disponivel ? const Color(0xFF2E7D32) : _vermelho,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      disponivel
                          ? 'Disponível em estoque'
                          : 'Produto indisponível',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: disponivel ? const Color(0xFF2E7D32) : _vermelho,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (descricao.trim().isNotEmpty) ...[
            const SizedBox(height: 22),
            const Divider(),
            const SizedBox(height: 12),
            const Text(
              'Sobre o produto',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              descricao,
              style: const TextStyle(
                fontSize: 15,
                color: Color(0xFF666666),
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 26),
          ElevatedButton.icon(
            onPressed: disponivel ? onAdd : null,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text(
              'ADICIONAR AO CARRINHO',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _vermelho,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 54),
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 16,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Economia e qualidade para sua família.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Color(0xFF777777),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fundo,
      appBar: AppBar(
        title: const Text('Detalhes do produto'),
        backgroundColor: _vermelho,
        foregroundColor: Colors.white,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final telaLarga = constraints.maxWidth >= 800;

          return SingleChildScrollView(
            padding: EdgeInsets.all(telaLarga ? 32 : 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 1100,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (telaLarga)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: _imagemProduto(true),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 5,
                            child: _informacoesProduto(true),
                          ),
                        ],
                      )
                    else ...[
                      _imagemProduto(false),
                      const SizedBox(height: 16),
                      _informacoesProduto(false),
                    ],
                    const SizedBox(height: 30),
                    const Text(
                      'MAVICA ALIMENTOS',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: _vermelho,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class BasketDetailsPage extends StatefulWidget {
  final String cestaId;
  final String nome;
  final double preco;
  final double estoque;
  final String? imagemUrl;
  final String descricao;
  final VoidCallback onAdd;

  const BasketDetailsPage({
    super.key,
    required this.cestaId,
    required this.nome,
    required this.preco,
    required this.estoque,
    this.imagemUrl,
    required this.descricao,
    required this.onAdd,
  });

  @override
  State<BasketDetailsPage> createState() => _BasketDetailsPageState();
}

class _BasketDetailsPageState extends State<BasketDetailsPage> {
  static const Color _vermelho = Color(0xFFC62828);
  static const Color _fundo = Color(0xFFFFF8E8);

  late Future<List<Map<String, dynamic>>> _composicao;

  @override
  void initState() {
    super.initState();
    _composicao = _carregarComposicao();
  }

  Future<List<Map<String, dynamic>>> _carregarComposicao() async {
    final dados = await supabase
        .from('basket_items')
        .select(
          'quantity, products(name, unit, image_url, category, description)',
        )
        .eq('basket_id', widget.cestaId);

    return List<Map<String, dynamic>>.from(dados);
  }

  String _formatarQuantidade(num quantidade) {
    if (quantidade == quantidade.roundToDouble()) {
      return quantidade.toInt().toString();
    }

    return quantidade.toString().replaceAll('.', ',');
  }

  String _formatarUnidade(String unidade, num quantidade) {
    switch (unidade) {
      case 'un':
        return quantidade == 1 ? 'unidade' : 'unidades';
      case 'pacote':
        return quantidade == 1 ? 'pacote' : 'pacotes';
      case 'litro':
        return quantidade == 1 ? 'litro' : 'litros';
      case 'dúzia':
        return quantidade == 1 ? 'dúzia' : 'dúzias';
      default:
        return unidade;
    }
  }

  Widget _imagem(
    String? url, {
    double tamanhoIcone = 70,
  }) {
    final alternativa = Center(
      child: Icon(
        Icons.shopping_basket_rounded,
        color: _vermelho,
        size: tamanhoIcone,
      ),
    );

    if (url == null || url.isEmpty) {
      return alternativa;
    }

    return Image.network(
      url,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) {
        return alternativa;
      },
    );
  }

  Widget _painel(Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFF1E8D8),
        ),
      ),
      child: child,
    );
  }

  Widget _imagemPrincipal(bool telaLarga) {
    return Column(
      children: [
        _painel(
          SizedBox(
            height: telaLarga ? 360 : 250,
            width: double.infinity,
            child: _imagem(
              widget.imagemUrl,
              tamanhoIcone: 110,
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Imagem meramente ilustrativa. Marcas e embalagens podem variar conforme a disponibilidade.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontStyle: FontStyle.italic,
            color: Color(0xFF757575),
          ),
        ),
      ],
    );
  }

  Widget _informacoes(bool telaLarga) {
    final disponivel = widget.estoque > 0;

    return _painel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'MAVICA ALIMENTOS',
            style: TextStyle(
              color: _vermelho,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.nome,
            style: TextStyle(
              fontSize: telaLarga ? 32 : 26,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'R\$ ${widget.preco.toStringAsFixed(2).replaceAll('.', ',')}',
            style: const TextStyle(
              color: _vermelho,
              fontSize: 34,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(
                disponivel ? Icons.check_circle_outline : Icons.cancel_outlined,
                color: disponivel ? const Color(0xFF2E7D32) : _vermelho,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  disponivel ? 'Disponível em estoque' : 'Cesta indisponível',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: disponivel ? const Color(0xFF2E7D32) : _vermelho,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            widget.descricao,
            style: const TextStyle(
              fontSize: 15,
              color: Color(0xFF666666),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: disponivel ? widget.onAdd : null,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text(
              'ADICIONAR AO CARRINHO',
              textAlign: TextAlign.center,
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _vermelho,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Economia e qualidade para sua família.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF757575),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemComposicao(
    Map<String, dynamic> item,
  ) {
    final produto = Map<String, dynamic>.from(
      item['products'] as Map,
    );

    final nome = produto['name']?.toString() ?? 'Produto';
    final unidade = produto['unit']?.toString() ?? 'un';
    final quantidade = (item['quantity'] as num?) ?? 0;
    final imagemUrl = produto['image_url']?.toString();
    final descricao = produto['description']?.toString();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            height: 58,
            child: _imagem(
              imagemUrl,
              tamanhoIcone: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nome,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (descricao != null && descricao.trim().isNotEmpty)
                  Text(
                    descricao,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF757575),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${_formatarQuantidade(quantidade)} ${_formatarUnidade(unidade, quantidade)}',
            style: const TextStyle(
              color: _vermelho,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _listaComposicao() {
    return _painel(
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _composicao,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(
                color: _vermelho,
              ),
            );
          }

          if (snapshot.hasError) {
            return Column(
              children: [
                const Text(
                  'Não foi possível carregar a composição.',
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _composicao = _carregarComposicao();
                    });
                  },
                  child: const Text('Tentar novamente'),
                ),
              ],
            );
          }

          final itens = snapshot.data ?? [];

          final visiveis = itens
              .where(
                (item) => item['products'] is Map,
              )
              .toList();

          if (itens.isEmpty) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'O que vem nesta cesta?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 14),
                Text(
                  'Composição ainda não cadastrada.',
                ),
              ],
            );
          }

          String normalizar(dynamic valor) {
            var texto = valor.toString().toLowerCase();
            const acentos = 'áàâãäéèêëíìîïóòôõöúùûüç';
            const letras = 'aaaaaeeeeiiiiooooouuuuc';

            for (var i = 0; i < acentos.length; i++) {
              texto = texto.replaceAll(acentos[i], letras[i]);
            }

            return texto;
          }

          visiveis.sort((a, b) {
            return normalizar(a['products']['name'])
                .compareTo(normalizar(b['products']['name']));
          });

          final grupos = <String, List<Map<String, dynamic>>>{};

          for (final item in visiveis) {
            final categoria =
                (item['products'] as Map)['category']?.toString() ??
                    'Outros produtos';

            grupos.putIfAbsent(categoria, () => []).add(item);
          }

          final categoriasOrdenadas = grupos.keys.toList()
            ..sort((a, b) => normalizar(a).compareTo(normalizar(b)));

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'O que vem nesta cesta?',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${visiveis.length} tipos de produtos',
                style: const TextStyle(
                  color: _vermelho,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (visiveis.length != itens.length)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Alguns itens da composição não estão disponíveis para visualização.',
                  ),
                ),
              const SizedBox(height: 16),
              for (final categoria in categoriasOrdenadas) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1C2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    categoria,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF9A6200),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                for (final item in grupos[categoria]!) ...[
                  _itemComposicao(item),
                  const Divider(
                    color: Color(0xFFF1E8D8),
                    height: 1,
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fundo,
      appBar: AppBar(
        title: const Text('Detalhes da cesta'),
        backgroundColor: _vermelho,
        foregroundColor: Colors.white,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final telaLarga = constraints.maxWidth >= 800;

          return SingleChildScrollView(
            padding: EdgeInsets.all(telaLarga ? 32 : 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 1100,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (telaLarga)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _imagemPrincipal(true),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _informacoes(true),
                          ),
                        ],
                      )
                    else ...[
                      _imagemPrincipal(false),
                      const SizedBox(height: 16),
                      _informacoes(false),
                    ],
                    const SizedBox(height: 24),
                    _listaComposicao(),
                    const SizedBox(height: 30),
                    const Text(
                      'MAVICA ALIMENTOS',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _vermelho,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class CartPage extends StatefulWidget {
  final Map<String, Map<String, dynamic>> carrinho;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onDelete;

  const CartPage({
    super.key,
    required this.carrinho,
    required this.onAdd,
    required this.onRemove,
    required this.onDelete,
  });

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  void adicionar(String nome) {
    widget.onAdd(nome);
    setState(() {});
  }

  void diminuir(String nome) {
    widget.onRemove(nome);
    setState(() {});
  }

  void excluir(String nome) {
    widget.onDelete(nome);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final carrinho = widget.carrinho;
    final produtos = carrinho.entries.toList();

    final total = carrinho.values.fold<num>(
      0,
      (soma, item) =>
          soma + (item['preco'] as num) * (item['quantidade'] as int),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF2),
      appBar: AppBar(
        title: const Text(
          'Meu carrinho',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: carrinho.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.shopping_cart_outlined,
                      size: 80,
                      color: Color(0xFFC62828),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Seu carrinho está vazio.',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Adicione produtos para começar suas compras.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    itemCount: produtos.length,
                    itemBuilder: (context, index) {
                      final entry = produtos[index];
                      final chave = entry.key;
                      final item = entry.value;
                      final nome = item['nome'] as String;
                      final quantidade = item['quantidade'] as int;
                      final preco = item['preco'] as num;

                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: ListTile(
                          title: Text(
                            nome,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            'R\$ ${preco.toStringAsFixed(2)} cada',
                          ),
                          leading: IconButton(
                            icon: const Icon(Icons.remove),
                            onPressed: () => diminuir(chave),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$quantidade'),
                              IconButton(
                                icon: const Icon(Icons.add),
                                onPressed: () => adicionar(chave),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete,
                                  color: Colors.red,
                                ),
                                onPressed: () => excluir(chave),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Subtotal: R\$ ${total.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFC62828),
                        ),
                      ),
                      const SizedBox(height: 15),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: vendasLiberadas
                              ? () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => CheckoutPage(
                                        carrinho: carrinho,
                                      ),
                                    ),
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.shopping_bag),
                          label: Text(vendasLiberadas
                              ? 'Finalizar compra'
                              : 'Compras em breve'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFC62828),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.all(16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class CheckoutPage extends StatefulWidget {
  final Map<String, Map<String, dynamic>> carrinho;

  const CheckoutPage({
    super.key,
    required this.carrinho,
  });

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  String recebimento = 'entrega';
  String pagamento = 'pix';

  bool carregando = true;
  bool salvando = false;

  Map<String, dynamic>? endereco;

  final nomeController = TextEditingController();
  final telefoneController = TextEditingController();
  final cepController = TextEditingController();
  final ruaController = TextEditingController();
  final numeroController = TextEditingController();
  final complementoController = TextEditingController();
  final bairroController = TextEditingController();
  final referenciaController = TextEditingController();

  @override
  void initState() {
    super.initState();
    carregarEndereco();
  }

  @override
  void dispose() {
    nomeController.dispose();
    telefoneController.dispose();
    cepController.dispose();
    ruaController.dispose();
    numeroController.dispose();
    complementoController.dispose();
    bairroController.dispose();
    referenciaController.dispose();
    super.dispose();
  }

  Future<void> carregarEndereco() async {
    final usuario = supabase.auth.currentUser;

    if (usuario == null) {
      setState(() => carregando = false);
      return;
    }

    try {
      final dados = await supabase
          .from('customer_addresses')
          .select()
          .eq('customer_id', usuario.id)
          .maybeSingle();

      if (dados != null) {
        endereco = dados;
        nomeController.text = dados['recipient_name'] ?? '';
        telefoneController.text = dados['phone'] ?? '';
        cepController.text = dados['postal_code'] ?? '';
        ruaController.text = dados['street'] ?? '';
        numeroController.text = dados['number'] ?? '';
        complementoController.text = dados['complement'] ?? '';
        bairroController.text = dados['neighborhood'] ?? '';
        referenciaController.text = dados['reference'] ?? '';
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar endereço: $e')),
        );
      }
    }

    if (mounted) {
      setState(() => carregando = false);
    }
  }

  num get subtotal {
    return widget.carrinho.values.fold<num>(
      0,
      (soma, item) =>
          soma + (item['preco'] as num) * (item['quantidade'] as int),
    );
  }

  num get taxaEntrega => recebimento == 'entrega' ? 3.00 : 0.00;

  num get total => subtotal + taxaEntrega;

  Future<void> finalizarCompra() async {
    if (!vendasLiberadas) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('As compras serão liberadas em breve!'),
        ),
      );
      return;
    }

    final usuario = supabase.auth.currentUser;

    if (usuario == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Faça login para realizar o pedido.'),
        ),
      );
      return;
    }

    if (widget.carrinho.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Seu carrinho está vazio.'),
        ),
      );
      return;
    }

    if (recebimento == 'entrega') {
      if (nomeController.text.trim().isEmpty ||
          ruaController.text.trim().isEmpty ||
          numeroController.text.trim().isEmpty ||
          bairroController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Preencha nome, rua, número e bairro.'),
          ),
        );
        return;
      }
    }

    setState(() => salvando = true);

    try {
      String? enderecoId;

      // 1. Salvar ou atualizar o endereço de entrega.
      if (recebimento == 'entrega') {
        final dadosEndereco = {
          'customer_id': usuario.id,
          'recipient_name': nomeController.text.trim(),
          'phone': telefoneController.text.trim(),
          'postal_code': cepController.text.trim(),
          'street': ruaController.text.trim(),
          'number': numeroController.text.trim(),
          'complement': complementoController.text.trim(),
          'neighborhood': bairroController.text.trim(),
          'city': 'Londrina',
          'state': 'PR',
          'reference': referenciaController.text.trim(),
        };

        if (endereco != null) {
          final atualizado = await supabase
              .from('customer_addresses')
              .update(dadosEndereco)
              .eq('id', endereco!['id'])
              .eq('customer_id', usuario.id)
              .select('id')
              .single();

          enderecoId = atualizado['id'].toString();
        } else {
          final cadastrado = await supabase
              .from('customer_addresses')
              .insert(dadosEndereco)
              .select('id')
              .single();

          enderecoId = cadastrado['id'].toString();
        }
      }

      // 2. Preparar os itens para a função do Supabase.
      final itens = widget.carrinho.values.map((item) {
        return {
          'item_type': item['tipo'],
          'item_id': item['item_id'],
          'quantity': item['quantidade'],
        };
      }).toList();

      // 3. Registrar o pedido e todos os itens em uma única transação.
      final pedido = await supabase.rpc(
        'create_order_with_items',
        params: {
          'p_fulfillment': recebimento,
          'p_address_id': enderecoId,
          'p_payment_method': pagamento,
          'p_items': itens,
          'p_customer_notes': null,
        },
      );

      if (!mounted) return;

// Limpar o carrinho após salvar o pedido.
      widget.carrinho.clear();

// Atualizar a tela principal.
      setState(() {});

// 4. Mostrar confirmação.
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Pedido realizado!'),
          content: Text(
            'Seu pedido nº ${pedido['order_number']} foi registrado com sucesso.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).popUntil(
                  (route) => route.isFirst,
                );
              },
              child: const Text('Voltar à loja'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Não foi possível registrar o pedido: ${mensagemErroMavica(e)}'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => salvando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (carregando) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Finalizar compra'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Text(
              'Forma de recebimento',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            RadioListTile<String>(
              title: const Text('Entrega — R\$ 3,00'),
              value: 'entrega',
              groupValue: recebimento,
              onChanged: (valor) {
                setState(() => recebimento = valor!);
              },
            ),
            RadioListTile<String>(
              title: const Text('Retirada — Grátis'),
              value: 'retirada',
              groupValue: recebimento,
              onChanged: (valor) {
                setState(() => recebimento = valor!);
              },
            ),
            if (recebimento == 'entrega') ...[
              const Divider(height: 30),
              const Text(
                'Endereço de entrega',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (endereco != null)
                const Text(
                  'Endereço cadastrado. Você pode atualizar os dados abaixo.',
                ),
              campo('Nome do destinatário', nomeController),
              campo('Telefone', telefoneController),
              campo('CEP', cepController),
              campo('Rua', ruaController),
              campo('Número', numeroController),
              campo('Complemento', complementoController),
              campo('Bairro', bairroController),
              campo('Referência', referenciaController),
            ],
            const Divider(height: 30),
            const Text(
              'Forma de pagamento',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            RadioListTile<String>(
              title: const Text('Pix'),
              value: 'pix',
              groupValue: pagamento,
              onChanged: (valor) {
                setState(() => pagamento = valor!);
              },
            ),
            RadioListTile<String>(
              title: const Text('Dinheiro'),
              value: 'dinheiro',
              groupValue: pagamento,
              onChanged: (valor) {
                setState(() => pagamento = valor!);
              },
            ),
            RadioListTile<String>(
              title: const Text('Cartão de débito'),
              value: 'debito',
              groupValue: pagamento,
              onChanged: (valor) {
                setState(() => pagamento = valor!);
              },
            ),
            RadioListTile<String>(
              title: const Text('Cartão de crédito'),
              value: 'credito',
              groupValue: pagamento,
              onChanged: (valor) {
                setState(() => pagamento = valor!);
              },
            ),
            const Divider(height: 30),
            const Text(
              'Resumo do pedido',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            resumo('Subtotal', subtotal),
            resumo('Entrega', taxaEntrega),
            const Divider(),
            resumo('TOTAL', total, destaque: true),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: salvando ? null : finalizarCompra,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.all(16),
                ),
                child: const Text('Confirmar pedido'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget campo(String titulo, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: titulo,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget resumo(String titulo, num valor, {bool destaque = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            titulo,
            style: TextStyle(
              fontWeight: destaque ? FontWeight.bold : FontWeight.normal,
              fontSize: destaque ? 21 : 16,
            ),
          ),
          Text(
            'R\$ ${valor.toStringAsFixed(2)}',
            style: TextStyle(
              fontWeight: destaque ? FontWeight.bold : FontWeight.normal,
              fontSize: destaque ? 21 : 16,
              color: destaque ? const Color(0xFFC62828) : null,
            ),
          ),
        ],
      ),
    );
  }
}

// NOVA TELA DE CADASTRO
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();

  final nomeController = TextEditingController();
  final telefoneController = TextEditingController();
  final emailController = TextEditingController();
  final senhaController = TextEditingController();

  bool carregando = false;
  bool ocultarSenha = true;

  @override
  void dispose() {
    nomeController.dispose();
    telefoneController.dispose();
    emailController.dispose();
    senhaController.dispose();
    super.dispose();
  }

  Future<void> cadastrar() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => carregando = true);

    try {
      final resposta = await Supabase.instance.client.auth.signUp(
        email: emailController.text.trim(),
        password: senhaController.text,
        data: {
          'full_name': nomeController.text.trim(),
          'phone': telefoneController.text.trim(),
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resposta.session != null
                ? "Cadastro realizado com sucesso! Você já pode acessar sua conta."
                : "Cadastro recebido! Se já possui conta, escolha Entrar. Se for novo cadastro, confirme o e-mail caso solicitado.",
          ),
        ),
      );
    } catch (erro) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao cadastrar: $erro')),
      );
    } finally {
      if (mounted) {
        setState(() => carregando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Minha conta'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              const Icon(
                Icons.person_add_alt_1,
                size: 70,
                color: Color(0xFFC62828),
              ),
              const SizedBox(height: 16),
              const Text(
                'Criar minha conta',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: nomeController,
                decoration: const InputDecoration(
                  labelText: 'Nome completo',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person),
                ),
                validator: (valor) => valor == null || valor.trim().isEmpty
                    ? 'Informe seu nome completo'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: telefoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefone',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.phone),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'E-mail',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.email),
                ),
                validator: (valor) => valor == null ||
                        !RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(valor.trim())
                    ? 'Informe um e-mail válido'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: senhaController,
                obscureText: ocultarSenha,
                decoration: InputDecoration(
                  labelText: 'Senha',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.lock),
                  suffixIcon: IconButton(
                    icon: Icon(
                      ocultarSenha ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () {
                      setState(() {
                        ocultarSenha = !ocultarSenha;
                      });
                    },
                  ),
                ),
                validator: (valor) => valor == null || valor.length < 6
                    ? 'A senha precisa ter pelo menos 6 caracteres'
                    : null,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: carregando ? null : cadastrar,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFC62828),
                    foregroundColor: Colors.white,
                  ),
                  child: carregando
                      ? const CircularProgressIndicator(
                          color: Colors.white,
                        )
                      : const Text(
                          "CRIAR CONTA",
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const LoginPage(),
                    ),
                  );
                },
                child: const Text(
                  "Já tem uma conta? Entrar",
                  style: TextStyle(
                    color: Color(0xFFC62828),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final emailController = TextEditingController();
  final senhaController = TextEditingController();

  bool carregando = false;
  bool ocultarSenha = true;

  @override
  void dispose() {
    emailController.dispose();
    senhaController.dispose();
    super.dispose();
  }

  Future<void> entrar() async {
    if (emailController.text.trim().isEmpty || senhaController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preencha o e-mail e a senha.')),
      );
      return;
    }

    setState(() => carregando = true);

    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: emailController.text.trim(),
        password: senhaController.text,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login realizado com sucesso!')),
      );

      Navigator.pop(context);
    } on AuthException catch (erro) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível entrar: ${erro.message}')),
      );
    } catch (erro) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ocorreu um erro. Tente novamente.')),
      );
    } finally {
      if (mounted) {
        setState(() => carregando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Entrar na MAVICA'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.person_outline,
                  size: 75,
                  color: Color(0xFFC62828),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Bem-vindo de volta!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 30),
                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'E-mail',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: senhaController,
                  obscureText: ocultarSenha,
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(
                        ocultarSenha ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () {
                        setState(() {
                          ocultarSenha = !ocultarSenha;
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: carregando ? null : entrar,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFC62828),
                      foregroundColor: Colors.white,
                    ),
                    child: carregando
                        ? const CircularProgressIndicator(
                            color: Colors.white,
                          )
                        : const Text(
                            'ENTRAR',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool carregando = true;
  String nome = '';
  String telefone = '';
  String email = '';
  bool administrador = false;
  String? erro;
  @override
  void initState() {
    super.initState();
    carregarPerfil();
  }

  Future<void> carregarPerfil() async {
    final usuario = supabase.auth.currentUser;

    if (usuario == null) {
      if (!mounted) return;
      setState(() {
        erro = 'Você precisa entrar na sua conta.';
        carregando = false;
      });
      return;
    }

    try {
      final perfil = await supabase
          .from('profiles')
          .select('full_name, phone, role, is_active')
          .eq('id', usuario.id)
          .maybeSingle();

      if (!mounted) return;

      setState(() {
        nome = perfil?['full_name'] ?? 'Nome não informado';
        telefone = perfil?['phone'] ?? 'Telefone não informado';
        email = usuario.email ?? 'E-mail não informado';

        final cargo = perfil?['role']?.toString();
        final ativo = perfil?['is_active'] == true;

        administrador =
            ativo && (cargo == 'admin_geral' || cargo == 'admin_operacional');

        carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        erro = 'Não foi possível carregar seus dados.';
        carregando = false;
      });
    }
  }

  Future<void> editarDados() async {
    final usuario = supabase.auth.currentUser;

    if (usuario == null) return;

    final nomeController = TextEditingController(text: nome);
    final telefoneController = TextEditingController(
      text: telefone == 'Telefone não informado' ? '' : telefone,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Editar meus dados'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nomeController,
                decoration: const InputDecoration(
                  labelText: 'Nome completo',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: telefoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefone',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CANCELAR'),
            ),
            ElevatedButton(
              onPressed: () async {
                final novoNome = nomeController.text.trim();
                final novoTelefone = telefoneController.text.trim();

                if (novoNome.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Informe seu nome completo.'),
                    ),
                  );
                  return;
                }

                try {
                  await supabase.from('profiles').update({
                    'full_name': novoNome,
                    'phone': novoTelefone.isEmpty ? null : novoTelefone,
                  }).eq('id', usuario.id);

                  if (!mounted) return;
                  if (!dialogContext.mounted) return;

                  setState(() {
                    nome = novoNome;
                    telefone = novoTelefone.isEmpty
                        ? 'Telefone não informado'
                        : novoTelefone;
                  });

                  Navigator.pop(dialogContext);

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Dados atualizados com sucesso!'),
                    ),
                  );
                } catch (e) {
                  if (!mounted || !dialogContext.mounted) return;

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Não foi possível atualizar os dados.'),
                    ),
                  );
                }
              },
              child: const Text('SALVAR'),
            ),
          ],
        );
      },
    );

    nomeController.dispose();
    telefoneController.dispose();
  }

  Future<void> sairDaConta() async {
    await supabase.auth.signOut();

    if (!mounted) return;

    Navigator.of(context).popUntil((route) => route.isFirst);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Você saiu da sua conta.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
        title: const Text('Minha conta'),
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : erro != null
              ? Center(child: Text(erro!))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.account_circle,
                        size: 90,
                        color: Color(0xFFC62828),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'MEUS DADOS',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 25),
                      ListTile(
                        leading: const Icon(Icons.person),
                        title: const Text('Nome completo'),
                        subtitle: Text(nome),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.email),
                        title: const Text('E-mail'),
                        subtitle: Text(email),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.phone),
                        title: const Text('Telefone'),
                        subtitle: Text(telefone),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const OrdersPage(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.shopping_bag),
                        label: const Text('MEUS PEDIDOS'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFC62828),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (administrador) ...[
                        ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const AdminPage(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.admin_panel_settings),
                          label: const Text('PAINEL ADMINISTRATIVO'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF333333),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.all(16),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      ElevatedButton.icon(
                        onPressed: editarDados,
                        icon: const Icon(Icons.edit),
                        label: const Text('EDITAR DADOS'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFC107),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: sairDaConta,
                        icon: const Icon(Icons.logout),
                        label: const Text('SAIR DA CONTA'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFC62828),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  bool carregando = true;
  String? erro;
  List<Map<String, dynamic>> pedidos = [];
  String? pedidoConfirmandoId;

  @override
  void initState() {
    super.initState();
    carregarPedidos();
  }

  Future<void> carregarPedidos() async {
    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      final usuario = supabase.auth.currentUser;

      if (usuario == null) {
        throw Exception('Você precisa entrar na sua conta.');
      }

      final resposta = await supabase
          .from('orders')
          .select(
            'order_number, status, fulfillment, total, payment_status, created_at',
          )
          .eq('customer_id', usuario.id)
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        pedidos = List<Map<String, dynamic>>.from(resposta);
        carregando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        erro = 'Não foi possível carregar seus pedidos: $e';
        carregando = false;
      });
    }
  }

  String nomeStatus(String? status) {
    const nomes = {
      'aguardando_confirmacao': 'Aguardando confirmação',
      'confirmado': 'Confirmado',
      'em_preparacao': 'Em preparação',
      'pronto_para_retirada': 'Pronto para retirada',
      'saiu_para_entrega': 'Saiu para entrega',
      'concluido': 'Concluído',
      'cancelado': 'Cancelado',
    };

    return nomes[status] ?? status ?? 'Não informado';
  }

  String nomePagamento(String? pagamento) {
    const nomes = {
      'pendente': 'Pendente',
      'pago': 'Pago',
      'estornado': 'Estornado',
      'falhou': 'Falhou',
    };

    return nomes[pagamento] ?? pagamento ?? 'Não informado';
  }

  String nomeEntrega(String? entrega) {
    const nomes = {
      'entrega': 'Entrega',
      'retirada': 'Retirada',
    };

    return nomes[entrega] ?? entrega ?? 'Não informado';
  }

  String formatarData(dynamic data) {
    if (data == null) return 'Data não informada';

    final dataPedido = DateTime.parse(data.toString()).toLocal();

    final dia = dataPedido.day.toString().padLeft(2, '0');
    final mes = dataPedido.month.toString().padLeft(2, '0');
    final ano = dataPedido.year;
    final hora = dataPedido.hour.toString().padLeft(2, '0');
    final minuto = dataPedido.minute.toString().padLeft(2, '0');

    return '$dia/$mes/$ano às $hora:$minuto';
  }

  String formatarValor(dynamic valor) {
    final numero = num.tryParse(valor.toString()) ?? 0;
    final partes = numero.toStringAsFixed(2).split('.');
    return 'R\$ ${partes[0]},${partes[1]}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
        title: const Text('Meus pedidos'),
        actions: [
          IconButton(
            onPressed: carregarPedidos,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar pedidos',
          ),
        ],
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 48,
                          color: Color(0xFFC62828),
                        ),
                        const SizedBox(height: 12),
                        Text(erro!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: carregarPedidos,
                          child: const Text('TENTAR NOVAMENTE'),
                        ),
                      ],
                    ),
                  ),
                )
              : pedidos.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shopping_bag_outlined,
                              size: 75,
                              color: Colors.grey,
                            ),
                            SizedBox(height: 16),
                            Text(
                              'Você ainda não possui pedidos.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Seus pedidos aparecerão aqui quando você realizar uma compra.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: carregarPedidos,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: pedidos.length,
                        itemBuilder: (context, index) {
                          final pedido = pedidos[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 16),
                            elevation: 3,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    'Pedido #${pedido['order_number'] ?? ''}',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    formatarData(pedido['created_at']),
                                    style: const TextStyle(
                                      color: Colors.grey,
                                    ),
                                  ),
                                  const Divider(height: 24),
                                  Text(
                                    'Valor total: ${formatarValor(pedido['total'])}',
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Recebimento: ${nomeEntrega(pedido['fulfillment']?.toString())}',
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Pedido: ${nomeStatus(pedido['status']?.toString())}',
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Pagamento: ${nomePagamento(pedido['payment_status']?.toString())}',
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  bool carregando = true;
  String? erro;
  List<Map<String, dynamic>> pedidos = [];
  String? pedidoConfirmandoId;
  String filtroStatus = 'todos';
  String buscaPedido = '';
  String abaPedidos = 'ativos';
  List<Map<String, dynamic>> get pedidosFiltrados {
    final termo = buscaPedido.trim().toLowerCase();

    return pedidos.where((pedido) {
      final status = pedido['status']?.toString() ?? '';
      final correspondeAba = abaPedidos == 'ativos'
          ? status != 'concluido' && status != 'cancelado'
          : status == 'concluido' || status == 'cancelado';
      final nome =
          pedido['customer']?['full_name']?.toString().toLowerCase() ?? '';
      final numero = pedido['order_number']?.toString().toLowerCase() ?? '';

      final correspondeBusca =
          termo.isEmpty || nome.contains(termo) || numero.contains(termo);

      bool correspondeStatus;

      if (filtroStatus == 'todos') {
        correspondeStatus = true;
      } else if (filtroStatus == 'prontos') {
        correspondeStatus =
            status == 'pronto_para_retirada' || status == 'saiu_para_entrega';
      } else {
        correspondeStatus = status == filtroStatus;
      }

      return correspondeAba && correspondeBusca && correspondeStatus;
    }).toList();
  }

  int contarPedidos(String filtro) {
    if (filtro == 'todos') return pedidos.length;

    if (filtro == 'prontos') {
      return pedidos.where((pedido) {
        final status = pedido['status']?.toString() ?? '';
        return status == 'pronto_para_retirada' ||
            status == 'saiu_para_entrega';
      }).length;
    }

    return pedidos.where((pedido) {
      return pedido['status']?.toString() == filtro;
    }).length;
  }

  @override
  void initState() {
    super.initState();
    carregarPedidos();
  }

  Future<void> carregarPedidos() async {
    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      final resposta = await supabase
          .from('orders')
          .select(
            'id, order_number, customer_id, status, fulfillment, total, '
            'payment_status, payment_method, created_at, '
            'customer:profiles(full_name, phone), '
            'address:customer_addresses(recipient_name, phone, postal_code, street, number, complement, neighborhood, city, state, reference), '
            'items:order_items(id, item_description, quantity, unit_price, line_total)',
          )
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        pedidos = List<Map<String, dynamic>>.from(resposta);
        carregando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        erro = 'Não foi possível carregar os pedidos: $e';
        carregando = false;
      });
    }
  }

  String formatarValor(dynamic valor) {
    final numero = num.tryParse(valor.toString()) ?? 0;
    return 'R\$ ${numero.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  Future<void> confirmarPedido(String pedidoId) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar pedido'),
        content: const Text(
          'Deseja confirmar este pedido? O estoque será verificado '
          'e atualizado automaticamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('CONFIRMAR'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) return;

    setState(() {
      pedidoConfirmandoId = pedidoId;
    });

    try {
      await supabase.rpc(
        'confirm_order_with_stock',
        params: {
          'p_order_id': pedidoId,
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pedido confirmado e estoque atualizado!'),
          backgroundColor: Colors.green,
        ),
      );

      await carregarPedidos();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível confirmar: ${mensagemErroMavica(e)}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          pedidoConfirmandoId = null;
        });
      }
    }
  }

  Future<void> cancelarPedido(String pedidoId) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar pedido'),
        content: const Text(
          'Deseja realmente cancelar este pedido? '
          'Se o estoque já foi descontado, os produtos '
          'serão devolvidos automaticamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('VOLTAR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('CONFIRMAR CANCELAMENTO'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) return;

    setState(() {
      pedidoConfirmandoId = pedidoId;
    });

    try {
      final resposta = await supabase.rpc(
        'cancel_order_with_stock',
        params: {
          'p_order_id': pedidoId,
        },
      );

      if (!mounted) return;

      final estoqueDevolvido =
          resposta is Map && resposta['stock_restored'] == true;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            estoqueDevolvido
                ? 'Pedido cancelado! Estoque devolvido.'
                : 'Pedido cancelado! Estoque não precisou ser alterado.',
          ),
          backgroundColor: Colors.green,
        ),
      );

      await carregarPedidos();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Não foi possível cancelar o pedido: ${mensagemErroMavica(e)}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          pedidoConfirmandoId = null;
        });
      }
    }
  }

  Future<void> atualizarStatusPedido(
    String pedidoId,
    String novoStatus,
  ) async {
    setState(() {
      pedidoConfirmandoId = pedidoId;
    });

    try {
      await supabase
          .from('orders')
          .update({'status': novoStatus}).eq('id', pedidoId);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Status do pedido atualizado com sucesso!'),
          backgroundColor: Colors.green,
        ),
      );

      await carregarPedidos();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Não foi possível atualizar o status: ${mensagemErroMavica(e)}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          pedidoConfirmandoId = null;
        });
      }
    }
  }

  String nomeStatus(String? status) {
    const nomes = {
      'aguardando_confirmacao': 'Aguardando confirmação',
      'confirmado': 'Confirmado',
      'em_preparacao': 'Em preparação',
      'pronto_para_retirada': 'Pronto para retirada',
      'saiu_para_entrega': 'Saiu para entrega',
      'concluido': 'Concluído',
      'cancelado': 'Cancelado',
    };

    return nomes[status] ?? status ?? 'Não informado';
  }

  String nomePagamento(String? pagamento) {
    const nomes = {
      'pix': 'Pix',
      'dinheiro': 'Dinheiro',
      'debito': 'Cartão de débito',
      'credito': 'Cartão de crédito',
    };

    return nomes[pagamento] ?? pagamento ?? 'Não informado';
  }

  String nomeRecebimento(String? recebimento) {
    const nomes = {
      'entrega': 'Entrega',
      'retirada': 'Retirada',
    };

    return nomes[recebimento] ?? recebimento ?? 'Não informado';
  }

  Widget construirFiltros() {
    Widget criarFiltro(String titulo, String valor) {
      return ChoiceChip(
        label: Text('$titulo (${contarPedidos(valor)})'),
        selected: filtroStatus == valor,
        onSelected: (selecionado) {
          setState(() {
            filtroStatus = valor;
          });
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            decoration: InputDecoration(
              hintText: 'Buscar por número ou nome do cliente',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onChanged: (valor) {
              setState(() {
                buscaPedido = valor;
              });
            },
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                criarFiltro('Todos', 'todos'),
                const SizedBox(width: 8),
                criarFiltro('Aguardando', 'aguardando_confirmacao'),
                const SizedBox(width: 8),
                criarFiltro('Confirmados', 'confirmado'),
                const SizedBox(width: 8),
                criarFiltro('Em preparação', 'em_preparacao'),
                const SizedBox(width: 8),
                criarFiltro('Prontos / em entrega', 'prontos'),
                const SizedBox(width: 8),
                criarFiltro('Concluídos', 'concluido'),
                const SizedBox(width: 8),
                criarFiltro('Cancelados', 'cancelado'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget construirResumoPedidos() {
    Widget indicador(
      String titulo,
      String filtro,
      IconData icone,
      Color cor,
    ) {
      return SizedBox(
        width: 175,
        child: Card(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icone, color: cor, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${contarPedidos(filtro)}',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            indicador(
              'Aguardando',
              'aguardando_confirmacao',
              Icons.pending_actions,
              Colors.orange,
            ),
            indicador(
              'Em preparação',
              'em_preparacao',
              Icons.inventory,
              Colors.blue,
            ),
            indicador(
              'Prontos / entrega',
              'prontos',
              Icons.local_shipping,
              Colors.green,
            ),
            indicador(
              'Concluídos',
              'concluido',
              Icons.check_circle,
              Colors.teal,
            ),
          ],
        ),
      ),
    );
  }

  Widget construirAbasPedidos() {
    final totalAtivos = pedidos.where((pedido) {
      final status = pedido['status']?.toString() ?? '';
      return status != 'concluido' && status != 'cancelado';
    }).length;

    final totalHistorico = pedidos.where((pedido) {
      final status = pedido['status']?.toString() ?? '';
      return status == 'concluido' || status == 'cancelado';
    }).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Wrap(
        spacing: 10,
        children: [
          ChoiceChip(
            label: Text('Ativos ($totalAtivos)'),
            selected: abaPedidos == 'ativos',
            onSelected: (selecionado) {
              setState(() {
                abaPedidos = 'ativos';
                filtroStatus = 'todos';
                buscaPedido = '';
              });
            },
          ),
          ChoiceChip(
            label: Text('Histórico ($totalHistorico)'),
            selected: abaPedidos == 'historico',
            onSelected: (selecionado) {
              setState(() {
                abaPedidos = 'historico';
                filtroStatus = 'todos';
                buscaPedido = '';
              });
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Painel administrativo'),
        backgroundColor: const Color(0xFF333333),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ReportsPage(),
                ),
              );
            },
            icon: const Icon(Icons.bar_chart),
            tooltip: 'Relatórios',
          ),
          IconButton(
            onPressed: carregarPedidos,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar pedidos',
          ),
        ],
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      erro!,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : pedidos.isEmpty
                  ? const Center(
                      child: Text('Nenhum pedido encontrado.'),
                    )
                  : RefreshIndicator(
                      onRefresh: carregarPedidos,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: pedidosFiltrados.isEmpty
                            ? 2
                            : pedidosFiltrados.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Column(
                              children: [
                                construirAbasPedidos(),
                                construirResumoPedidos(),
                                construirFiltros(),
                              ],
                            );
                          }

                          if (pedidosFiltrados.isEmpty) {
                            return Padding(
                              padding: EdgeInsets.all(30),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.search_off,
                                    size: 55,
                                    color: Colors.grey,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'Nenhum pedido encontrado',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'Tente pesquisar por outro nome ou número de pedido.',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            );
                          }

                          final pedido = pedidosFiltrados[index - 1];

                          return Card(
                            margin: const EdgeInsets.only(bottom: 14),
                            child: ExpansionTile(
                              title: Text(
                                'Pedido #${pedido['order_number'] ?? ''}',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                'Total: ${formatarValor(pedido['total'])}',
                              ),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Cliente: ${pedido['customer']?['full_name'] ?? 'Não informado'}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),

                                      Text(
                                        'Telefone: ${pedido['customer']?['phone'] ?? 'Não informado'}',
                                      ),
                                      Text(
                                        'Pagamento: ${nomePagamento(pedido['payment_method']?.toString())}',
                                      ),

                                      Text(
                                        'Recebimento: ${nomeRecebimento(pedido['fulfillment']?.toString())}',
                                      ),
                                      if (pedido['fulfillment'] ==
                                          'entrega') ...[
                                        const SizedBox(height: 10),
                                        const Text(
                                          'ENDEREÇO DE ENTREGA:',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold),
                                        ),
                                        Text(
                                          'Destinatário: ${pedido['address']?['recipient_name'] ?? 'Não informado'}',
                                        ),
                                        Text(
                                          'Rua: ${pedido['address']?['street'] ?? ''}, '
                                          '${pedido['address']?['number'] ?? ''}',
                                        ),
                                        Text(
                                          'Bairro: ${pedido['address']?['neighborhood'] ?? ''}',
                                        ),
                                        Text(
                                          'Cidade: ${pedido['address']?['city'] ?? ''} - '
                                          '${pedido['address']?['state'] ?? ''}',
                                        ),
                                        Text(
                                          'CEP: ${pedido['address']?['postal_code'] ?? ''}',
                                        ),
                                        if ((pedido['address']?['complement'] ??
                                                '')
                                            .toString()
                                            .isNotEmpty)
                                          Text(
                                              'Complemento: ${pedido['address']?['complement']}'),
                                        if ((pedido['address']?['reference'] ??
                                                '')
                                            .toString()
                                            .isNotEmpty)
                                          Text(
                                              'Referência: ${pedido['address']?['reference']}'),
                                      ],

                                      const SizedBox(height: 10),

                                      const SizedBox(height: 10),

                                      const Text(
                                        'ITENS DO PEDIDO:',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),

                                      ...((pedido['items'] as List<dynamic>?) ??
                                              [])
                                          .map((item) {
                                        final quantidade =
                                            item['quantity'] ?? 0;
                                        final descricao =
                                            item['item_description'] ?? 'Item';
                                        final totalItem =
                                            item['line_total'] ?? 0;

                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(top: 6),
                                          child: Text(
                                            '$quantidade x $descricao — ${formatarValor(totalItem)}',
                                          ),
                                        );
                                      }),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Status: ${nomeStatus(pedido['status']?.toString())}',
                                      ),
                                      const SizedBox(height: 12),
                                      if (pedido['status'] ==
                                          'aguardando_confirmacao')
                                        SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton.icon(
                                            onPressed: pedidoConfirmandoId !=
                                                    null
                                                ? null
                                                : () => confirmarPedido(
                                                    pedido['id'].toString()),
                                            icon:
                                                const Icon(Icons.check_circle),
                                            label:
                                                const Text('CONFIRMAR PEDIDO'),
                                          ),
                                        ),

// AVANCAR STATUS DO PEDIDO

                                      if (pedido['status'] == 'confirmado')
                                        SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton.icon(
                                            onPressed: pedidoConfirmandoId !=
                                                    null
                                                ? null
                                                : () => atualizarStatusPedido(
                                                      pedido['id'].toString(),
                                                      'em_preparacao',
                                                    ),
                                            icon: const Icon(Icons.inventory),
                                            label: const Text(
                                                'INICIAR PREPARAÇÃO'),
                                          ),
                                        ),

                                      if (pedido['status'] == 'em_preparacao')
                                        SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton.icon(
                                            onPressed: pedidoConfirmandoId !=
                                                    null
                                                ? null
                                                : () => atualizarStatusPedido(
                                                      pedido['id'].toString(),
                                                      pedido['fulfillment'] ==
                                                              'retirada'
                                                          ? 'pronto_para_retirada'
                                                          : 'saiu_para_entrega',
                                                    ),
                                            icon: const Icon(
                                                Icons.local_shipping),
                                            label: Text(
                                              pedido['fulfillment'] ==
                                                      'retirada'
                                                  ? 'PRONTO PARA RETIRADA'
                                                  : 'SAIU PARA ENTREGA',
                                            ),
                                          ),
                                        ),

                                      if (pedido['status'] ==
                                              'pronto_para_retirada' ||
                                          pedido['status'] ==
                                              'saiu_para_entrega')
                                        SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton.icon(
                                            onPressed: pedidoConfirmandoId !=
                                                    null
                                                ? null
                                                : () => atualizarStatusPedido(
                                                      pedido['id'].toString(),
                                                      'concluido',
                                                    ),
                                            icon:
                                                const Icon(Icons.check_circle),
                                            label:
                                                const Text('CONCLUIR PEDIDO'),
                                          ),
                                        ),
                                      if (pedido['status'] != 'cancelado' &&
                                          pedido['status'] != 'concluido')
                                        SizedBox(
                                          width: double.infinity,
                                          child: OutlinedButton.icon(
                                            onPressed: pedidoConfirmandoId !=
                                                    null
                                                ? null
                                                : () => cancelarPedido(
                                                      pedido['id'].toString(),
                                                    ),
                                            icon: const Icon(Icons.cancel),
                                            label:
                                                const Text('CANCELAR PEDIDO'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.red,
                                              side: const BorderSide(
                                                  color: Colors.red),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

// =====================================================
// TELA DE CONFIGURACOES - MAVICA ALIMENTOS
// =====================================================

// =====================================================
// TELA DE RELATORIOS - MAVICA ALIMENTOS
// =====================================================

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  bool carregando = true;
  String? erro;
  List<Map<String, dynamic>> pedidos = [];
  String periodoSelecionado = 'mes';
  DateTime? dataInicialSelecionada;
  DateTime? dataFinalSelecionada;
  List<Map<String, dynamic>> get pedidosDoPeriodo {
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);

    DateTime inicio;
    DateTime fim;

    switch (periodoSelecionado) {
      case 'hoje':
        inicio = hoje;
        fim = hoje;
        break;

      case '7dias':
        inicio = hoje.subtract(const Duration(days: 6));
        fim = hoje;
        break;

      case 'personalizado':
        if (dataInicialSelecionada == null || dataFinalSelecionada == null) {
          return [];
        }

        inicio = DateTime(
          dataInicialSelecionada!.year,
          dataInicialSelecionada!.month,
          dataInicialSelecionada!.day,
        );

        fim = DateTime(
          dataFinalSelecionada!.year,
          dataFinalSelecionada!.month,
          dataFinalSelecionada!.day,
        );
        break;

      default:
        inicio = DateTime(agora.year, agora.month, 1);
        fim = hoje;
    }

    return pedidos.where((pedido) {
      final dataTexto = pedido['created_at']?.toString();

      if (dataTexto == null) return false;

      final dataPedido = DateTime.tryParse(dataTexto)?.toLocal();

      if (dataPedido == null) return false;

      final diaPedido = DateTime(
        dataPedido.year,
        dataPedido.month,
        dataPedido.day,
      );

      return !diaPedido.isBefore(inicio) && !diaPedido.isAfter(fim);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    carregarRelatorios();
  }

  Future<void> carregarRelatorios() async {
    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      final resposta = await supabase
          .from('orders')
          .select(
            'id, order_number, status, total, payment_status, '
            'created_at, '
            'items:order_items(quantity, line_total, item_description)',
          )
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        pedidos = List<Map<String, dynamic>>.from(resposta);
        carregando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        erro = 'Não foi possível carregar os relatórios: $e';
        carregando = false;
      });
    }
  }

  double valorNumerico(dynamic valor) {
    if (valor == null) return 0;
    return double.tryParse(valor.toString()) ?? 0;
  }

  String formatarValor(double valor) {
    final partes = valor.toStringAsFixed(2).split('.');
    final inteiro = partes[0];
    final buffer = StringBuffer();

    for (int i = 0; i < inteiro.length; i++) {
      if (i > 0 && (inteiro.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(inteiro[i]);
    }

    return 'R\$ ${buffer.toString()},${partes[1]}';
  }

  List<Map<String, dynamic>> get pedidosPagos {
    return pedidosDoPeriodo.where((pedido) {
      return pedido['payment_status'] == 'pago' &&
          pedido['status'] != 'cancelado';
    }).toList();
  }

  double get faturamentoRecebido {
    return pedidosPagos.fold<double>(
      0,
      (total, pedido) => total + valorNumerico(pedido['total']),
    );
  }

  double get pagamentosPendentes {
    return pedidosDoPeriodo.where((pedido) {
      return pedido['payment_status'] == 'pendente' &&
          pedido['status'] != 'cancelado';
    }).fold<double>(
      0,
      (total, pedido) => total + valorNumerico(pedido['total']),
    );
  }

  int get quantidadeConcluidos {
    return pedidosDoPeriodo.where((pedido) {
      return pedido['status'] == 'concluido';
    }).length;
  }

  int get quantidadeCancelados {
    return pedidos.where((pedido) {
      return pedido['status'] == 'cancelado';
    }).length;
  }

  double get ticketMedio {
    if (pedidosPagos.isEmpty) return 0;
    return faturamentoRecebido / pedidosPagos.length;
  }

  Widget construirIndicador(
    String titulo,
    String valor,
    IconData icone,
    Color cor,
  ) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icone, color: cor, size: 30),
            const SizedBox(height: 12),
            Text(
              titulo,
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              valor,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget construirFiltrosPeriodo() {
    String mostrarData(DateTime? data, String padrao) {
      if (data == null) return padrao;

      return '${data.day.toString().padLeft(2, '0')}/'
          '${data.month.toString().padLeft(2, '0')}/'
          '${data.year}';
    }

    Future<void> selecionarData(bool inicial) async {
      final hoje = DateTime.now();

      final data = await showDatePicker(
        context: context,
        initialDate: inicial
            ? (dataInicialSelecionada ?? hoje)
            : (dataFinalSelecionada ?? hoje),
        firstDate: DateTime(2020),
        lastDate: hoje,
      );

      if (data == null) return;

      setState(() {
        periodoSelecionado = 'personalizado';

        if (inicial) {
          dataInicialSelecionada = data;

          if (dataFinalSelecionada != null &&
              dataFinalSelecionada!.isBefore(data)) {
            dataFinalSelecionada = null;
          }
        } else {
          dataFinalSelecionada = data;

          if (dataInicialSelecionada != null &&
              dataInicialSelecionada!.isAfter(data)) {
            dataInicialSelecionada = null;
          }
        }
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Filtrar por período',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Hoje'),
              selected: periodoSelecionado == 'hoje',
              onSelected: (_) {
                setState(() {
                  periodoSelecionado = 'hoje';
                });
              },
            ),
            ChoiceChip(
              label: const Text('Últimos 7 dias'),
              selected: periodoSelecionado == '7dias',
              onSelected: (_) {
                setState(() {
                  periodoSelecionado = '7dias';
                });
              },
            ),
            ChoiceChip(
              label: const Text('Mês atual'),
              selected: periodoSelecionado == 'mes',
              onSelected: (_) {
                setState(() {
                  periodoSelecionado = 'mes';
                });
              },
            ),
            ChoiceChip(
              label: const Text('Personalizado'),
              selected: periodoSelecionado == 'personalizado',
              onSelected: (_) {
                setState(() {
                  periodoSelecionado = 'personalizado';
                });
              },
            ),
          ],
        ),
        if (periodoSelecionado == 'personalizado') ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => selecionarData(true),
                  icon: const Icon(Icons.calendar_today),
                  label: Text(
                    mostrarData(
                      dataInicialSelecionada,
                      'Data inicial',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => selecionarData(false),
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    mostrarData(
                      dataFinalSelecionada,
                      'Data final',
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (dataInicialSelecionada == null || dataFinalSelecionada == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Selecione a data inicial e a data final.',
                style: TextStyle(color: Colors.deepOrange),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatórios'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: carregarRelatorios,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar relatórios',
          ),
        ],
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      erro!,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: carregarRelatorios,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Visão geral das vendas',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      construirFiltrosPeriodo(),
                      const SizedBox(height: 16),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: 1.35,
                        children: [
                          construirIndicador(
                            'Faturamento recebido',
                            formatarValor(faturamentoRecebido),
                            Icons.account_balance_wallet,
                            Colors.green,
                          ),
                          construirIndicador(
                            'Pedidos cadastrados',
                            pedidosDoPeriodo.length.toString(),
                            Icons.shopping_bag,
                            Colors.blue,
                          ),
                          construirIndicador(
                            'Ticket médio',
                            formatarValor(ticketMedio),
                            Icons.trending_up,
                            Colors.orange,
                          ),
                          construirIndicador(
                            'Pagamentos pendentes',
                            formatarValor(pagamentosPendentes),
                            Icons.schedule,
                            Colors.deepOrange,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Situação dos pedidos',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Card(
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                              ),
                              title: const Text('Pedidos concluídos'),
                              trailing: Text(
                                quantidadeConcluidos.toString(),
                              ),
                            ),
                            const Divider(height: 1),
                            ListTile(
                              leading: const Icon(
                                Icons.cancel,
                                color: Colors.red,
                              ),
                              title: const Text('Pedidos cancelados'),
                              trailing: Text(
                                quantidadeCancelados.toString(),
                              ),
                            ),
                            const Divider(height: 1),
                            ListTile(
                              leading: const Icon(
                                Icons.payments,
                                color: Colors.green,
                              ),
                              title: const Text('Pedidos pagos'),
                              trailing: Text(
                                pedidosPagos.length.toString(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Últimos pedidos',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (pedidosDoPeriodo.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Text(
                              'Nenhum pedido encontrado.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else
                        ...pedidosDoPeriodo.take(10).map((pedido) {
                          return Card(
                            child: ListTile(
                              title: Text(
                                'Pedido #${pedido['order_number']}',
                              ),
                              subtitle: Text(
                                'Status: ${pedido['status']}',
                              ),
                              trailing: Text(
                                formatarValor(
                                  valorNumerico(pedido['total']),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> abrirPagina(
    BuildContext context,
    Widget pagina,
  ) async {
    if (supabase.auth.currentUser == null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
    }

    if (!context.mounted) return;

    if (supabase.auth.currentUser != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => pagina),
      );
    }
  }

  Future<void> sairDaConta(BuildContext context) async {
    if (supabase.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Você já está desconectado.')),
      );
      return;
    }

    try {
      await supabase.auth.signOut();

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Você saiu da sua conta.')),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível sair da conta: $e')),
      );
    }
  }

  Widget itemConfiguracao({
    required BuildContext context,
    required IconData icone,
    required String titulo,
    required String descricao,
    required VoidCallback aoTocar,
  }) {
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.all(14),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFFFF3CD),
          child: Icon(icone, color: const Color(0xFFC62828)),
        ),
        title: Text(
          titulo,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(descricao),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: aoTocar,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Minha área',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Gerencie sua conta e suas compras na MAVICA.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 20),
            itemConfiguracao(
              context: context,
              icone: Icons.person_outline,
              titulo: 'Minha conta',
              descricao: 'Consulte e edite seus dados pessoais.',
              aoTocar: () => abrirPagina(
                context,
                const AccountPage(),
              ),
            ),
            itemConfiguracao(
              context: context,
              icone: Icons.location_on_outlined,
              titulo: 'Meu endereço',
              descricao: 'Consulte ou atualize seu endereço de entrega.',
              aoTocar: () => abrirPagina(
                context,
                const AddressPage(),
              ),
            ),
            itemConfiguracao(
              context: context,
              icone: Icons.shopping_bag_outlined,
              titulo: 'Meus pedidos',
              descricao: 'Acompanhe seus pedidos e compras.',
              aoTocar: () => abrirPagina(
                context,
                const OrdersPage(),
              ),
            ),
            itemConfiguracao(
              context: context,
              icone: Icons.card_giftcard_outlined,
              titulo: 'Benefícios MAVICA',
              descricao: 'Vantagens especiais para nossos clientes.',
              aoTocar: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const BenefitsPage(),
                  ),
                );
              },
            ),
            itemConfiguracao(
              context: context,
              icone: Icons.logout,
              titulo: 'Sair da conta',
              descricao: 'Encerre seu acesso à sua conta.',
              aoTocar: () => sairDaConta(context),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// BENEFICIOS MAVICA
// =====================================================

class BenefitsPage extends StatelessWidget {
  const BenefitsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final beneficios = [
      'Cupons de desconto',
      'Descontos em compras',
      'Promoções exclusivas',
      'Programa de fidelidade e pontos',
      'Vantagens para clientes frequentes',
      'Ofertas especiais em datas comemorativas',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Benefícios MAVICA'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.card_giftcard,
              size: 65,
              color: Color(0xFFC62828),
            ),
            const SizedBox(height: 16),
            const Text(
              'Em breve: vantagens especiais para nossos clientes!',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Estamos preparando benefícios para tornar suas compras ainda melhores.',
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 22),
            const Text(
              'O que estamos preparando:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...beneficios.map(
              (beneficio) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.star_outline,
                      color: Color(0xFFC62828),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(beneficio)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// MEU ENDERECO - MAVICA ALIMENTOS
// =====================================================

class AddressPage extends StatefulWidget {
  const AddressPage({super.key});

  @override
  State<AddressPage> createState() => _AddressPageState();
}

class _AddressPageState extends State<AddressPage> {
  final nomeController = TextEditingController();
  final telefoneController = TextEditingController();
  final cepController = TextEditingController();
  final ruaController = TextEditingController();
  final numeroController = TextEditingController();
  final complementoController = TextEditingController();
  final bairroController = TextEditingController();
  final referenciaController = TextEditingController();

  bool carregando = true;
  bool salvando = false;
  Map<String, dynamic>? endereco;

  @override
  void initState() {
    super.initState();
    carregarEndereco();
  }

  @override
  void dispose() {
    nomeController.dispose();
    telefoneController.dispose();
    cepController.dispose();
    ruaController.dispose();
    numeroController.dispose();
    complementoController.dispose();
    bairroController.dispose();
    referenciaController.dispose();
    super.dispose();
  }

  Future<void> carregarEndereco() async {
    try {
      final usuario = supabase.auth.currentUser;

      if (usuario == null) {
        throw Exception('Entre na sua conta para continuar.');
      }

      final dados = await supabase
          .from('customer_addresses')
          .select()
          .eq('customer_id', usuario.id)
          .maybeSingle();

      if (!mounted) return;

      if (dados != null) {
        endereco = dados;
        nomeController.text = dados['recipient_name'] ?? '';
        telefoneController.text = dados['phone'] ?? '';
        cepController.text = dados['postal_code'] ?? '';
        ruaController.text = dados['street'] ?? '';
        numeroController.text = dados['number'] ?? '';
        complementoController.text = dados['complement'] ?? '';
        bairroController.text = dados['neighborhood'] ?? '';
        referenciaController.text = dados['reference'] ?? '';
      }

      setState(() => carregando = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => carregando = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao carregar endereço: $e')),
      );
    }
  }

  Future<void> salvarEndereco() async {
    if (nomeController.text.trim().isEmpty ||
        ruaController.text.trim().isEmpty ||
        numeroController.text.trim().isEmpty ||
        bairroController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Preencha nome, rua, número e bairro.'),
        ),
      );
      return;
    }

    setState(() => salvando = true);

    try {
      final usuario = supabase.auth.currentUser;

      if (usuario == null) {
        throw Exception('Você precisa entrar na sua conta.');
      }

      final dadosEndereco = {
        'customer_id': usuario.id,
        'recipient_name': nomeController.text.trim(),
        'phone': telefoneController.text.trim(),
        'postal_code': cepController.text.trim(),
        'street': ruaController.text.trim(),
        'number': numeroController.text.trim(),
        'complement': complementoController.text.trim(),
        'neighborhood': bairroController.text.trim(),
        'city': 'Londrina',
        'state': 'PR',
        'reference': referenciaController.text.trim(),
      };

      if (endereco != null) {
        await supabase
            .from('customer_addresses')
            .update(dadosEndereco)
            .eq('id', endereco!['id'])
            .eq('customer_id', usuario.id);
      } else {
        await supabase.from('customer_addresses').insert(dadosEndereco);
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Endereço salvo com sucesso!'),
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao salvar endereço: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => salvando = false);
      }
    }
  }

  Widget campo(String titulo, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: titulo,
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meu endereço'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  const Text(
                    'Mantenha seu endereço atualizado para receber seus pedidos.',
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  campo('Nome do destinatário', nomeController),
                  campo('Telefone', telefoneController),
                  campo('CEP', cepController),
                  campo('Rua', ruaController),
                  campo('Número', numeroController),
                  campo('Complemento', complementoController),
                  campo('Bairro', bairroController),
                  campo('Ponto de referência', referenciaController),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: salvando ? null : salvarEndereco,
                      icon: const Icon(Icons.save),
                      label: Text(
                        salvando ? 'SALVANDO...' : 'SALVAR ENDEREÇO',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFC62828),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.all(16),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class GrupoMavicaPage extends StatelessWidget {
  const GrupoMavicaPage({super.key});

  Widget secao(String titulo, String descricao, IconData icone) {
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icone, color: const Color(0xFFC62828), size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    descricao,
                    style: const TextStyle(fontSize: 15, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grupo Mavica'),
        backgroundColor: const Color(0xFFC62828),
        foregroundColor: Colors.white,
      ),
      backgroundColor: const Color(0xFFFFFBF0),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Icon(
              Icons.groups,
              size: 75,
              color: Color(0xFFC62828),
            ),
            const SizedBox(height: 12),
            const Text(
              'GRUPO MAVICA',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.bold,
                color: Color(0xFFC62828),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Economia e qualidade para sua família.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 25),
            secao(
              'Quem somos',
              'A MAVICA ALIMENTOS é um negócio dedicado à comercialização de cestas básicas e alimentos, buscando oferecer qualidade, economia e atendimento próximo aos clientes.',
              Icons.storefront_outlined,
            ),
            secao(
              'Nossa missão',
              'Oferecer cestas básicas e alimentos com qualidade, preços justos, transparência e praticidade.',
              Icons.flag_outlined,
            ),
            secao(
              'Nossa visão',
              'Crescer de forma responsável e conquistar a confiança dos clientes por meio de um atendimento cada vez melhor.',
              Icons.visibility_outlined,
            ),
            secao(
              'Nossos valores',
              'Respeito, honestidade, transparência, compromisso, qualidade e valorização de cada cliente.',
              Icons.favorite_outline,
            ),
            secao(
              'Nosso compromisso',
              'Trabalhar para que cada família encontre economia, qualidade e confiança em suas compras.',
              Icons.handshake_outlined,
            ),
            const SizedBox(height: 12),
            const Text(
              'MAVICA ALIMENTOS',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFFC62828),
                fontSize: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
