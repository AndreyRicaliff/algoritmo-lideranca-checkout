# Decisões — Checkout Algoritmo da Liderança

## 2026-09-18 — [nps] Roteiro da pesquisa no banco, não no código
**Problema:** a 2ª turma precisa de **uma pesquisa por dia** (18, 19 e 20/09), cada uma com pautas
próprias. O desenho antigo tinha `const EVENTO` e as seções hardcoded em `lib/nps.js`: criar
pesquisa exigia deploy, e duas pesquisas simultâneas não tinham como coexistir.
**Opções:** (A) manter no código, um bloco por pesquisa; (B) roteiro em `jsonb` no banco, criado
por INSERT; (C) híbrido — catálogo no banco, perguntas no código.
**Decisão:** (B), com os roteiros versionados como JSON em `roteiros/` e uma migration gerada por
`scripts/nova-pesquisa.mjs`.
**Por quê:** (A) põe um deploy entre o Ricaliff e a pesquisa do dia, no dia do evento — o pior
momento possível para um build falhar. (B) ainda entrega um ganho de segurança que (A) e (C) não
têm: `nps_gravar` passou a validar a pergunta **contra o roteiro daquela pesquisa**, então pesquisa
sem roteiro não aceita nada (fail-closed). Antes essa validação só existia no serverless, que um
`curl` com a anon key pública contorna. Versionar o JSON recupera o que se perderia em (B) puro:
dá para ver depois exatamente quais perguntas estavam no ar naquele dia.
**Consequências:** o canal de aplicação (`sb.sh` → Management API) corrompe byte não-ASCII no
envio, então **todo texto em pt-BR entra como escape `\uXXXX` dentro de JSON** — o gerador force
isso e aborta se sobrar byte alto. Mudar o texto de uma pergunta sem trocar o `id` reescreve o
rótulo também no histórico do painel.
**Em entrevista (30s):** "Tirei o questionário do código e botei no banco, versionando o JSON de
origem. O que decidiu não foi comodidade: com o roteiro no banco, o próprio `INSERT` vira a
allowlist que a função de gravação consulta — a validação passou a morar no mesmo lugar que a
autorização, em vez de num serverless que a anon key pública contorna."

## 2026-09-18 — [nps] Login do painel, não login por evento
**Problema:** com N pesquisas, a credencial por evento (`nps_config.login_user/senha`) obrigaria a
logar de novo a cada dia da turma.
**Opções:** (A) manter por evento; (B) credencial única de painel em `nps_painel`, sessão válida
para o catálogo inteiro.
**Decisão:** (B). O hash bcrypt foi **copiado** da linha da 1ª turma, então a senha em uso continua
valendo e não precisou trafegar nem ser conhecida.
**Por quê:** o modelo real é "um dono, N pesquisas" — o isolamento por evento não era requisito de
negócio, era resíduo de quando só existia um evento. E tinha um custo concreto: o freio de
força-bruta é por evento, então tentar a senha na pesquisa errada queimava tentativas de um evento
enquanto o acesso real estava no outro, às vésperas do treinamento.
**Consequências:** `nps_sessao_valida` deixou de receber evento; um token vale para qualquer
pesquisa do catálogo. Aceitável porque só existe um dono. Se um dia houver cliente vendo só a
própria turma, isso volta a ser escopo por evento — e aí o certo é papel na sessão, não credencial
duplicada por linha.
**Em entrevista (30s):** "Autenticação seguia o modelo de dados em vez do modelo de acesso. Quem
loga é o dono do painel, não o evento — deixei a sessão no nível certo e a credencial parou de ser
replicada por linha."

