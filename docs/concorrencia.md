# Concorrência: duas sessões disputando o mesmo horário

Objetivo: mostrar que dois usuários **não conseguem reservar o mesmo horário da mesma sala**, mesmo quando as
duas tentativas acontecem ao mesmo tempo. Quem garante isso é o banco (constraint `EXCLUDE`), não a aplicação.

## 1. Roteiro ao vivo (dois terminais)

Forma mais simples: no terminal 1, `./scripts/pessoa.sh A` (Karen reserva a S108 das 9h às 11h e o script pergunta se
confirma ou desiste, mantendo a transação aberta); no terminal 2, `./scripts/pessoa.sh B` (Lucas tenta 10h-12h e fica
esperando). Responda `C` em A → B recebe o erro de conflito; repita e responda `D` → B consegue. O dia é escolhido
sozinho (primeira data livre da S108 a partir de 20 dias), então dá para repetir sem recriar o banco.
Os arquivos SQL estão em `sql/demo/`.

### Versão com comandos SQL digitados

Pré-requisito: `./scripts/reset_db.sh` (banco limpo). Nos dois terminais, na pasta do projeto, conecte como a aplicação
(a senha `APP_SENHA` está no `.env`):

```bash
docker compose exec db psql -h localhost -U app_reservas -d reservas
```

Dados usados (livres no seed): sala id 8 (S108, capacidade 25), usuário 11 (Karen) e usuário 12 (Lucas), daqui a 20 dias.
Os usuários são **diferentes de propósito** (ver seção 4.4).

### Cenário 1: A confirma, B falha

| Passo | Terminal | Comando | Resultado esperado |
|---|---|---|---|
| 0 | A e B | `SELECT date_trunc('day', now()) + interval '20 days' AS dia \gset` | define a variável `dia` |
| 1 | A | `BEGIN;` | |
| 2 | A | `SELECT reservas.criar_reserva(8, 11, :'dia'::timestamptz + interval '9 hours', :'dia'::timestamptz + interval '11 hours', 10);` | retorna um id (reserva criada, **ainda não confirmada**) |
| 3 | B | `BEGIN;` | |
| 4 | B | `SELECT reservas.criar_reserva(8, 12, :'dia'::timestamptz + interval '10 hours', :'dia'::timestamptz + interval '12 hours', 10);` | **trava, sem responder** (espera A) |
| 5 | A | (espere uns segundos com B travado) `COMMIT;` | A confirma |
| 6 | B | (destrava sozinho) | `ERROR: A sala S108 já está reservada nesse horário` + `HINT: Horário ocupado: ... 09:00 a 11:00` |
| 7 | B | `ROLLBACK;` | a transação de B já estava abortada |

### Cenário 2: A desfaz, B consegue

Repita com `interval '21 days'` no passo 0. No passo 5, A executa `ROLLBACK;` em vez de `COMMIT;`.
Resultado: no passo 6, B **recebe um id** (a reserva de A nunca existiu), e B confirma com `COMMIT;`.

### Conferência

Em qualquer terminal: `SELECT sala_codigo, dia, inicio, fim, usuario_nome FROM reservas.v_agenda_dia WHERE sala_codigo = 'S108' AND dia >= current_date + 20;`

## 2. Versão automática: `./scripts/concorrencia.sh`

Recria o banco (sem a carga), abre dois processos `psql` em background como `app_reservas` (B começa cerca de 1 s depois de A),
e roda 3 cenários. Cada linha traz a hora (`clock_timestamp()`), então dá para ver **quanto B esperou**. A saída completa
fica em `docs/evidencias/concorrencia_saida.txt`. A senha vem do `.env` e não é impressa.

### Evidência (saída real)

Cenário 1: A confirma, B falha.
```
--- sessão A ---
21:27:28.072 A: BEGIN
21:27:28.072 A: chamando criar_reserva (sala 8, usuario 11, 9h-11h)
reserva criada, id 18
21:27:28.074 A: criar_reserva terminou
21:27:33.081 A: COMMIT executado
--- sessão B ---
21:27:29.127 B: BEGIN
21:27:29.127 B: chamando criar_reserva (sala 8, usuario 12, 10h-12h)
ERROR:  A sala S108 já está reservada nesse horário
HINT:  Horário ocupado: 27/12/2026 09:00 a 11:00. Escolha outro horário.
21:27:33.083 B: criar_reserva terminou
21:27:33.084 B: COMMIT executado
```
B começou a chamada às 29.127 e só terminou às 33.083, **2 ms depois do COMMIT de A** (33.081): ficou ~4 s esperando.
Em seguida recebeu o erro de conflito já traduzido pela `criar_reserva`.

