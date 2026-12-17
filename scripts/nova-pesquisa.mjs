// Transforma um roteiro (roteiros/<slug>.json) numa migration que cria/atualiza a pesquisa
// no banco. Uso:  node scripts/nova-pesquisa.mjs roteiros/alg-lideranca-2026-t2-d1.json
//
// Por que passar por migration em vez de escrever direto no banco: a pesquisa que a turma
// respondeu fica versionada junto com o resto: dá pra ver depois exatamente que perguntas
// estavam no ar naquele dia.
//
// O SQL sai 100% ASCII de proposito -- o canal de aplicacao corrompe byte nao-ASCII no envio
// (ver supabase/migrations/20260817b). Todo acento viaja como escape \uXXXX dentro do JSON e
// o jsonb do Postgres decodifica de volta.

import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { basename, join } from 'node:path';

const arquivo = process.argv[2];
if (!arquivo) {
  console.error('uso: node scripts/nova-pesquisa.mjs roteiros/<arquivo>.json');
  process.exit(1);
}

const r = JSON.parse(readFileSync(arquivo, 'utf8'));
const erros = [];

// ---- validação: falhar aqui é muito mais barato que descobrir na sala ----
if (!/^[a-z0-9][a-z0-9-]{1,59}$/.test(r.evento || '')) {
  erros.push('evento: slug inválido (minúsculas, números e hífen, 2-60 chars)');
}
if (!r.titulo) erros.push('titulo: obrigatório');
// produto e tagline aparecem no cabeçalho da pesquisa e no cartaz; ausentes, as telas
// assumem O Algoritmo da Liderança (o padrão das pesquisas anteriores a 12/2026).
for (const [campo, max] of [['produto', 60], ['tagline', 80]]) {
  if (r[campo] === undefined || r[campo] === null) continue;
  if (typeof r[campo] !== 'string' || !r[campo].trim() || r[campo].length > max) {
    erros.push(`${campo}: texto de 1 a ${max} caracteres`);
  }
}
if (r.tagline && !r.produto) erros.push('tagline: só junto com produto');
if (r.dia && !/^\d{4}-\d{2}-\d{2}$/.test(r.dia)) erros.push('dia: use AAAA-MM-DD');
// identificada: o painel mostra cada respondente com nome e respostas, e o banco exige as
// perguntas ident_ antes de aceitar o resto. Só vale ligar em pesquisa NOVA: o banco recusa
// mudar isso depois da primeira resposta (migration 20261210b).
if (r.identificada !== undefined && typeof r.identificada !== 'boolean') {
  erros.push('identificada: true ou false');
}
// pagina: endereço próprio da pesquisa (ex.: /satisfacao-2026); /pesquisa e o cartaz levam até ela.
if (r.pagina !== undefined && !/^\/[a-z0-9-]{1,60}$/.test(r.pagina || '')) {
  erros.push('pagina: caminho como /minha-pesquisa (minúsculas, números e hífen)');
}
if (!Array.isArray(r.escalaRotulos) || r.escalaRotulos.length !== 5) {
  erros.push('escalaRotulos: precisa de exatamente 5 rótulos');
}
if (!Array.isArray(r.secoes) || !r.secoes.length) erros.push('secoes: vazio');

