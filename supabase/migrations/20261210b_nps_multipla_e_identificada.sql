-- Migration: pergunta de multipla escolha e pesquisa identificada.
-- ALVO: Supabase AG-Converge (hqcbpqkohgmlultnmbyy). ARQUIVO 100% ASCII (ver 20260817b).
-- Aplicar ANTES da 20261210c (a pesquisa que usa os dois recursos).
--
-- POR QUE: a Pesquisa de Satisfacao 2026 da AG Consultoria (clientes, nao turma de evento)
-- traz duas coisas que o sistema nao tinha:
--   1. "Quais servicos voce utiliza? Marque todos" -- varias respostas na MESMA pergunta.
--      A tabela guarda uma linha por (pesquisa, sessao, pergunta), entao a escolha vai
--      como MASCARA DE BITS no valor smallint: opcao i marcada = bit i ligado. Uma linha,
--      a unicidade continua valendo e o painel conta cada opcao decodificando os bits.
--      Teto: 15 opcoes (2^15 - 1 = 32767 cabe em smallint).
--      Mesma regra da 'opcao': NAO reordenar nem remover opcoes de pergunta que ja coletou.
--   2. Resposta NAO anonima: o cliente informa nome e empresa e o painel mostra cada
--      respondente com as respostas dele. O anonimato das pesquisas de evento continua
--      intacto: nps_textos nao muda. Quem le por respondente e uma RPC nova que so responde
--      quando o roteiro declara "identificada": true.
--
-- Defesas que acompanham a pesquisa identificada:
--   . nps_gravar recusa (NPS09) resposta que nao seja de identificacao enquanto a sessao
--     nao tiver TODAS as perguntas ident_ do roteiro respondidas -- nome e empresa sao
--     obrigatorios no banco, nao so na pagina.
--   . trigger impede ligar ou desligar "identificada" numa pesquisa que ja tem resposta:
--     quem respondeu sob promessa de anonimato nao pode ser identificado depois.
--   . nps_roteiro sem slug (QR generico, /pesquisa sem ?e=) nunca cai numa pesquisa
--     identificada: ela so abre pelo endereco proprio.

begin;

-- ---------------------------------------------------------------------------
-- 1. Tabela aceita 'multipla'
-- ---------------------------------------------------------------------------

alter table public.nps_respostas drop constraint if exists nps_respostas_tipo_check;
alter table public.nps_respostas drop constraint if exists nps_valor_por_tipo;

alter table public.nps_respostas
  add constraint nps_respostas_tipo_check
  check (tipo in ('nps', 'escala', 'texto', 'opcao', 'multipla'));

--   nps 0-10   escala 1-5   opcao 0-49 (indice)   multipla 1-32767 (bits)   texto sem valor
alter table public.nps_respostas
  add constraint nps_valor_por_tipo
  check (
    (tipo = 'nps'      and texto is null and valor between 0 and 10)    or
    (tipo = 'escala'   and texto is null and valor between 1 and 5)     or
    (tipo = 'opcao'    and texto is null and valor between 0 and 49)    or
    (tipo = 'multipla' and texto is null and valor between 1 and 32767) or
    (tipo = 'texto'    and valor is null and texto is not null)
  );

-- ---------------------------------------------------------------------------
-- 2. "identificada" nao muda depois da primeira resposta
-- ---------------------------------------------------------------------------

create or replace function public.nps_config_identificada_fixa()
returns trigger
language plpgsql set search_path = public as $$
begin
  if coalesce((old.roteiro ->> 'identificada')::boolean, false)
     is distinct from coalesce((new.roteiro ->> 'identificada')::boolean, false)
     and exists (select 1 from nps_respostas where evento = old.evento) then
    raise exception 'identificada nao muda em pesquisa com resposta' using errcode = 'NPS11';
  end if;
  return new;
end $$;

revoke execute on function public.nps_config_identificada_fixa() from public;

drop trigger if exists nps_config_identificada_fixa on public.nps_config;
create trigger nps_config_identificada_fixa
  before update of roteiro on public.nps_config
  for each row execute function public.nps_config_identificada_fixa();

-- ---------------------------------------------------------------------------
-- 3. Roteiro: sem slug, nunca resolve pesquisa identificada
-- ---------------------------------------------------------------------------