## 2026-09-18 — [nps] Rascunho do wizard isolado por pesquisa no localStorage
**Problema:** o wizard guardava respostas em chaves globais (`nps_respostas`, `nps_fila`,
`nps_sessao`). Com uma pesquisa por dia, a mesma pessoa lendo o QR do dia 19 no mesmo celular
traria as respostas do dia 18 já preenchidas.
**Opções:** (A) limpar o storage ao detectar pesquisa diferente; (B) prefixar toda chave com o
slug da pesquisa.
**Decisão:** (B) — `nps:<evento>:respostas`.
**Por quê:** (A) destrói o rascunho de quem legitimamente voltou para terminar a pesquisa de
ontem. (B) faz as duas coexistirem. O efeito de (A) seria silencioso e grave: o wizard considera
"todas as seções respondidas" e pula direto para a tela de agradecimento — a pessoa acha que
avaliou o dia 19 e **nada foi coletado**.
**Consequências:** o estado só pode ser montado depois que o roteiro chega (é ele que diz qual é a
pesquisa), então a inicialização saiu do topo do script para dentro do `carregar()`.
**Em entrevista (30s):** "Estado de cliente também precisa de chave de particionamento. Sem o slug
no prefixo, o rascunho de um dia se passava por resposta completa do outro e a coleta sumia sem
erro nenhum."

## 2026-07-27 — [preço] Fonte única de preço em vez de constante replicada
**Problema:** a 2ª turma tem preço que muda por data (R$ 1.280,50 até 31/07, R$ 1.977,00 a partir
de 01/08). O preço vivia duplicado em 4 arquivos (dois backends e dois fronts).
**Opções:** (A) editar a regra de lote nos 4 lugares; (B) módulo único no backend + endpoint que
o front consome; (C) renderizar o preço no HTML em build time.
**Decisão:** (B) — `lib/preco.js` como fonte única, exposto por `GET /api/preco`; o front deixou
de calcular preço e passou a exibir o que a API devolve.
**Por quê:** com preço fixo, duplicação é dívida estética. Com virada por data, ela vira cobrança
errada: front e backend podem discordar sobre qual lote está valendo. (C) não serve porque o site
é estático — o HTML publicado hoje seguiria mostrando o lote 1 depois da virada.
**Consequências:** o front depende de uma chamada de rede para exibir preço (degrada para
"consulte" se falhar, sem bloquear a inscrição). O `apps-script/Codigo.gs` foi marcado como
DESATIVADO em vez de sincronizado — manter dois backends com a mesma regra de preço reintroduz
exatamente o drift que esta decisão elimina.
**Em entrevista (30s):** "Preço que muda por data não pode ser constante duplicada. Centralizei
num módulo, expus por endpoint e fiz o front mandar de volta o preço que exibiu, pro backend
recusar a cobrança se tiver divergido."

## 2026-07-27 — [preço] Virada de lote no fuso de Brasília, não no relógio do runtime
**Problema:** decidir qual lote vale exige comparar "hoje" com a data de corte.
**Opções:** (A) `new Date()` do runtime; (B) `Intl.DateTimeFormat` fixando `America/Sao_Paulo`.
**Decisão:** (B), comparando strings `YYYY-MM-DD` (lexicográfica = cronológica).
**Por quê:** o runtime do Vercel roda em UTC. Em UTC a virada aconteceria à meia-noite UTC do
dia 01/08, que é **21h de 31/07 em Brasília** — as últimas três horas do lote promocional
cobrariam R$ 1.977,00 de quem viu R$ 1.280,50.
**Consequências:** toda data do domínio (lote, vencimento) passa pelo mesmo formatador.
**Em entrevista (30s):** "Data de corte comercial é fuso do negócio, não do servidor."

## 2026-07-27 — [preço] Antecipação repassada por gross-up linear, parametrizada por env var
**Problema:** repassar ao cliente a taxa de antecipação (receber em D+2 em vez de D+30 por
parcela), somada ao MDR, sem que a AG receba menos que a base.
**Opções:** (A) markup `base × (1+taxa)`; (B) gross-up `base / (1-taxa)`; (C) absorver.
**Decisão:** (B), com a taxa combinada = MDR da faixa + antecipação × meses adiantados, onde a
parcela k adianta (30k−2)/30 meses → fator médio (N+1)/2 − 1/15.
**Por quê:** markup não recompõe o valor descontado (o Asaas cobra sobre o total cobrado, não
sobre a base) e a AG receberia menos que R$ 1.977,00. O gross-up foi verificado nos 10
parcelamentos × 2 lotes: líquido bate na casa do centavo.
**Consequências:** a taxa combinada chega a ~14,8% em 10x, o que encarece a parcela de forma
visível. A taxa de antecipação vive em `ASAAS_ANTECIPACAO_AM` (default 1,99% a.m.) — **valor
ainda não confirmado no extrato do Asaas**; há um teto de sanidade de 35% que aborta em vez de
cobrar um preço absurdo por env var errada.
**Em entrevista (30s):** "Repasse de taxa é gross-up, não markup: divide pela taxa complementar,
senão você recupera menos do que pagou."

