// Roteiro da pesquisa — o wizard carrega daqui e nunca duplica a lista em página.
// ?e=<slug> escolhe a pesquisa; sem parâmetro o banco resolve a do dia (America/Sao_Paulo).

const nps = require('../lib/nps.js');

// Roteiro sem "produto" é do Algoritmo: todas as pesquisas anteriores a 12/2026 nasceram
// assim, antes de o hub atender outro produto. A frase de efeito só vale como padrão para ele.
const PRODUTO_PADRAO = 'O Algoritmo da Liderança';
const TAGLINE_PADRAO = 'Liderança não é dom. É algoritmo.';

module.exports = async function handler(req, res) {
  try {
    const d = await nps.rpc('nps_roteiro', { p_evento: nps.eventoDaQuery(req) });
    if (!d) {
      // nenhuma pesquisa aberta com roteiro: quem leu o QR merece saber disso, não um 500
      res.setHeader('Cache-Control', 'no-store');
      res.status(404).json({ error: 'Nenhuma pesquisa disponível no momento.' });
      return;
    }
    // Cache curto e por URL: o roteiro muda quando o dono publica a pesquisa do dia, e
    // 60s de atraso é aceitável; o Vary garante que ?e= diferente não reusa a mesma cópia.
    res.setHeader('Cache-Control', 's-maxage=60, stale-while-revalidate=300');
    const rot = d.roteiro || {};
    // O banco aceita qualquer jsonb: quem gravar sem o nova-pesquisa.mjs pode mandar outro tipo.
    const texto = (v) => (typeof v === 'string' && v.trim() ? v : null);
    const produto = texto(rot.produto);
    res.status(200).json({
      evento: d.evento,
      titulo: d.titulo,
      periodo: d.periodo,
      aberto: d.aberto,
      produto: produto || PRODUTO_PADRAO,
      tagline: texto(rot.tagline) || (produto ? null : TAGLINE_PADRAO),
      subtitulo: rot.subtitulo || null,
      // Pesquisa identificada (nome e empresa obrigatórios) e com endereço próprio: o wizard
      // genérico e o cartaz do QR levam até a página dela em vez de abri-la como anônima.
      identificada: rot.identificada === true,
      pagina: typeof rot.pagina === 'string' && /^\/[a-z0-9-]{1,60}$/.test(rot.pagina) ? rot.pagina : null,
      escalaRotulos: rot.escalaRotulos || [],
      secoes: rot.secoes || [],
    });
  } catch (err) {
    console.error('[nps-perguntas] falha:', String(err && err.message));
    res.setHeader('Cache-Control', 'no-store');
    res.status(502).json({ error: 'Não foi possível carregar a pesquisa agora.' });
  }
};
