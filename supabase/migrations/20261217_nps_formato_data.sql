-- Migration: pergunta de texto com "formato": "data" (data de nascimento do socio).
-- ALVO: Supabase AG-Converge (hqcbpqkohgmlultnmbyy). ARQUIVO 100% ASCII (ver 20260817b).
-- Aplicar ANTES da 20261217b (o roteiro que usa o formato).
--
-- POR QUE: a Pesquisa de Satisfacao 2026 ganhou a secao opcional "Socios da empresa", com
-- nome e data de nascimento de cada socio. A data viaja como texto AAAA-MM-DD (tipo 'texto'
-- de sempre, sem mudar a tabela), e quem garante que e uma data de verdade e o banco: a
-- pagina pode ser contornada, a RPC nao.
--
-- Regra nova em nps_gravar, so para pergunta de texto com "formato": "data":
--   . formato exato AAAA-MM-DD, data que existe no calendario (31/02 nao passa);
--   . entre 1900-01-01 e hoje (America/Sao_Paulo): nascimento no futuro e erro de digitacao.
--   . fora disso: NPS12 'data invalida'.
-- O resto da funcao e a versao no ar (20261210b), conferida contra o banco em 17/12/2026.

begin;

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
  dt date;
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
    -- Data (nascimento): AAAA-MM-DD que existe e nao esta no futuro.
    if pergunta ->> 'formato' = 'data' then
      if trim(p_texto) !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'data invalida' using errcode = 'NPS12';
      end if;
      begin
        dt := trim(p_texto)::date;
      exception when others then
        raise exception 'data invalida' using errcode = 'NPS12';
      end;
      if dt < date '1900-01-01'
         or dt > (now() at time zone 'America/Sao_Paulo')::date then
        raise exception 'data invalida' using errcode = 'NPS12';
      end if;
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

-- Leitura por respondente: o teto passa de 5000 LINHAS para 1000 SESSOES. Com os socios a
-- sessao chega a 24 linhas, e o corte por linha comecava a ~200 clientes, partindo uma ficha
-- no meio (cliente sem nome, socio faltando) sem aviso. Corte por sessao nunca parte ficha.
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
  with ultimas as (
    select x.sessao as s, max(x.created_at) as m
    from nps_respostas x
    where x.evento = p_evento
    group by x.sessao
    order by m desc
    limit 1000
  )
  select r.sessao, r.pergunta_id, r.tipo, r.valor, r.texto, r.created_at
  from nps_respostas r
  join ultimas u on u.s = r.sessao
  where r.evento = p_evento
  order by r.created_at desc;
end $$;

revoke execute on function public.nps_gravar(text, uuid, text, text, int, text) from public;
grant execute on function public.nps_gravar(text, uuid, text, text, int, text) to anon, service_role;
revoke execute on function public.nps_respondentes(text, uuid) from public;
grant execute on function public.nps_respondentes(text, uuid) to anon, service_role;

commit;