## 2026-08-16 — [nps] pesquisa do evento no Supabase AG-Converge, acesso só por RPC
**Problema:** pesquisa eNPS pós-evento precisa de persistência; o repo do checkout não tem banco.
**Opções:** A) projeto Supabase novo (custo extra na org Pro / pausa no free) · B) reusar
`survey_responses` do AG-Converge (tem `anon_select using(true)` — herdaria leitura pública) ·
C) tabelas novas `nps_*` no Converge, zero policies, acesso só por RPC SECURITY DEFINER.
**Decisão:** C. **Por quê:** org Pro não pausa; infra de eventos já é o Converge; fail-closed de
verdade — anon key pública não lê nem escreve linha; agregado sai por `nps_stats`, texto livre só
com chave (`nps_comentarios`, chave errada = vazio, sem oráculo). **Consequências:** migration
vive neste repo (`supabase/migrations/`) apontando pro Converge; anon key committada é pública por
design; perguntas têm fonte única em `lib/nps.js`.
**Em entrevista (30s):** "Pesquisa anônima com estatística agregada pública e dado bruto restrito:
em vez de policies de SELECT, tranquei a tabela inteira e expus duas RPCs SECURITY DEFINER — uma
grava com validação e upsert por sessão, outra devolve só histograma. A anon key pode vazar que
não há o que ler com ela."

## 2026-08-16 — [nps] login do /resultados validado no banco, sem env var e sem segredo no repo
**Problema:** painel precisa de login (usuário+senha fixos, sem 2FA) e a chave de comentários
morre; o repo é público e a senha pedida é reusada em outros sistemas da AG.
**Opções:** A) credencial hardcoded no front/API (vaza no repo público) · B) env vars no Vercel
(exige o dono provisionar + redeploy a cada troca; assinatura de cookie precisaria de segredo
extra) · C) credencial bcrypt no nps_config + sessão por token uuid em tabela, tudo validado
por RPC; cookie HttpOnly só transporta o token.
**Decisão:** C. **Por quê:** zero segredo em código/env; a senha nunca passa pelo assistente
(dono roda o UPDATE no SQL Editor); troca de senha não exige deploy; freio de 20 falhas/15min
protege uma senha reusada contra brute force; agregados também ficam atrás da sessão — login
obrigatório de verdade, não teatro de página.
**Consequências:** sessões de 30 dias em nps_admin_sessao; lockout temporário pode ser usado
pra travar o login por 15min (aceito, painel interno); nps_stats(text) e nps_comentarios
(chave) removidos após o deploy.
**Em entrevista (30s):** "Auth de painel interno sem infra nova: bcrypt no Postgres, sessão
por token opaco em cookie HttpOnly e autorização dentro de RPC SECURITY DEFINER — o serverless
é só transporte. O trade-off foi aceitar lockout coletivo de 15min em troca de frear brute
force numa senha que o cliente reusa."

## 2026-08-17 — [nps] comentários anônimos: o vínculo morre na RPC, não na página
**Problema:** o painel exibia autor em cima de cada comentário. Ricaliff pediu comentário
anônimo — mas parar de exibir não basta: `nps_textos` devolvia `sessao` e `created_at` em toda
linha, então o pareamento comentário↔nome continuava no JSON (F12 desfaz anonimato de fachada).
**Opções:** A) só remover o autor do HTML (anonimato de fachada) · B) apagar a seção de
identificação da pesquisa (perde a lista de quem participou, que o dono usa) · C) quebrar o
vínculo na RPC: comentário sem `sessao`, identificação sem `criado`, ordenação separada.
**Decisão:** C. **Por quê:** o front deste projeto é território do cliente e já é tratado como
não-confiável (toda a segurança vive em RPC SECURITY DEFINER); anonimato que só existe no
`innerHTML` é promessa que o próprio dono quebra abrindo o devtools. Ordem também vaza: array
cronológico reconstrói o par, então comentário sai por data e identificação em ordem alfabética.
Data sem hora no comentário — o horário exato entrega quem respondeu em qual momento da sala.
**Consequências:** a lista "quem se identificou" sobrevive, mas ninguém (nem o dono) consegue
saber quem escreveu qual comentário — inclusive para as 13 respostas já coletadas; se um dia
isso for necessário, só com acesso direto a `nps_respostas` no Supabase.
**Em entrevista (30s):** "Anonimato tem que ser propriedade do dado que sai da API, não do
template. Movi a quebra do vínculo pra dentro da RPC e cuidei dos canais laterais — ID de
sessão, timestamp e ordem do array — porque esconder no front é reversível com F12."

