# Desempenho: carga, consultas analíticas e índices

## 1. Carga de dados (`sql/07_carga.sql`)

- **10.971 reservas** (17 do seed + 10.954 da carga; 550 canceladas, cerca de 5%), 19 salas ativas, 130 dias no passado.
- Montada em **grade** (sala × dia × 5 faixas: 08-10, 10-12, 13-15, 15-17, 18-21). Faixas disjuntas por sala não colidem,
  então não há sorteio de horário que o `EXCLUDE` precise rejeitar. `random()` decide usuário, participantes (1 a capacidade),
  se a faixa é usada (peso por sala, entre 0,78 e 1,0, o que dá ocupações diferentes) e se a reserva é cancelada.
- `setseed(0.42)` deixa a carga reproduzível. Triggers ligados: cada reserva passou pelas regras e gerou uma linha no log.
- Reservas canceladas entram já com `status = 'CANCELADA'` e `cancelada_em` preenchido: o trigger ignora esse status e o
  CHECK fica satisfeito. Inserir ATIVA e atualizar depois seria mais lento e duplicaria o log.
- **Tempo:** o `INSERT` levou cerca de 0,3 s, o `ANALYZE` 10 ms e o `REFRESH` da view materializada 0,1 s
  (carga completa, medida com `\timing`, em torno de 0,5 s; o `reset_db.sh --carga` inteiro leva cerca de 2 s).
- Armadilha encontrada: `WHERE random() < peso` escrito direto sobre as salas é empurrado pelo planejador para antes do
  `CROSS JOIN` e sorteia **uma vez por sala**, não por faixa. Por isso o sorteio é uma coluna do `SELECT` e o filtro fica fora.

## 2. Consultas analíticas (`sql/08_consultas.sql`)

| # | Pergunta | Recursos |
|---|---|---|
| 1 | Top 3 salas por horas reservadas em cada um dos últimos 3 meses | JOIN, GROUP BY, CTE, `RANK() OVER (PARTITION BY mes)` |
| 2 | Quais usuários reservam acima da média | JOIN, GROUP BY + HAVING, subconsulta escalar |
| 3 | Em que dia da semana e hora a demanda se concentra | CTE, GROUP BY, `SUM() OVER ()` |
| 4 | Quais recursos são mais demandados | JOIN de 4 tabelas, GROUP BY + HAVING |
| 5 | Evolução mensal e variação sobre o mês anterior | CTE, GROUP BY, `LAG()`, `SUM() OVER (ORDER BY mes)` |

Cada consulta tem no arquivo um cabeçalho com a pergunta, os recursos e como ler o resultado.
Como a carga é uniforme (aleatória), os rankings têm diferenças pequenas: o objetivo é mostrar a técnica, não achar padrões reais.

## 3. Índices (`sql/09_indices.sql`)

Os índices **não** entram no `reset_db.sh`. Para aplicar: `docker compose exec -T db psql -U postgres -d reservas < sql/09_indices.sql`.
Para repetir a comparação inteira: `./scripts/explain.sh` (gera `docs/evidencias/explain_antes.txt` e `explain_depois.txt`).
Para voltar ao estado sem índices: `./scripts/reset_db.sh --carga`.

Medições com 10.971 linhas (tabela de 148 páginas, 1,2 MB), cache quente. Os tempos são pequenos porque a tabela é pequena;
o que importa é a **proporção** e o número de blocos lidos, que cresce com a tabela.

### 3.1 `idx_reserva_sala_dia`

**Consulta** (a da aplicação, opção 1 do menu):
```sql
SELECT * FROM v_agenda_dia WHERE sala_id = 1 AND dia = '2026-10-28' ORDER BY inicio;
```

**Índice:** `(sala_id, ((lower(periodo) AT TIME ZONE 'America/Fortaleza')::date)) WHERE status = 'ATIVA'`.

**Por que:** a expressão é a mesma da coluna `dia` da view, então o planejador a reconhece. O índice do `EXCLUDE`
(`sem_conflito`, GiST em `sala_id, periodo`) não é "nenhum índice": ele filtra por sala, mas não sabe nada sobre o dia,
então precisa ler as ~570 reservas da sala e descartar 562 delas. Por isso o "antes" **não é um Seq Scan**, e sim um Bitmap Scan
no GiST seguido de filtro.

**Antes** (`explain_antes.txt`):
```
->  Bitmap Heap Scan on reserva r  (cost=28.53..190.70 rows=3 width=53) (actual time=0.252..0.320 rows=4 loops=1)
      Recheck Cond: ((sala_id = 1) AND (status = 'ATIVA'::status_reserva))
      Filter: (((lower(periodo) AT TIME ZONE 'America/Fortaleza'::text))::date = '2026-10-28'::date)
      Rows Removed by Filter: 562
      Heap Blocks: exact=137
      ->  Bitmap Index Scan on sem_conflito  (cost=0.00..28.53 rows=567 width=0) (actual time=0.061..0.061 rows=566 loops=1)
            Index Cond: (sala_id = 1)
 Execution Time: 0.580 ms          (Buffers: shared hit=161)
```