-- Corpo da versao no ar (20260918c), mais o filtro nos dois fallbacks.
create or replace function public.nps_roteiro(p_evento text)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  cfg nps_config%rowtype;
  hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if p_evento is not null and p_evento <> '' then
    -- pediu uma pesquisa especifica: e ela ou nada. Sem fallback, pra um slug errado
    -- nunca virar resposta gravada em outra pesquisa.
    select * into cfg from nps_config where evento = p_evento;
    if cfg.evento is null then
      return null;
    end if;
  else
    select * into cfg from nps_config
    where aberto and roteiro is not null and dia = hoje
      and not coalesce((roteiro ->> 'identificada')::boolean, false)
    order by criado desc limit 1;
    if cfg.evento is null then
      select * into cfg from nps_config
      where aberto and roteiro is not null
        and not coalesce((roteiro ->> 'identificada')::boolean, false)
      order by dia desc nulls last, criado desc limit 1;
    end if;
    if cfg.evento is null then
      return null;
    end if;
  end if;

  return jsonb_build_object(
    'evento',  cfg.evento,
    'titulo',  cfg.titulo,
    'periodo', cfg.periodo,
    'aberto',  cfg.aberto and cfg.roteiro is not null,
    'roteiro', cfg.roteiro
  );
end $$;

-- ---------------------------------------------------------------------------
-- 4. Gravacao: 'multipla' e identificacao obrigatoria
-- ---------------------------------------------------------------------------

-- NPS09: pesquisa identificada e a sessao ainda nao informou todas as perguntas ident_.
-- NPS08: opcao (ou bit de multipla) fora do conjunto declarado na pergunta.
create or replace function public.nps_gravar(
  p_evento text, p_sessao uuid, p_pergunta_id text, p_tipo text, p_valor int, p_texto text
) returns void
language plpgsql security definer set search_path = public as $$
declare
  cfg nps_config%rowtype;
  pergunta jsonb;
  teto int := 1000;
  n_opcoes int;
  ja_existe boolean;
  limite int;
  n_ident int;
  n_ident_ok int;
begin
  select * into cfg from nps_config where evento = p_evento;
  if cfg.evento is null or not cfg.aberto or cfg.roteiro is null then
    raise exception 'pesquisa indisponivel' using errcode = 'NPS04';
  end if;

  select q into pergunta
  from jsonb_array_elements(cfg.roteiro -> 'secoes') s,
       jsonb_array_elements(s -> 'perguntas') q
  where q ->> 'id' = p_pergunta_id and q ->> 'tipo' = p_tipo
  limit 1;
  if pergunta is null then
    raise exception 'pergunta invalida' using errcode = 'NPS05';
  end if;

  if p_tipo = 'texto' then
    if p_texto is null or trim(p_texto) = '' then
      return;   -- texto vazio nao e resposta
    end if;
    -- 'max' so vale como limite de caracteres em pergunta de texto, e so se for numero:
    -- em nps/escala esse mesmo campo carrega o rotulo do extremo ("Com certeza").
    if jsonb_typeof(pergunta -> 'max') = 'number' then
      teto := least(greatest((pergunta ->> 'max')::int, 1), 1000);
    end if;

  elsif p_tipo = 'opcao' then
    if jsonb_typeof(pergunta -> 'opcoes') <> 'array' then
      raise exception 'pergunta sem opcoes' using errcode = 'NPS05';
    end if;
    n_opcoes := jsonb_array_length(pergunta -> 'opcoes');
    if p_valor is null or p_valor < 0 or p_valor >= n_opcoes then
      raise exception 'opcao inexistente' using errcode = 'NPS08';
    end if;

  elsif p_tipo = 'multipla' then
    if jsonb_typeof(pergunta -> 'opcoes') <> 'array' then
      raise exception 'pergunta sem opcoes' using errcode = 'NPS05';
    end if;
    n_opcoes := least(jsonb_array_length(pergunta -> 'opcoes'), 15);
    -- pelo menos uma marcada, e nenhum bit alem das opcoes que existem
    if p_valor is null or p_valor < 1 or p_valor >= (1 << n_opcoes) then
      raise exception 'opcao inexistente' using errcode = 'NPS08';
    end if;

  else
    -- Faixa por tipo: escala do evento e 1-5, recomendacao (eNPS) e 0-10.
    if p_valor is null
       or (p_tipo = 'escala' and (p_valor < 1 or p_valor > 5))
       or (p_tipo = 'nps' and (p_valor < 0 or p_valor > 10)) then
      raise exception 'valor fora da faixa' using errcode = 'NPS07';
    end if;
  end if;

  -- Pesquisa identificada: nada alem da identificacao entra antes de ela estar completa.
  if coalesce((cfg.roteiro ->> 'identificada')::boolean, false)
     and p_pergunta_id not like 'ident\_%' then
    select count(*) into n_ident
    from jsonb_array_elements(cfg.roteiro -> 'secoes') s,
         jsonb_array_elements(s -> 'perguntas') q
    where q ->> 'id' like 'ident\_%';
    select count(*) into n_ident_ok
    from nps_respostas
    where evento = p_evento and sessao = p_sessao and pergunta_id like 'ident\_%';
    if n_ident = 0 or n_ident_ok < n_ident then
      raise exception 'identificacao obrigatoria' using errcode = 'NPS09';
    end if;
  end if;

  select count(*) + 5 into limite
  from jsonb_array_elements(cfg.roteiro -> 'secoes') s,
       jsonb_array_elements(s -> 'perguntas') q;

  select exists (
    select 1 from nps_respostas
    where evento = p_evento and sessao = p_sessao and pergunta_id = p_pergunta_id
  ) into ja_existe;
  if not ja_existe and (
    select count(*) from nps_respostas where evento = p_evento and sessao = p_sessao
  ) >= limite then
    raise exception 'limite de respostas da sessao' using errcode = 'NPS06';
  end if;

  insert into nps_respostas (evento, sessao, pergunta_id, tipo, valor, texto)
  values (
    p_evento, p_sessao, p_pergunta_id, p_tipo,
    case when p_tipo = 'texto' then null else p_valor end,
    case when p_tipo = 'texto' then left(trim(p_texto), teto) else null end
  )
  on conflict (evento, sessao, pergunta_id) do update
    set tipo = excluded.tipo, valor = excluded.valor, texto = excluded.texto,
        atualizado_at = now();
