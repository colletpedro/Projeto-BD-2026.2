-- verifica_log.sql: roda como postgres (a app não enxerga log_reserva).
-- Mostra que as operações feitas pelo app_reservas foram auditadas, com o usuário real da conexão.
SELECT usuario_banco, operacao, count(*) AS qtd
  FROM reservas.log_reserva
 GROUP BY usuario_banco, operacao
 ORDER BY usuario_banco, operacao;

-- Ciclo de vida de uma reserva cancelada e recriada (últimos registros do app).
SELECT id, reserva_id, operacao, usuario_banco,
       dados_antigos->>'status' AS status_antes, dados_novos->>'status' AS status_depois
  FROM reservas.log_reserva
 WHERE usuario_banco = 'app_reservas'
 ORDER BY id;