**Depois** (`explain_depois.txt`):
```
->  Bitmap Heap Scan on reserva r  (cost=4.32..15.11 rows=3 width=53) (actual time=0.009..0.010 rows=4 loops=1)
      Recheck Cond: ((sala_id = 1) AND (((lower(periodo) AT TIME ZONE 'America/Fortaleza'::text))::date = '2026-10-28'::date) AND (status = 'ATIVA'::status_reserva))
      Heap Blocks: exact=1
      ->  Bitmap Index Scan on idx_reserva_sala_dia  (cost=0.00..4.32 rows=3 width=0) (actual time=0.004..0.004 rows=4 loops=1)
            Index Cond: ((sala_id = 1) AND (((lower(periodo) AT TIME ZONE 'America/Fortaleza'::text))::date = '2026-10-28'::date))
 Execution Time: 0.085 ms          (Buffers: shared hit=15)
```

**Análise:** 0,58 ms para 0,085 ms (cerca de 7x); blocos lidos de 161 para 15; blocos da tabela de 137 para 1;
custo estimado de 201 para 25. Nenhuma linha descartada pelo filtro: o índice já entrega só as 4 reservas do dia.
O custo do índice: 144 KB e uma atualização extra a cada INSERT/UPDATE de reserva.

### 3.2 `idx_reserva_usuario_futuras`

**Consulta** (a contagem do limite de 3, executada pelo trigger a cada reserva futura):
```sql
SELECT count(*) FROM reserva WHERE usuario_id = 5 AND status = 'ATIVA' AND lower(periodo) > now();
```

**Índice:** `(usuario_id, lower(periodo)) WHERE status = 'ATIVA'` (parcial).

**Por que:** `usuario_id` não tinha índice nenhum (o PostgreSQL não cria índice para chave estrangeira). Como o trigger roda essa
contagem a cada reserva e mantém a linha do usuário travada enquanto isso, ela precisa ser rápida. O índice é parcial porque
só reservas ativas interessam, e `lower(periodo)` na segunda coluna resolve o "futuras" dentro do próprio índice.

**Antes:**
```
Aggregate  (cost=395.01..395.02 rows=1 width=8) (actual time=0.432..0.432 rows=1 loops=1)
  ->  Seq Scan on reserva  (cost=0.00..394.85 rows=65 width=0) (actual time=0.002..0.431 rows=1 loops=1)
        Filter: ((usuario_id = 5) AND (status = 'ATIVA'::status_reserva) AND (lower(periodo) > now()))
        Rows Removed by Filter: 10970
 Execution Time: 0.437 ms          (Buffers: shared hit=148)
```

**Depois:**
```
Aggregate  (cost=124.72..124.73 rows=1 width=8) (actual time=0.008..0.009 rows=1 loops=1)
  ->  Bitmap Heap Scan on reserva  (cost=4.95..124.56 rows=65 width=0) (actual time=0.006..0.006 rows=1 loops=1)
        Recheck Cond: ((usuario_id = 5) AND (lower(periodo) > now()) AND (status = 'ATIVA'::status_reserva))
        Heap Blocks: exact=1
        ->  Bitmap Index Scan on idx_reserva_usuario_futuras  (cost=0.00..4.94 rows=65 width=0) (actual time=0.004..0.004 rows=1 loops=1)
              Index Cond: ((usuario_id = 5) AND (lower(periodo) > now()))
 Execution Time: 0.017 ms          (Buffers: shared hit=3)
```

**Análise:** Seq Scan nas 148 páginas (10.970 linhas descartadas) vira um acesso a 3 blocos: 0,437 ms para 0,017 ms (cerca de 25x).
Sem o índice o custo cresce linearmente com a tabela inteira; com ele, depende só das reservas do próprio usuário.
Observação: o custo estimado (124) ainda é alto porque o planejador espera 65 linhas e só há 1: a estimativa para
`lower(periodo) > now()` é imprecisa, mas não muda a escolha do plano.

## 4. Por que às vezes o planejador ignora o índice

O planejador compara **custos estimados**; um índice só ganha quando evita ler a maior parte da tabela.

- **Baixa seletividade:** se a consulta devolve a maioria das linhas, ler o índice e depois a tabela é mais caro que varrer a tabela
  sequencialmente. Exemplo real aqui (índice 2 existe, mas é ignorado):
  ```sql
  SELECT count(*) FROM reserva WHERE status = 'ATIVA' AND lower(periodo) > now() - interval '200 days';  -- 95% da tabela
  ```
  Plano escolhido: `Seq Scan` (cost 394, 2,4 ms). Com `SET enable_seqscan = off` ele usa o índice (1,6 ms): neste caso o planejador
  errou a estimativa (3.474 linhas previstas contra 10.421 reais), mas a diferença é ruído numa tabela de 1 MB em cache.
- **Tabela pequena:** com poucas páginas, o Seq Scan é barato e o índice não compensa. Foi o que ocorria com 60 usuários (`Seq Scan on usuario`
  aparece nos planos acima, e está certo).
- **Expressão diferente da indexada:** `WHERE (periodo_inicio AT TIME ZONE 'UTC')::date = ...` ou `dia = ...` com outro fuso não casa com o
  índice 1. A expressão da consulta tem de ser a mesma do `CREATE INDEX`.
- **Índice parcial sem o predicado:** uma consulta sem `status = 'ATIVA'` não pode usar os dois índices, pois eles não contêm as canceladas.
- **Estatísticas velhas:** depois de uma carga grande sem `ANALYZE`, o planejador decide com contagens erradas. Por isso `07_carga.sql` e
  `09_indices.sql` terminam com `ANALYZE reserva`.
- **Coluna fora do prefixo:** um índice `(usuario_id, lower(periodo))` não ajuda uma consulta que filtra só por `lower(periodo)`.
