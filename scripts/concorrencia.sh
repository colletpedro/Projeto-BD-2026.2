#!/usr/bin/env bash
# Duas sessões simultâneas (dois processos psql como app_reservas) disputando a mesma sala.
# Cenário 1: A confirma (COMMIT)   -> B espera e depois recebe o erro de conflito.
# Cenário 2: A desfaz (ROLLBACK)   -> B espera e depois consegue reservar.
# Cenário 3: mesmo usuário em salas diferentes -> B espera pela trava do usuário (limite de 3).
# Usuários 11-14 e salas 7/8 (S107, S108) não têm reservas no seed; datas bem à frente das do seed (até +9 dias).
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a   # APP_SENHA (nunca é impressa)

./scripts/reset_db.sh >/dev/null

app_psql() {  # PGPASSWORD só para o processo; stdbuf mantém a saída e os erros em ordem
  docker compose exec -T -e PGPASSWORD="$APP_SENHA" db \
    stdbuf -oL psql -h localhost -U app_reservas -d reservas -q "$@" 2>&1
}

# Gera o script de uma sessão: rótulo, usuário, sala, dia (a partir de hoje), hora inicial/final,
# desfecho (COMMIT ou ROLLBACK) e quantos segundos segura a transação aberta.
sessao() {
  local rot=$1 usuario=$2 sala=$3 dia=$4 ini=$5 fim=$6 desfecho=$7 pausa=$8
  cat <<SQL
\set ON_ERROR_STOP off
-- ON_ERROR_ROLLBACK: um erro não aborta a transação, então dá para registrar a hora logo depois dele
\set ON_ERROR_ROLLBACK on
\set SHOW_CONTEXT never
\pset format unaligned
\pset tuples_only on
\set t 'SELECT to_char(clock_timestamp(), \'HH24:MI:SS.MS\') || \' \''
SELECT date_trunc('day', now()) + interval '$dia days' AS dia \gset
:t || '$rot: BEGIN';
BEGIN;
:t || '$rot: chamando criar_reserva (sala $sala, usuario $usuario, ${ini}h-${fim}h)';
SELECT 'reserva criada, id ' || reservas.criar_reserva($sala, $usuario, :'dia'::timestamptz + interval '$ini hours',
                              :'dia'::timestamptz + interval '$fim hours', 10, 'Teste de concorrência');
:t || '$rot: criar_reserva terminou';
SELECT pg_sleep($pausa) \gset
$desfecho;
:t || '$rot: $desfecho executado';
SQL
}

cenario() {  # título, e as 2 sessões já geradas (A começa; B entra ~1s depois)
  local titulo=$1 a=$2 b=$3
  echo; echo "################ $titulo ################"
  app_psql <<<"$a" > /tmp/conc_a.$$ &
  local pid_a=$!
  sleep 1
  app_psql <<<"$b" > /tmp/conc_b.$$ &
  wait $pid_a $!
  echo "--- sessão A ---"; cat /tmp/conc_a.$$
  echo "--- sessão B ---"; cat /tmp/conc_b.$$
  rm -f /tmp/conc_a.$$ /tmp/conc_b.$$
}

cenario "1) A faz COMMIT; B (outro usuário, horário sobreposto) deve esperar e falhar" \
  "$(sessao A 11 8 20 9 11 COMMIT 5)" "$(sessao B 12 8 20 10 12 COMMIT 0)"

cenario "2) A faz ROLLBACK; B deve esperar e conseguir reservar" \
  "$(sessao A 11 8 21 9 11 ROLLBACK 5)" "$(sessao B 12 8 21 10 12 COMMIT 0)"

cenario "3) Mesmo usuário (13) em salas diferentes: B espera pela trava do usuário, sem conflito de sala" \
  "$(sessao A 13 7 22 9 11 COMMIT 5)" "$(sessao B 13 8 22 9 11 COMMIT 0)"

echo; echo "################ Estado final das agendas (v_agenda_dia) ################"
app_psql <<'SQL'
\pset format aligned
SELECT sala_codigo, dia - current_date AS dias_a_frente, to_char(inicio, 'HH24:MI') AS inicio,
       to_char(fim, 'HH24:MI') AS fim, usuario_nome
  FROM reservas.v_agenda_dia WHERE dia >= current_date + 20 ORDER BY dia, sala_codigo, inicio;
SQL