## 2026-08-17 — [nps] erro roteado por SQLSTATE, porque a mensagem não sobrevive ao canal
**Problema:** com a sessão expirada, o painel mostrava "Não foi possível carregar as
estatísticas" (502) em vez de cair na tela de login (401). Causa: o `sb.sh` (Management API)
**corrompe caractere não-ASCII no envio** — provado com `md5()`: o hash calculado no banco não
bate com o md5 real da mesma string. As funções ficaram com `n<U+FFFD>o autorizado` gravado, e
o `indexOf('não autorizado')` do serverless nunca casava. Bug latente desde 16/08: só apareceu
quando existiu a primeira sessão inválida.
**Opções:** A) consertar o `sb.sh` (é ferramenta da skill, fora deste repo — não corrige o que
já está gravado) · B) comparar por substring ASCII (`/autorizado/`) — sobrevive, mas continua
sendo controle de fluxo por prosa · C) SQLSTATE próprio por erro (NPS01..NPS06) + mensagens
sem acento, com a substring ASCII só como rede.
**Decisão:** C. **Por quê:** identidade de erro é contrato entre banco e API — merece um código
estável, não uma frase em português que atravessa dois sistemas, um deles lossy. Tirar o acento
das mensagens degrada o pior caso de "roteamento quebrado" para "frase feia no log". As
migrations que recriam função passam a ser **100% ASCII, comentários inclusive** — não é
preciosismo, é a única forma de o que está no arquivo ser o que chega no Postgres.
**Consequências:** `lib/nps.js` expõe `err.code`; `api/nps-stats.js`, `api/login.js` e
`api/nps.js` decidem por código (os dois últimos tinham o mesmo bug latente, em `'não
configurado'` e `'indisponível'`). ⚠️ Enquanto o `sb.sh` não for corrigido, **migration com
acento aplicada por ele chega corrompida** — use o SQL Editor do Supabase ou mantenha ASCII.
**Em entrevista (30s):** "Um painel dava 502 em vez de pedir login. A causa não estava no
código: o canal de deploy de migration corrompia UTF-8, então a exceção gravada no banco não
era byte-idêntica ao literal comparado no Node. Troquei comparação de mensagem por SQLSTATE —
identidade de erro é contrato, e contrato não pode depender de encoding sobreviver à viagem."

## 2026-10-09 — [infra] Hub educacao.agconsultorialtda.com por rewrite externo, não por fusão de repos
**Problema:** o dono quer pagamentos e pesquisas da AG Educação num endereço só,
`educacao.agconsultorialtda.com`, já ligado a este projeto. O checkout da Arquitetura de Vendas é outro
projeto Vercel, com chave e deploy próprios, e já está em produção (inclusive dentro de iframe no site).
**Opções:** A) copiar o checkout da Arquitetura para cá; B) rewrite externo de `/arquitetura-de-vendas/*`
para o `vercel.app` do outro projeto, que serve o próprio app sob o mesmo prefixo; C) redirect para o
`vercel.app` (troca o endereço na barra do navegador).
**Decisão:** B. **Por quê:** o endereço fica no hub sem juntar código, chave nem deploy de dois produtos
(um repo é público, o outro não); o caminho é repassado inteiro, então página, assets, API e até redirect
relativo de lá voltam para o lugar certo. C não centraliza nada; A duplica motor de preço que já diverge.
**Consequências:** o hub depende do `vercel.app` do outro projeto estar no ar; uma URL sem prefixo no HTML
de lá quebraria só aqui (o outro repo tem teste para isso). O POST de inscrição também passa pelo proxy
(provado com o honeypot, sem criar cobrança). `/algoritmo-da-lideranca` virou atalho interno para `/` por simetria; a raiz não muda.
**Em entrevista (30s):** "Dois produtos, um domínio, zero código compartilhado. O hub faz proxy de um
prefixo para o outro projeto, que serve o app sob o mesmo prefixo. Assim cada um mantém deploy, chave e
repositório próprios e o usuário vê um endereço só."

