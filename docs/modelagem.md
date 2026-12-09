# Modelagem — Sistema de Reserva de Salas e Laboratórios

## 1. DER conceitual

```mermaid
erDiagram
    USUARIO ||--o{ RESERVA : "faz"
    SALA ||--o{ RESERVA : "é reservada em"
    SALA ||--o{ SALA_RECURSO : "possui"
    RECURSO ||--o{ SALA_RECURSO : "equipa"
    RESERVA ||--|{ LOG_RESERVA : "gera auditoria"
```

- Um usuário faz zero ou muitas reservas; cada reserva é de um único usuário.
- Uma sala recebe zero ou muitas reservas; cada reserva é de uma única sala.
- Sala e recurso têm relação N:N, resolvida pela entidade associativa `SALA_RECURSO` (que guarda a quantidade).
- Toda reserva gera ao menos um registro de auditoria (o INSERT).

## 2. DER lógico

```mermaid
erDiagram
    usuario {
        integer id PK
        text nome
        email_t email UK
        perfil_usuario perfil
        boolean ativo
        timestamptz criado_em
    }
    sala {
        integer id PK
        text codigo UK
        text nome
        tipo_sala tipo
        integer capacidade
        text bloco
        boolean ativa
    }
    recurso {
        integer id PK
        text nome UK
        text descricao
    }
    sala_recurso {
        integer sala_id PK, FK
        integer recurso_id PK, FK
        integer quantidade
    }
    reserva {
        integer id PK
        integer sala_id FK
        integer usuario_id FK
        tstzrange periodo
        integer qtd_participantes
        text finalidade
        status_reserva status
        timestamptz criada_em
        timestamptz cancelada_em
        text motivo_cancelamento
    }
    log_reserva {
        integer id PK
        integer reserva_id FK
        text operacao
        jsonb dados_antigos
        jsonb dados_novos
        text usuario_banco
        timestamptz registrado_em
    }
    usuario ||--o{ reserva : "usuario_id"
    sala ||--o{ reserva : "sala_id"
    sala ||--o{ sala_recurso : "sala_id"
    recurso ||--o{ sala_recurso : "recurso_id"
    reserva ||--|{ log_reserva : "reserva_id"
```

## 3. Justificativa da 3FN

**1FN (atributos atômicos, sem grupos repetidos).** Nenhuma coluna guarda lista. Os recursos de uma sala
não ficam num campo "projetor, quadro": viram linhas em `sala_recurso`. O `periodo` (`tstzrange`) é um valor
atômico do domínio "intervalo de tempo": é um só valor, com operadores próprios (`&&`, `*`, `lower`, `upper`),
e não dois campos escondidos num só.

**2FN (sem dependência parcial da chave).** Cinco tabelas têm PK simples (`id`), então não há como depender
de parte da chave. Em `sala_recurso`, a PK é composta `(sala_id, recurso_id)` e `quantidade` depende da chave
inteira: é "quantos daquele recurso naquela sala"; não depende só da sala nem só do recurso.

**3FN (sem dependência transitiva).** Todo atributo não-chave depende só da chave, de nada além dela:

| Tabela | Por que está em 3FN |
|---|---|
| `usuario` | `nome`, `email`, `perfil`, `ativo` descrevem o usuário. Nada determina outro atributo não-chave. |
| `sala` | `codigo`, `nome`, `tipo`, `capacidade`, `bloco`, `ativa` descrevem a sala. |
| `recurso` | `nome` e `descricao` descrevem o recurso. |
| `sala_recurso` | Só `quantidade`, dependente da chave inteira. |
| `reserva` | Guarda só `sala_id` e `usuario_id`. Nome da sala, capacidade e nome do usuário **não** estão aqui: seriam dependências transitivas (`id → sala_id → nome`). Vêm por JOIN. `cancelada_em` e `motivo_cancelamento` dependem da reserva (do fato de ter sido cancelada). |
| `log_reserva` | Ver abaixo. |

