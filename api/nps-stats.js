// Estatísticas de UMA pesquisa pro painel interno (/resultados) — atrás de login.
// A sessão (cookie HttpOnly) é validada no banco a cada chamada; sem ela nem os
// agregados saem. O eNPS, médias e faixas são calculados AQUI, num lugar só.
//
// Método eNPS: promotores = 9-10, neutros = 7-8, detratores = 0-6.
// eNPS = %promotores − %detratores. Demais perguntas: escala 1-5, média e distribuição.
//
// Os rótulos (texto da pergunta, títulos de seção) vêm do roteiro da própria pesquisa,
// não de uma constante: cada dia da turma tem pautas diferentes, e o painel de uma
// pesquisa antiga precisa continuar mostrando os textos que ELA usou.

const nps = require('../lib/nps.js');

function resumo(rows, roteiro) {
  const perguntas = {};
  let sessoes = 0;
  let comentariosN = 0;
  for (const r of rows) {
    if (r.pergunta_id === '_sessoes') { sessoes = Number(r.n); continue; }
    if (r.pergunta_id === '_comentarios') { comentariosN = Number(r.n); continue; }
    const q = perguntas[r.pergunta_id] ||
      (perguntas[r.pergunta_id] = { tipo: r.tipo, n: 0, soma: 0, dist: {} });
    const valor = Number(r.valor);
    const n = Number(r.n);
    if (r.tipo === 'multipla') {
      // a linha é uma COMBINAÇÃO marcada (máscara de bits): cada bit ligado conta um voto
      // para aquela opção, e n conta quem respondeu — a soma das opções passa de 100%.
      for (let i = 0; i < 15; i++) {
        if (valor & (1 << i)) q.dist[i] = (q.dist[i] || 0) + n;
      }
      q.n += n;
      continue;
    }
    q.dist[valor] = (q.dist[valor] || 0) + n;
    q.n += n;
    q.soma += valor * n;
  }

  const secoes = (roteiro && roteiro.secoes) || [];
  const meta = {};
  const opcoes = {};
  let principal = null;
  for (const s of secoes) {
    for (const q of s.perguntas) {
      meta[q.id] = q.texto;
      if (Array.isArray(q.opcoes)) opcoes[q.id] = q.opcoes;
      if (q.principal === true && q.tipo === 'nps') principal = q.id;
    }
  }

  for (const id of Object.keys(perguntas)) {
    const q = perguntas[id];
    // Média só faz sentido onde o número tem ordem. Em 'opcao' o valor é o ÍNDICE do rótulo
    // escolhido: a média entre "cansado" e "exausto" não existe, e publicá-la convidaria a
    // ler como nota. Escolha única se lê por distribuição, nunca por média.
    q.media = q.tipo !== 'opcao' && q.tipo !== 'multipla' && q.n
      ? Math.round((q.soma / q.n) * 100) / 100 : null;
    delete q.soma;
    if (opcoes[id]) q.opcoes = opcoes[id];
    if (q.tipo === 'nps') {
      let det = 0, neu = 0, pro = 0;
      for (let v = 0; v <= 10; v++) {
        const n = q.dist[v] || 0;
        if (v <= 6) det += n; else if (v <= 8) neu += n; else pro += n;
      }
      q.detratores = det; q.neutros = neu; q.promotores = pro;
      q.enps = q.n ? Math.round(((pro - det) / q.n) * 100) : null;
    }
    q.texto = meta[id] || id;
  }

  // eNPS da pesquisa = a pergunta marcada como principal no roteiro. Uma pesquisa pode ter
  // mais de um 0-10 (nota do módulo E recomendação do treinamento): sem a marcação, o painel
  // elegeria pela ordem do roteiro, que é acidente de diagramação. Sem marcação nenhuma
  // (pesquisa com um 0-10 só), cai na única que existe.
  const idNps = (principal && perguntas[principal] ? principal : null) ||
    Object.keys(perguntas).find((id) => perguntas[id].tipo === 'nps');
  const geral = idNps ? perguntas[idNps] : null;

  return {
    sessoes,
    comentariosN,
    idNps: idNps || null,
    // rótulo de TODA pergunta, inclusive as de texto — o painel precisa saber de qual
    // pergunta aberta veio cada resposta quando o roteiro tem mais de uma
    rotulos: meta,
    opcoes,
    enps: geral && geral.enps !== undefined ? geral.enps : null,
    secoes: secoes.map((s) => ({
      id: s.id, titulo: s.titulo,
      perguntas: s.perguntas.map((q) => q.id),
    })),
    adicionaveis: adicionaveisDe(secoes),
    perguntas,
  };
}