## 2026-10-14 — [preço] Oferta vencida fecha pela data do último lote, não por página "encerrada" à mão
**Problema:** 21 dias depois da 2ª turma (18-20/09) o checkout seguia vendendo a R$ 1.977 com
cobrança real no Asaas: o último lote tinha `ate: null` e `loteVigente` caía nele para sempre.
**Opções:** A) trocar o HTML por uma página "inscrições encerradas" (estático — a lead page do
WordPress continuaria fazendo POST na API) · B) flag/env `INSCRICOES_ABERTAS` (abrir e fechar exige
deploy ou painel, e esquece do mesmo jeito) · C) o `ate` do último lote vira a data de encerramento:
sem lote vigente, `/api/preco` devolve `{ encerrado: true }`, `/api/inscrever` responde 410 antes de
ler o form, e os dois fronts trocam o form pelo painel de encerramento a partir da mesma resposta.
**Decisão:** C. **Por quê:** "o que a página mostra vem da API" já era a regra (ADR de 27/07);
encerramento é só mais um estado dela. O guarda fica no backend, o único lugar que a cópia estática
do WordPress alcança — página nova não fecha um form publicado em outro domínio. Abrir a 3ª turma =
acrescentar um lote com data, sem reaprender nada.
**Consequências:** `loteVigente` devolve `null` fora de qualquer lote (antes, o último lote):
esquecer de cadastrar o lote seguinte agora **fecha** a venda em vez de vender no preço antigo — para
evento com data, é o erro barato. O front antigo do WordPress (sem o painel) cai em "consulte" e
recebe o 410 em texto ao enviar; precisa ser republicado com o `apps-script/leadpage.html` atual.
**Em entrevista (30s):** "Oferta com data de fim é dado, não página. Pus a data no mesmo módulo que
decide o preço, fiz o backend recusar fora dela e o front só reage ao estado que a API devolve —
assim a cópia estática publicada em outro domínio também para de vender, porque o guarda não está
no HTML."

## 2026-11-12 — [deploy] O domínio público serve só o que o navegador usa
**Problema:** sem `.vercelignore`, o Vercel publicava o repositório inteiro: em 12/11 o domínio
respondia 200 para 18 arquivos internos (`PENDENCIAS.md`, `CLAUDE.md`, `DECISIONS.md`,
`GUIA-API-ASAAS.md`, `docs/`, `supabase/migrations/*`, `roteiros/`, `scripts/`, `apps-script/Codigo.gs`).
Nenhum tinha chave ou PII, mas juntos davam o mapa da operação, e o PENDENCIAS tinha itens que, pela
regra deste repo público, moram no registro privado da AG. A resposta também não trazia nenhum header
de segurança além do HSTS.
**Opções:** A) tornar o repo privado (não resolve o domínio, que serve o deploy, não o GitHub) ·
B) mover o site para `public/` (mexe em todo caminho relativo e no `require('../lib/...')` das funções) ·
C) `.vercelignore` por lista de exclusão, no padrão do `ag-converge` (ADR de 20/10 de lá).
**Decisão:** C, com `apps-script/` só **em parte**: o `index.html` carrega `apps-script/assets/*.png` e
o link da Política de Privacidade (LGPD) do formulário aponta para `apps-script/politica-de-privacidade.html`.
Saem só `Codigo.gs` e a cópia-fonte da lead page. `api/` e `lib/` ficam (as funções importam `lib/`).
Headers em `vercel.json`: `frame-ancestors` limitado ao próprio domínio e ao site da AG (nenhuma página
deste projeto é embutida em iframe hoje; o checkout em iframe é o da Arquitetura, no `vercel.app` dele),
`nosniff`, `Referrer-Policy` e `Permissions-Policy`. O prefixo `/arquitetura-de-vendas` fica de fora da
regra: é proxy para outro projeto, que responde pelos próprios headers (ADR de 09/10).
**Por quê:** lista de exclusão é a menor mudança que fecha o vazamento sem mover arquivo; a exceção do
`apps-script/` veio de ler o que o HTML referencia, não do nome da pasta. CSP com `script-src` ficou de
fora: as 4 páginas têm script inline e o ganho não paga o risco de quebrar o painel sem teste no navegador.
**Consequências:** arquivo novo na raiz que não for para o navegador precisa entrar no `.vercelignore`
(o padrão é publicar). O `X-XSS-Protection` do `ag-converge` não foi copiado: navegador atual ignora e a
recomendação da OWASP é não mandar. Histórico do Git não reescrito: a mudança vale da ponta em diante.
**Em entrevista (30s):** "Hospedagem estática publica tudo que está na pasta. Medi o que o domínio
respondia, vi 18 arquivos internos servidos e fechei com uma lista de exclusão. Antes de excluir a pasta
do Apps Script, li o que o HTML referenciava: ela tinha a política de privacidade do formulário, e
excluir por nome de pasta teria tirado do ar um requisito da LGPD."