**`log_reserva` e o JSONB.** O log guarda uma cópia da linha (`dados_antigos`/`dados_novos` em JSONB). Isso
parece redundância, mas é auditoria: um registro histórico imutável de "como a reserva estava naquele
momento". Ele não é dado operacional. Se a reserva mudar depois, o log deve continuar mostrando o valor antigo;
por isso a cópia **não** deve acompanhar a tabela original (atualizá-la seria falsificar o histórico). A 3FN se
aplica ao modelo operacional (`usuario`, `sala`, `recurso`, `sala_recurso`, `reserva`), que continua sem redundância.
O log é um anexo de auditoria, fora dessa normalização.

## 4. Justificativa dos ON DELETE

| FK | ON DELETE | Por quê |
|---|---|---|
| `reserva.sala_id → sala` | RESTRICT | Reservas são histórico. Uma sala com reservas é desativada (`ativa = false`), nunca apagada. |
| `reserva.usuario_id → usuario` | RESTRICT | Mesma lógica: usuário com reservas é desativado (`ativo = false`). |
| `log_reserva.reserva_id → reserva` | RESTRICT | Reservas nunca são apagadas (cancelar só muda o status), e a auditoria não pode sumir. |
| `sala_recurso.sala_id → sala` | CASCADE | O vínculo não tem sentido sem a sala; apagar a sala leva os vínculos junto. |
| `sala_recurso.recurso_id → recurso` | RESTRICT | Não se apaga um tipo de recurso que ainda está instalado em salas. |

## 5. Constraints e o que garantem

| Tipo | Onde | O que garante |
|---|---|---|
| PK | `id` (identity) em `usuario`, `sala`, `recurso`, `reserva`, `log_reserva` | Cada linha é identificável e única. |
| PK composta | `sala_recurso (sala_id, recurso_id)` | Um recurso aparece no máximo uma vez por sala. |
| FK | `reserva.sala_id`, `reserva.usuario_id`, `sala_recurso.sala_id`, `sala_recurso.recurso_id`, `log_reserva.reserva_id` | Não existe reserva de sala/usuário inexistente, nem vínculo ou log órfão. |
| UNIQUE | `usuario.email`, `sala.codigo`, `recurso.nome` | Sem e-mail, código de sala ou recurso repetidos. |
| NOT NULL | colunas obrigatórias (nome, e-mail, perfil, código, tipo, capacidade, `periodo`, `status`, `qtd_participantes` etc.) | Dados essenciais sempre presentes. Só `descricao`, `finalidade`, `cancelada_em`, `motivo_cancelamento` e `dados_antigos` são opcionais. |
| CHECK | `sala.capacidade > 0`; `sala_recurso.quantidade > 0`; `reserva.qtd_participantes > 0` | Sem quantidades zero ou negativas. |
| CHECK | `reserva.ck_periodo_valido` | Período não vazio, com início e fim definidos, sempre no formato `[)` (início incluso, fim excluso). |
| CHECK | `reserva.ck_cancelamento_coerente` | `status = 'CANCELADA'` se e somente se `cancelada_em` está preenchida. |
| CHECK | `log_reserva.operacao IN ('INSERT','UPDATE','CANCELAMENTO')` | Só operações conhecidas no log. |
| DOMAIN | `email_t` (`text` com CHECK de formato) | E-mail com formato válido, reutilizável em qualquer coluna. |
| ENUM | `status_reserva` (ATIVA, CANCELADA); `tipo_sala` (SALA, LABORATORIO, AUDITORIO); `perfil_usuario` (ALUNO, PROFESSOR, SERVIDOR) | Só valores permitidos nessas colunas. |
| EXCLUDE | `reserva.sem_conflito`: `gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')` | Duas reservas ativas da mesma sala nunca se sobrepõem no tempo, mesmo com acessos simultâneos. Cancelada libera o horário. |

As regras que dependem de outras tabelas (capacidade da sala, duração máxima de 4 h, horário 08h–22h,
limite de 3 reservas futuras por usuário, sala/usuário ativos) ficam no trigger `trg_reserva_regras`,
pois um CHECK não consulta outra tabela.
