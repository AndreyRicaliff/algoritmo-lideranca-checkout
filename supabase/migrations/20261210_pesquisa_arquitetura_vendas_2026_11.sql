-- Pesquisa: arquitetura-vendas-2026-11
-- Gerada por scripts/nova-pesquisa.mjs a partir de arquitetura-vendas-2026-11.json.
-- ARQUIVO 100% ASCII: acento viaja como escape \uXXXX e o jsonb decodifica (ver 20260817b).
--
-- 18 perguntas em 7 secoes.
-- Reaplicar este arquivo ATUALIZA a pesquisa (upsert) -- as respostas ja gravadas nao
-- sao tocadas. Mudar o texto de uma pergunta sem mudar o id reescreve o rotulo tambem
-- no historico do painel, que passa a exibir o texto novo para respostas antigas.

begin;

insert into public.nps_config (evento, titulo, periodo, dia, aberto, roteiro)
values (
  'arquitetura-vendas-2026-11',
  ('"Avalia\u00e7\u00e3o \u00b7 Imers\u00e3o Arquitetura de Vendas"'::jsonb ->> 0),
  ('"25/11/2026"'::jsonb ->> 0),
  date '2026-11-25',
  true,
  '{"produto":"Arquitetura de Vendas","tagline":"Vender n\u00e3o \u00e9 talento. \u00c9 arquitetura.","subtitulo":"Imers\u00e3o de 25/11 \u00b7 Menos de 3 minutos. Resposta an\u00f4nima (identifica\u00e7\u00e3o opcional).","escalaRotulos":["Muito ruim","Ruim","Regular","Bom","Excelente"],"secoes":[{"id":"identificacao","titulo":"Identifica\u00e7\u00e3o","sub":"Opcional \u2014 pode pular sem responder.","perguntas":[{"id":"ident_nome","tipo":"texto","max":120,"texto":"Nome"},{"id":"ident_cargo","tipo":"texto","max":120,"texto":"Empresa / cargo"}]},{"id":"momentos","titulo":"Os momentos da noite","sub":"Como voc\u00ea avalia cada momento da imers\u00e3o?","perguntas":[{"id":"p_autorresponsabilidade","tipo":"escala","texto":"Autorresponsabilidade \u2014 mentalidade e responsabilidade"},{"id":"p_pitch","tipo":"escala","texto":"Desafio do Pitch"},{"id":"p_jogo_mudou","tipo":"escala","texto":"O jogo mudou \u2014 a Arquitetura Comercial 2027"},{"id":"p_encerramento","tipo":"escala","texto":"Encerramento"}]},{"id":"materiais","titulo":"Conte\u00fado e workbook","sub":null,"perguntas":[{"id":"m_workbook","tipo":"escala","texto":"Workbook (a planta da sua opera\u00e7\u00e3o)"},{"id":"m_clareza","tipo":"escala","texto":"Clareza e organiza\u00e7\u00e3o do conte\u00fado"},{"id":"m_utilidade","tipo":"escala","texto":"Utilidade para o dia a dia"}]},{"id":"experiencia","titulo":"Experi\u00eancia geral","sub":null,"perguntas":[{"id":"e_facilitador","tipo":"escala","texto":"Condu\u00e7\u00e3o dos mentores"},{"id":"e_ritmo","tipo":"escala","texto":"Ritmo e dura\u00e7\u00e3o"},{"id":"e_local","tipo":"escala","texto":"Local e estrutura"},{"id":"e_logistica","tipo":"escala","texto":"Organiza\u00e7\u00e3o e atendimento"},{"id":"e_aplicabilidade","tipo":"escala","texto":"Aplicabilidade na sua opera\u00e7\u00e3o comercial"}]},{"id":"pilar","titulo":"Os 5 pilares","sub":"Escolha uma op\u00e7\u00e3o.","perguntas":[{"id":"pilar_primeiro","tipo":"opcao","texto":"Qual pilar voc\u00ea vai colocar em pr\u00e1tica primeiro?","opcoes":["Posicionamento \u2014 do vendedor ao consultor","Oportunidades \u2014 sua m\u00e1quina de prospec\u00e7\u00e3o","Processo \u2014 do improviso ao m\u00e9todo","Previsibilidade \u2014 a matem\u00e1tica da meta","Intelig\u00eancia artificial na opera\u00e7\u00e3o"]}]},{"id":"nps","titulo":"Recomenda\u00e7\u00e3o","sub":"0\u20136 detrator \u00b7 7\u20138 neutro \u00b7 9\u201310 promotor","perguntas":[{"id":"nps_geral","tipo":"nps","principal":true,"texto":"De 0 a 10, o quanto voc\u00ea recomendaria esta imers\u00e3o a um colega?","min":"N\u00e3o recomendaria","max":"Com certeza"}]},{"id":"fechamento","titulo":"Fechamento","sub":"Opcional \u2014 mas \u00e9 o que mais ajuda.","perguntas":[{"id":"faltou_pra_10","tipo":"texto","max":1000,"texto":"O que faltou para essa nota ser 10? (se voc\u00ea deu 10, o que far\u00edamos para superar)"},{"id":"comentario","tipo":"texto","max":1000,"texto":"O que mais te marcou e o que podemos melhorar?"}]}]}'::jsonb
)
on conflict (evento) do update set
  titulo  = excluded.titulo,
  periodo = excluded.periodo,
  dia     = excluded.dia,
  aberto  = excluded.aberto,
  roteiro = excluded.roteiro;

commit;