Cenário 2: A faz ROLLBACK, B consegue.
```
--- sessão A ---
21:27:33.205 A: BEGIN
21:27:33.205 A: chamando criar_reserva (sala 8, usuario 11, 9h-11h)
reserva criada, id 20
21:27:33.207 A: criar_reserva terminou
21:27:38.215 A: ROLLBACK executado
--- sessão B ---
21:27:34.260 B: BEGIN
21:27:34.260 B: chamando criar_reserva (sala 8, usuario 12, 10h-12h)
reserva criada, id 21
21:27:38.217 B: criar_reserva terminou
21:27:38.220 B: COMMIT executado
```
B esperou de 34.260 a 38.217 (2 ms após o ROLLBACK de A) e então **foi aceito** (id 21; o id 20 foi consumido e perdido pelo ROLLBACK).

Cenário 3: mesmo usuário (13), salas diferentes (S107 e S108), sem conflito de sala.
```
--- sessão A ---
21:27:38.379 A: BEGIN
21:27:38.380 A: chamando criar_reserva (sala 7, usuario 13, 9h-11h)
reserva criada, id 22
21:27:38.382 A: criar_reserva terminou
21:27:43.393 A: COMMIT executado
--- sessão B ---
21:27:39.423 B: BEGIN
21:27:39.423 B: chamando criar_reserva (sala 8, usuario 13, 9h-11h)
reserva criada, id 23
21:27:43.397 B: criar_reserva terminou
21:27:43.399 B: COMMIT executado
```
Aqui não há conflito de sala, e mesmo assim B esperou 4 s: foi a trava do usuário (seção 4.4).

Estado final: as agendas contêm só as reservas confirmadas (a de A do cenário 2 não aparece).

## 3. O que cada passo prova

- Passo 4 travado: B **não** recebeu erro na hora. O banco não sabe ainda se a linha de A vai existir, então B espera.
- COMMIT de A: a linha de A passa a valer, B descobre o conflito e falha.
- ROLLBACK de A: a linha some, não há conflito, e B é aceito.

## 4. Explicação

### 4.1 Por que `EXCLUDE` e não um `SELECT` antes do `INSERT`

O padrão "consulta se está livre, depois insere" tem uma janela de corrida: A e B consultam ao mesmo tempo, ambos veem
"livre" (nenhum enxerga a linha não confirmada do outro) e ambos inserem. Só dá para evitar isso com travas explícitas
(`SERIALIZABLE`, `LOCK TABLE`) ou repetindo a verificação em cada ponto de acesso. A constraint
`EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')` faz a checagem **dentro do próprio INSERT**,
de forma atômica, em qualquer isolamento e para qualquer cliente (app, psql, script).

### 4.2 O que B espera

Ao inserir, o PostgreSQL procura no índice GiST do `EXCLUDE` períodos que se sobreponham na mesma sala. Ele encontra a entrada
de A, que existe no índice mas **ainda não foi confirmada**. Nesse caso B não decide sozinho: espera a transação de A terminar
(bloqueio sobre o ID da transação de A, não sobre a tabela inteira; reservas de outras salas não são afetadas).

### 4.3 COMMIT x ROLLBACK

- `COMMIT` de A: a linha vira definitiva, B reavalia, vê a sobreposição e recebe `exclusion_violation`, que a `criar_reserva`
  traduz em "A sala S108 já está reservada nesse horário".
- `ROLLBACK` de A: a linha é descartada, B reavalia, não há mais conflito e o INSERT conclui.

### 4.4 O caso do mesmo usuário

Se A e B usassem o **mesmo usuário**, a espera de B poderia vir de outro lugar: o trigger do limite de 3 reservas faz
`SELECT ... FROM usuario WHERE id = ... FOR NO KEY UPDATE` antes de contar. Essa trava existe para que duas reservas simultâneas
do mesmo usuário se enfileirem: a segunda só conta depois que a primeira terminou e enxerga a primeira. Sem ela, um usuário
com 2 reservas poderia criar duas ao mesmo tempo, ambas contariam 2 e passariam, resultando em 4 (furando o limite de 3).
O cenário 3 mostra isso: B espera por A mesmo em salas diferentes, e só depois conta as reservas do usuário.
Para provar o `EXCLUDE` sem essa interferência, os cenários 1 e 2 usam usuários diferentes: a espera ali só pode vir do índice.
`FOR NO KEY UPDATE` foi escolhido porque não bloqueia o `FOR KEY SHARE` que a chave estrangeira toma na linha do usuário
(a própria inserção da reserva), evitando que a trava atrapalhe o INSERT de quem a detém.