// Seções adicionáveis (sócios): cadastro, não opinião. O painel mostra cada bloco como uma
// linha da ficha ("Fulano · 02/05/1980") e elas não contam como comentário.
function adicionaveisDe(secoes) {
  return secoes.filter((s) => s.adicionavel && typeof s.adicionavel === 'object').map((s) => {
    const grupos = [];
    for (const q of s.perguntas) {
      if (!Number.isInteger(q.grupo) || q.grupo < 1) continue;
      (grupos[q.grupo - 1] = grupos[q.grupo - 1] || []).push({ id: q.id, formato: q.formato || null });
    }
    return { id: s.id, titulo: s.titulo, item: String(s.adicionavel.item || ''), grupos: grupos.filter(Boolean) };
  });
}

// Pesquisa identificada: uma ficha por sessão (quem respondeu + tudo que respondeu).
// Só existe para roteiro com "identificada": true — a RPC recusa pesquisa anônima (NPS10),
// então nenhum bug aqui consegue religar comentário de evento a uma pessoa.
function respondentes(linhas) {
  const porSessao = new Map();
  for (const l of linhas || []) {
    let p = porSessao.get(l.sessao);
    if (!p) { p = { respostas: {}, criado: l.criado }; porSessao.set(l.sessao, p); }
    p.respostas[l.pergunta_id] = l.tipo === 'texto' ? l.texto : Number(l.valor);
    if (l.criado > p.criado) p.criado = l.criado;   // ISO: ordem de texto = ordem de tempo
  }
  return [...porSessao.values()]
    .map((p) => ({
      nome: p.respostas.ident_nome || null,
      empresa: p.respostas.ident_empresa || null,
      criado: p.criado,
      respostas: p.respostas,
    }))
    .sort((a, b) => (a.criado < b.criado ? 1 : a.criado > b.criado ? -1 : 0));
}

module.exports = async function handler(req, res) {
  const token = nps.tokenDoCookie(req);
  res.setHeader('Cache-Control', 'no-store'); // painel autenticado: nada em cache compartilhado
  if (!token) { res.status(401).json({ error: 'login' }); return; }

  const evento = nps.eventoDaQuery(req);
  if (!evento) { res.status(400).json({ error: 'Pesquisa não informada.' }); return; }

  try {
    const [rows, cfg] = await Promise.all([
      nps.rpc('nps_stats', { p_evento: evento, p_token: token }),
      nps.rpc('nps_roteiro', { p_evento: evento }),
    ]);
    if (!cfg) { res.status(404).json({ error: 'Pesquisa não encontrada.' }); return; }
    const identificada = !!(cfg.roteiro && cfg.roteiro.identificada === true);
    const corpo = resumo(rows, cfg.roteiro);
    corpo.evento = cfg.evento;
    corpo.titulo = cfg.titulo;
    corpo.periodo = cfg.periodo;
    corpo.aberto = cfg.aberto;
    corpo.identificada = identificada;
    const pagina = (cfg.roteiro || {}).pagina;
    corpo.pagina = typeof pagina === 'string' &&
      /^\/[a-z0-9-]{1,60}$/.test(pagina) ? pagina : null;
    if (identificada) {
      corpo.respondentes = respondentes(
        await nps.rpc('nps_respondentes', { p_evento: evento, p_token: token }));
      corpo.textos = [];
      // "comentários" aqui = quem escreveu em alguma pergunta aberta (não há 'comentario')
      const cadastro = new Set(corpo.adicionaveis
        .flatMap((a) => a.grupos.flatMap((g) => g.map((q) => q.id))));
      const abertas = Object.keys(corpo.rotulos).filter((id) => !/^ident_/.test(id) &&
        !cadastro.has(id) && corpo.perguntas[id] === undefined);
      corpo.comentariosN = corpo.respondentes
        .filter((p) => abertas.some((id) => typeof p.respostas[id] === 'string')).length;
    } else {
      corpo.textos = await nps.rpc('nps_textos', { p_evento: evento, p_token: token });
    }
    res.status(200).json(corpo);
  } catch (err) {
    const msg = String(err && err.message);
    if (err.code === 'NPS01' || /autorizado/.test(msg)) {
      res.status(401).json({ error: 'login' }); // sessão inválida/expirada -> volta pro login
      return;
    }
    console.error('[nps-stats] falha:', msg);
    res.status(502).json({ error: 'Não foi possível carregar as estatísticas agora.' });
  }
};