end $$;

-- ---------------------------------------------------------------------------
-- 5. Stats: 'multipla' entra na agregacao (agrupada pela mascara; a API decodifica)
-- ---------------------------------------------------------------------------

create or replace function public.nps_stats(p_evento text, p_token uuid)
returns table (pergunta_id text, tipo text, valor smallint, n bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not nps_sessao_valida(p_token) then
    raise exception 'nao autorizado' using errcode = 'NPS01';
  end if;
  return query
  select r.pergunta_id, r.tipo, r.valor, count(*)::bigint
  from nps_respostas r
  where r.evento = p_evento and r.tipo in ('nps', 'escala', 'opcao', 'multipla')
  group by r.pergunta_id, r.tipo, r.valor
  union all
  select '_sessoes', 'meta', null::smallint, count(distinct r.sessao)
  from nps_respostas r where r.evento = p_evento
  union all
  select '_comentarios', 'meta', null::smallint, count(*)
  from nps_respostas r where r.evento = p_evento and r.pergunta_id = 'comentario';
end $$;

-- ---------------------------------------------------------------------------
-- 6. Leitura por respondente -- SO de pesquisa identificada
-- ---------------------------------------------------------------------------

-- NPS01 sem sessao do painel - NPS10 a pesquisa e anonima (ou nao existe).
-- Pesquisa anonima NUNCA sai por aqui: o vinculo resposta-pessoa so existe onde o roteiro
-- prometeu identificacao desde o primeiro dia (trigger da secao 2).
create or replace function public.nps_respondentes(p_evento text, p_token uuid)
returns table (sessao uuid, pergunta_id text, tipo text, valor smallint, texto text,
               criado timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not nps_sessao_valida(p_token) then
    raise exception 'nao autorizado' using errcode = 'NPS01';
  end if;
  if not exists (
    select 1 from nps_config c
    where c.evento = p_evento
      and coalesce((c.roteiro ->> 'identificada')::boolean, false)
  ) then
    raise exception 'pesquisa anonima' using errcode = 'NPS10';
  end if;
  return query
  select r.sessao, r.pergunta_id, r.tipo, r.valor, r.texto, r.created_at
  from nps_respostas r
  where r.evento = p_evento
  order by r.created_at desc
  limit 5000;
end $$;

-- ---------------------------------------------------------------------------
-- 7. Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.nps_roteiro(text) from public;
revoke execute on function public.nps_gravar(text, uuid, text, text, int, text) from public;
revoke execute on function public.nps_stats(text, uuid) from public;
revoke execute on function public.nps_respondentes(text, uuid) from public;

grant execute on function public.nps_roteiro(text) to anon, service_role;
grant execute on function public.nps_gravar(text, uuid, text, text, int, text) to anon, service_role;
grant execute on function public.nps_stats(text, uuid) to anon, service_role;
grant execute on function public.nps_respondentes(text, uuid) to anon, service_role;

commit;