## 2026-12-10 — [pesquisa] O nome do produto vem do roteiro, com o Algoritmo como padrão
**Problema:** o hub `educacao.agconsultorialtda.com` coleta pesquisas de mais de um produto da AG
Educação, mas `/pesquisa`, `/qr` e `/resultados` tinham "O Algoritmo da Liderança" fixo no título,
no cabeçalho e na tela final. Quem avaliasse a imersão Arquitetura de Vendas (25/11/2026) veria a
marca do outro evento; era o bloqueio anotado no PENDENCIAS do `arquitetura-vendas-checkout`.
**Opções:** A) aceitar o rótulo errado · B) cópia das três páginas por produto · C) campos
opcionais `produto` e `tagline` no roteiro (`nps_config.roteiro`, jsonb), lidos pela
`/api/nps-perguntas`, com o Algoritmo como padrão quando faltam.
**Decisão:** C. A API devolve `produto` (padrão `O Algoritmo da Liderança`) e `tagline` (a do
Algoritmo só quando o roteiro não diz produto). As páginas nascem com "AG Educação" e trocam para
o produto quando o roteiro chega; o painel, que lista todas as pesquisas, passa a dizer "AG Educação".
**Por quê:** criar pesquisa continua sem deploy (é o desenho de 18/09); nenhuma migration de schema,
porque o roteiro já é jsonb; as cinco pesquisas do Algoritmo no banco não mudam de aparência.
**Consequências:** a validação de tamanho mora no `scripts/nova-pesquisa.mjs`; quem gravar roteiro
direto no banco sem o script não passa por ela (o texto sai sempre escapado nas páginas). A página
abre por um instante com "AG Educação" antes do nome do produto.
**Em entrevista (30s):** "Um sistema de pesquisa feito para um produto passou a atender dois. Em vez
de duplicar páginas, pus o nome do produto no roteiro que já vinha do banco, com padrão igual ao
comportamento antigo. As pesquisas antigas não mudaram e a nova não precisou de deploy próprio."

