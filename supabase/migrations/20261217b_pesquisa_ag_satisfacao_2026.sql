-- Pesquisa: ag-satisfacao-2026
-- Gerada por scripts/nova-pesquisa.mjs a partir de ag-satisfacao-2026.json.
-- ARQUIVO 100% ASCII: acento viaja como escape \uXXXX e o jsonb decodifica (ver 20260817b).
--
-- 24 perguntas em 6 secoes.
-- Reaplicar este arquivo ATUALIZA a pesquisa (upsert) -- as respostas ja gravadas nao
-- sao tocadas. Mudar o texto de uma pergunta sem mudar o id reescreve o rotulo tambem
-- no historico do painel, que passa a exibir o texto novo para respostas antigas.

begin;

insert into public.nps_config (evento, titulo, periodo, dia, aberto, roteiro)
values (
  'ag-satisfacao-2026',
  ('"Pesquisa de Satisfa\u00e7\u00e3o 2026 \u00b7 AG Consultoria"'::jsonb ->> 0),
  ('"Dezembro/2026"'::jsonb ->> 0),
  date '2026-12-10',
  true,
  '{"produto":"AG Consultoria","tagline":null,"subtitulo":"Para fechar 2026, queremos ouvir quem mais importa: voc\u00ea. S\u00e3o cerca de 3 minutos e cada resposta nos ajuda a melhorar.","identificada":true,"pagina":"/satisfacao-2026","escalaRotulos":["Muito insatisfeito","Insatisfeito","Neutro","Satisfeito","Muito satisfeito"],"secoes":[{"id":"servicos","titulo":"Quais servi\u00e7os voc\u00ea utiliza?","sub":"Marque todos que se aplicam.","perguntas":[{"id":"servicos","tipo":"multipla","texto":"Quais servi\u00e7os voc\u00ea utiliza?","opcoes":["Contabilidade","BPO financeiro","RH e departamento pessoal","Consultoria","Treinamentos"]}]},{"id":"avaliacao","titulo":"Como voc\u00ea avalia a AG?","sub":"De 1 a 5, sendo 1 muito insatisfeito e 5 muito satisfeito.","perguntas":[{"id":"c_satisfacao_geral","tipo":"escala","texto":"Satisfa\u00e7\u00e3o geral com a AG"},{"id":"c_atendimento","tipo":"escala","texto":"Atendimento e cordialidade"},{"id":"c_agilidade","tipo":"escala","texto":"Agilidade nas respostas e retornos"},{"id":"c_qualidade","tipo":"escala","texto":"Qualidade t\u00e9cnica dos servi\u00e7os"},{"id":"c_clareza","tipo":"escala","texto":"Clareza nas orienta\u00e7\u00f5es e explica\u00e7\u00f5es"},{"id":"c_prazos","tipo":"escala","texto":"Cumprimento dos prazos combinados"},{"id":"c_acompanhamento","tipo":"escala","texto":"Acompanhamento e retorno das demandas"},{"id":"c_proximidade","tipo":"escala","texto":"Proximidade e relacionamento com a equipe"},{"id":"c_custo_beneficio","tipo":"escala","texto":"Custo-benef\u00edcio"}]},{"id":"recomendacao","titulo":"Voc\u00ea recomendaria a AG?","sub":"De 0 a 10, qual a chance de indicar a AG a um amigo ou colega empres\u00e1rio?","perguntas":[{"id":"nps_geral","tipo":"nps","principal":true,"texto":"De 0 a 10, qual a chance de indicar a AG a um amigo ou colega empres\u00e1rio?","min":"Nenhuma","max":"Certamente"}]},{"id":"fale","titulo":"Fale com a gente","sub":"Aqui voc\u00ea pode escrever do seu jeito. Todos os campos abaixo s\u00e3o opcionais.","perguntas":[{"id":"a_melhor","tipo":"texto","max":1000,"texto":"O que a AG faz de melhor?"},{"id":"a_melhorar","tipo":"texto","max":1000,"texto":"O que poder\u00edamos melhorar?"},{"id":"a_2027","tipo":"texto","max":1000,"texto":"O que voc\u00ea gostaria de ver da AG em 2027?"}]},{"id":"identificacao","titulo":"Quem est\u00e1 respondendo?","sub":"Obrigat\u00f3rio.","perguntas":[{"id":"ident_nome","tipo":"texto","max":120,"texto":"Seu nome"},{"id":"ident_empresa","tipo":"texto","max":120,"texto":"Sua empresa"}]},{"id":"socios","titulo":"S\u00f3cios da empresa","sub":"Opcional. Se a empresa tiver s\u00f3cios, adicione o nome e a data de nascimento de cada um.","adicionavel":{"item":"S\u00f3cio","botao":"Adicionar s\u00f3cio"},"perguntas":[{"id":"socio1_nome","tipo":"texto","max":120,"grupo":1,"texto":"Nome do s\u00f3cio"},{"id":"socio1_nascimento","tipo":"texto","formato":"data","max":10,"grupo":1,"texto":"Data de nascimento"},{"id":"socio2_nome","tipo":"texto","max":120,"grupo":2,"texto":"Nome do s\u00f3cio"},{"id":"socio2_nascimento","tipo":"texto","formato":"data","max":10,"grupo":2,"texto":"Data de nascimento"},{"id":"socio3_nome","tipo":"texto","max":120,"grupo":3,"texto":"Nome do s\u00f3cio"},{"id":"socio3_nascimento","tipo":"texto","formato":"data","max":10,"grupo":3,"texto":"Data de nascimento"},{"id":"socio4_nome","tipo":"texto","max":120,"grupo":4,"texto":"Nome do s\u00f3cio"},{"id":"socio4_nascimento","tipo":"texto","formato":"data","max":10,"grupo":4,"texto":"Data de nascimento"}]}]}'::jsonb
)
on conflict (evento) do update set
  titulo  = excluded.titulo,
  periodo = excluded.periodo,
  dia     = excluded.dia,
  aberto  = excluded.aberto,
  roteiro = excluded.roteiro;

commit;