const ids = new Map();
let nNps = 0;
let nPrincipal = 0;
let nPerguntas = 0;
let nIdent = 0;
for (const s of r.secoes || []) {
  if (!s.id || !s.titulo) erros.push(`seção "${s.id || '?'}": precisa de id e titulo`);
  if (!Array.isArray(s.perguntas) || !s.perguntas.length) {
    erros.push(`seção "${s.id}": sem perguntas`);
    continue;
  }
  for (const q of s.perguntas) {
    nPerguntas++;
    if (!/^[a-z0-9_]{1,40}$/.test(q.id || '')) {
      erros.push(`pergunta "${q.id || '?'}": id inválido ([a-z0-9_], até 40)`);
    } else if (ids.has(q.id)) {
      erros.push(`pergunta "${q.id}": id repetido (também em "${ids.get(q.id)}")`);
    } else {
      ids.set(q.id, s.id);
    }
    if (!['escala', 'nps', 'texto', 'opcao', 'multipla'].includes(q.tipo)) {
      erros.push(`pergunta "${q.id}": tipo deve ser escala, nps, texto, opcao ou multipla`);
    }
    if (/^ident_/.test(q.id || '')) {
      nIdent++;
      if (q.tipo !== 'texto') erros.push(`pergunta "${q.id}": identificação (ident_) é sempre texto`);
    }
    if (q.tipo === 'multipla') {
      // Várias marcadas viajam como máscara de bits num smallint: 15 opções no máximo.
      if (!Array.isArray(q.opcoes) || q.opcoes.length < 2) {
        erros.push(`pergunta "${q.id}": multipla precisa de pelo menos 2 opcoes`);
      } else if (q.opcoes.length > 15) {
        erros.push(`pergunta "${q.id}": multipla aceita no máximo 15 opções`);
      } else if (new Set(q.opcoes).size !== q.opcoes.length) {
        erros.push(`pergunta "${q.id}": opções repetidas`);
      }
    } else if (q.tipo === 'opcao') {
      // O valor gravado é o ÍNDICE da opção. Duas opções iguais viram duas barras
      // indistinguíveis no painel, e uma lista curta demais não é escolha.
      if (!Array.isArray(q.opcoes) || q.opcoes.length < 2) {
        erros.push(`pergunta "${q.id}": opcao precisa de pelo menos 2 opcoes`);
      } else if (q.opcoes.length > 50) {
        erros.push(`pergunta "${q.id}": no máximo 50 opções`);
      } else if (new Set(q.opcoes).size !== q.opcoes.length) {
        erros.push(`pergunta "${q.id}": opções repetidas`);
      }
    } else if (q.opcoes) {
      erros.push(`pergunta "${q.id}": só pergunta opcao ou multipla pode ter "opcoes"`);
    }
    if (q.tipo === 'nps') nNps++;
    if (q.principal === true) {
      nPrincipal++;
      if (q.tipo !== 'nps') erros.push(`pergunta "${q.id}": só pergunta nps pode ser principal`);
    }
    if (!q.texto) erros.push(`pergunta "${q.id}": sem texto`);
    // Data viaja como texto AAAA-MM-DD; quem recusa data inválida é o banco (NPS12).
    if (q.formato !== undefined && !(q.formato === 'data' && q.tipo === 'texto')) {
      erros.push(`pergunta "${q.id}": "formato" só aceita "data", e só em pergunta texto`);
    }
  }
  validarAdicionavel(s);
}

// Seção adicionável (ex.: sócios): blocos opcionais que a pessoa abre com um botão. Cada
// bloco é um "grupo" numerado de perguntas de texto. Nunca é identificação: ident_ é
// obrigatório no banco, e um bloco opcional não pode travar o envio.
function validarAdicionavel(s) {
  const temGrupo = (s.perguntas || []).some((q) => q.grupo !== undefined);
  if (!s.adicionavel) {
    if (temGrupo) erros.push(`seção "${s.id}": "grupo" só existe em seção "adicionavel"`);
    return;
  }
  // Em pesquisa anônima todo texto vai para o mural de comentários sem dono: nome e
  // nascimento de terceiro não podem cair lá. Cadastro só em pesquisa identificada.
  if (r.identificada !== true) {
    erros.push(`seção "${s.id}": adicionavel só existe em pesquisa identificada`);
  }
  const a = s.adicionavel;
  if (typeof a !== 'object' || !a.item || !a.botao) {
    erros.push(`seção "${s.id}": adicionavel precisa de "item" e "botao"`);
  }
  const grupos = new Set();
  for (const q of s.perguntas || []) {
    if (!Number.isInteger(q.grupo) || q.grupo < 1) {
      erros.push(`pergunta "${q.id}": em seção adicionavel, "grupo" é inteiro a partir de 1`);
    } else {
      grupos.add(q.grupo);
    }
    if (q.tipo !== 'texto') erros.push(`pergunta "${q.id}": seção adicionavel só tem texto`);
    if (/^ident_/.test(q.id || '')) erros.push(`pergunta "${q.id}": ident_ não pode ser opcional`);
  }
  const ordenados = [...grupos].sort((x, y) => x - y);
  if (ordenados.some((g, i) => g !== i + 1)) {
    erros.push(`seção "${s.id}": grupos precisam ser 1, 2, 3... sem buraco`);
  }
}
if (nNps === 0) erros.push('nenhuma pergunta tipo "nps" — a pesquisa não teria eNPS');
// Mais de um 0-10 é legítimo (nota do módulo E recomendação do treinamento, por exemplo),
// mas só um deles é o eNPS do produto. Sem dizer qual, o painel escolheria pela ordem —
// e a ordem é acidente de diagramação, não decisão de medição.
if (nNps > 1 && nPrincipal !== 1) {
  erros.push(`${nNps} perguntas tipo "nps": marque exatamente uma com "principal": true ` +
    '(é ela que vira o eNPS; hoje ' + nPrincipal + ' marcada(s))');
}

