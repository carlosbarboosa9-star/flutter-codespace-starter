
const botaoMenu = document.getElementById('menu-mobile');
const menu = document.getElementById('menu-principal');

function fecharMenu() {
  if (!botaoMenu || !menu) return;
  menu.classList.remove('aberto');
  botaoMenu.classList.remove('ativo');
  botaoMenu.setAttribute('aria-expanded', 'false');
  botaoMenu.setAttribute('aria-label', 'Abrir menu');
}

if (botaoMenu && menu) {
  botaoMenu.addEventListener('click', () => {
    const aberto = menu.classList.toggle('aberto');
    botaoMenu.classList.toggle('ativo', aberto);
    botaoMenu.setAttribute('aria-expanded', String(aberto));
    botaoMenu.setAttribute(
      'aria-label', aberto ? 'Fechar menu' : 'Abrir menu'
    );
  });

  menu.querySelectorAll('a').forEach(link => {
    link.addEventListener('click', fecharMenu);
  });

  document.addEventListener('click', evento => {
    if (!menu.contains(evento.target) &&
        !botaoMenu.contains(evento.target)) {
      fecharMenu();
    }
  });

  document.addEventListener('keydown', evento => {
    if (evento.key === 'Escape') {
      fecharMenu();
    }
  });

  window.matchMedia('(max-width: 1100px)')
    .addEventListener('change', fecharMenu);
}

const voltarTopo = document.getElementById('voltar-topo');
const movimentoReduzido = window.matchMedia(
  '(prefers-reduced-motion: reduce)'
);

if (voltarTopo) {
  const atualizarTopo = () => {
    voltarTopo.hidden = window.scrollY < 500;
  };

  window.addEventListener('scroll', atualizarTopo, {
    passive: true
  });

  atualizarTopo();

  voltarTopo.addEventListener('click', () => {
    window.scrollTo({
      top: 0,
      behavior: movimentoReduzido.matches ? 'instant' : 'smooth'
    });
  });
}

if ('IntersectionObserver' in window &&
    !movimentoReduzido.matches) {

  const observador = new IntersectionObserver(entradas => {
    entradas.forEach(entrada => {
      if (entrada.isIntersecting) {
        entrada.target.classList.add('visivel');
        observador.unobserve(entrada.target);
      }
    });
  }, { threshold: 0.08 });

  document.querySelectorAll(
    '.cestas article, .categorias-grid article, ' +
    '.campanhas-grid article, .campanha-principal, ' +
    '.como-funciona article, .app-demonstracao'
  ).forEach(elemento => {
    elemento.classList.add('revelar');
    observador.observe(elemento);
  });
}