## 2026-12-10 — [pesquisa] Pesquisa identificada e múltipla escolha, sem mexer nas anônimas
**Problema:** a Pesquisa de Satisfação 2026 da AG Consultoria (clientes do ano, não turma de evento)
precisava de duas coisas que o sistema não tinha: "quais serviços você utiliza? marque todos" e
resposta **com nome e empresa obrigatórios**, vista no mesmo painel `/resultados`. O sistema foi
desenhado anônimo de propósito (o banco quebra o vínculo do texto com a sessão), e as pesquisas de
evento têm de continuar assim.
**Opções:** A) duplicar tabela e painel só para esta pesquisa · B) desligar o anonimato globalmente ·
C) flag `identificada` no roteiro + RPC de leitura que só responde para essa flag; múltipla escolha
como tipo `multipla` guardado em máscara de bits · D) múltipla como cinco perguntas "sim/não".
**Decisão:** C. `nps_respondentes` devolve as linhas com sessão só quando o roteiro diz
`identificada: true` (pesquisa anônima recebe NPS10); `nps_textos` não mudou. `nps_gravar` recusa
(NPS09) qualquer resposta de pesquisa identificada antes de todas as perguntas `ident_` da sessão.
Um trigger impede ligar ou desligar a flag depois da primeira resposta, e `/pesquisa` sem `?e=`
nunca resolve pesquisa identificada. `multipla` vira um smallint com um bit por opção (até 15).
A página `/satisfacao-2026` desenha o roteiro que vem do banco (perguntas iguais às do arquivo que o
Ricaliff mandou), envia a identificação primeiro e o resto em paralelo pelo `/api/nps` existente.
**Por quê:** é a menor mudança que cumpre o pedido sem abrir brecha nas anônimas: a exceção mora no
dado da própria pesquisa e o banco a defende (trigger), não a disciplina de quem escreve o front.
Bitmask mantém a regra "uma linha por sessão e pergunta" e a unicidade da tabela; D poluiria o
painel com cinco médias sem sentido.
**Consequências:** o painel ganha uma ficha por respondente só nessa pesquisa; nome e empresa são
dado pessoal (LGPD) com finalidade declarada na página, mas ainda sem política de privacidade própria
nem prazo de retenção (PENDENCIAS). Reordenar opções de `multipla` corrompe o histórico, igual a
`opcao`. Teto de 15 opções por pergunta múltipla.
**Em entrevista (30s):** "Tinha um sistema anônimo por desenho e precisava de uma pesquisa com nome.
Em vez de desligar o anonimato, fiz da identificação um atributo da pesquisa que o banco protege:
a leitura por pessoa só existe onde a pesquisa nasceu identificada, e um trigger impede virar a
chave depois que alguém respondeu sob outra promessa."

## 2026-12-17 — [pesquisa] Sócios opcionais com data de nascimento, como seção "adicionável"
**Problema:** a Pesquisa de Satisfação 2026 precisa colher, quando existir, cada sócio da empresa
cliente com a data de nascimento. É opcional (nem toda empresa tem sócio) e o número varia.
**Opções:** (A) tabela nova de sócios; (B) tipo de pergunta novo `data` no banco (constraint,
`nps_gravar`, painel); (C) perguntas de texto comuns em blocos numerados (`socio1_*`…`socio4_*`),
com `"grupo"` por bloco, `"adicionavel"` na seção e `"formato": "data"` na pergunta de nascimento.
**Decisão:** (C), com a data validada no banco (`nps_gravar`, erro NPS12).
**Por quê:** (A) e (B) mexem em tabela e constraint de um esquema que serve todas as pesquisas de
evento, para um campo de uma pesquisa só. (C) reaproveita a linha por (pesquisa, sessão, pergunta)
e a allowlist do roteiro: o banco continua recusando pergunta que não existe, e a regra da data
(AAAA-MM-DD que existe, de 1900 até hoje) mora nele, porque a página é contornável com a anon key.
Os blocos nunca usam `ident_`: esse prefixo é obrigatório no banco e travaria quem não tem sócio.
**Consequências:** teto de 4 sócios (o roteiro define; aumentar = acrescentar `socio5_*`). Remover
um bloco do meio puxa os de baixo, e o envio renumera só os blocos preenchidos, então os grupos
gravados são sempre 1, 2, 3 sem buraco. A gravação é upsert e não apaga: um sócio removido depois de
um envio que falhou no meio pode ficar no banco (raro, aceito). O painel passou a cortar por 1000
sessões, não por 5000 linhas, para uma ficha de 24 linhas nunca sair partida. O
gerador recusa seção adicionável em pesquisa anônima: lá todo texto vai para o mural de comentários
sem dono, e nome com data de nascimento de terceiro não pode cair nele. O painel mostra os sócios
na ficha do cliente e não os conta como comentário.
**Em entrevista (30s):** "Tinha a opção de criar um tipo novo de pergunta no banco. Preferi
compor com o que existia: texto com um formato declarado no roteiro, validado pela mesma função
que já recusa pergunta fora do roteiro. Mudança pequena no esquema compartilhado e a regra de
negócio continua no único lugar que um cliente malicioso não contorna."