if (r.identificada === true && nIdent === 0) {
  erros.push('identificada: o roteiro precisa de ao menos uma pergunta ident_ (nome, empresa)');
}

if (erros.length) {
  console.error('roteiro inválido:\n' + erros.map((e) => '  - ' + e).join('\n'));
  process.exit(1);
}

// ---- geração ----
// Escapa todo caractere fora do ASCII como \uXXXX. Feito caractere a caractere de
// proposito: uma classe de regex com escapes unicode ja chegou a virar caractere de
// controle literal neste arquivo -- funciona igual ate alguem normalizar os bytes, e
// ai o escape para de acontecer EM SILENCIO e o acento cru vai pro canal que corrompe.
// Assim o codigo-fonte deste gerador e 100% ASCII e nao tem como se auto-sabotar.
const BARRA = String.fromCharCode(92);   // a barra invertida, sem escrever barra no fonte
const paraAscii = (str) => {
  let out = '';
  for (const ch of String(str)) {
    const code = ch.codePointAt(0);
    out += code > 127 ? BARRA + 'u' + code.toString(16).padStart(4, '0') : ch;
  }
  return out;
};
const temNaoAscii = (str) => {
  for (const ch of String(str)) if (ch.codePointAt(0) > 127) return true;
  return false;
};


const roteiro = {
  produto: r.produto ? r.produto.trim() : null,
  tagline: r.tagline ? r.tagline.trim() : null,
  subtitulo: r.subtitulo || null,
  ...(r.identificada === true ? { identificada: true } : {}),
  ...(r.pagina ? { pagina: r.pagina } : {}),
  escalaRotulos: r.escalaRotulos,
  secoes: r.secoes,
};
const ascii = paraAscii(JSON.stringify(roteiro));
const txt = (v) => (v === null || v === undefined ? 'null' : "'" + String(v).replace(/'/g, "''") + "'");
const txtAscii = (v) => {
  if (v === null || v === undefined) return 'null';
  // metadados também podem ter acento (título "2ª turma"): entram via JSON escapado e
  // saem com ->>0, o mesmo truque do roteiro.
  const j = paraAscii(JSON.stringify(String(v)));
  return "(" + txt(j) + "::jsonb ->> 0)";
};

const hoje = new Date().toISOString().slice(0, 10).replace(/-/g, '');
// sufixo opcional (b, c...) para ordenar depois de uma migration de schema do mesmo dia
const sufixo = /^[a-z]$/.test(process.argv[3] || '') ? process.argv[3] : '';
const nome = `${hoje}${sufixo}_pesquisa_${r.evento.replace(/-/g, '_')}.sql`;
const destino = join('supabase', 'migrations', nome);

const sql = `-- Pesquisa: ${r.evento}
-- Gerada por scripts/nova-pesquisa.mjs a partir de ${basename(arquivo)}.
-- ARQUIVO 100% ASCII: acento viaja como escape \\uXXXX e o jsonb decodifica (ver 20260817b).
--
-- ${nPerguntas} perguntas em ${r.secoes.length} secoes.
-- Reaplicar este arquivo ATUALIZA a pesquisa (upsert) -- as respostas ja gravadas nao
-- sao tocadas. Mudar o texto de uma pergunta sem mudar o id reescreve o rotulo tambem
-- no historico do painel, que passa a exibir o texto novo para respostas antigas.

begin;

insert into public.nps_config (evento, titulo, periodo, dia, aberto, roteiro)
values (
  ${txt(r.evento)},
  ${txtAscii(r.titulo)},
  ${txtAscii(r.periodo)},
  ${r.dia ? `date '${r.dia}'` : 'null'},
  ${r.aberto === false ? 'false' : 'true'},
  ${txt(ascii)}::jsonb
)
on conflict (evento) do update set
  titulo  = excluded.titulo,
  periodo = excluded.periodo,
  dia     = excluded.dia,
  aberto  = excluded.aberto,
  roteiro = excluded.roteiro;

commit;
`;

if (temNaoAscii(sql)) {
  console.error('BUG: a migration gerada tem byte nao-ASCII — nao aplique.');
  process.exit(1);
}

mkdirSync(join('supabase', 'migrations'), { recursive: true });
writeFileSync(destino, sql, 'utf8');

console.log(`ok: ${r.evento} — ${nPerguntas} perguntas em ${r.secoes.length} seções`);
console.log(`migration: ${destino}`);
console.log('');
console.log('aplicar: cole o arquivo no SQL Editor do Supabase (projeto AG-Converge) e execute,');
console.log('         ou peça ao Claude pra aplicar.');
console.log('');
console.log(`depois:  cartaz em /qr?e=${r.evento}   ·   painel em /resultados`);
