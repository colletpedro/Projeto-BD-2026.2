-- 06_seed.sql: dados de demonstração. Roda como postgres.
-- Os ids são gerados pelo identity; as referências usam código/e-mail.
SET search_path = reservas;

INSERT INTO recurso (nome, descricao) VALUES
  ('Projetor',          'Projetor multimídia HDMI'),
  ('Quadro branco',     'Quadro branco com marcadores'),
  ('Ar-condicionado',   'Split de 24.000 BTUs'),
  ('Computador',        'Desktop com acesso à rede da instituição'),
  ('Osciloscópio',      'Osciloscópio digital de 100 MHz'),
  ('Capela de exaustão','Capela para manipulação de reagentes'),
  ('Sistema de som',    'Caixas de som e microfones'),
  ('Kit de robótica',   'Kit de montagem com microcontroladores');

INSERT INTO sala (codigo, nome, tipo, capacidade, bloco, ativa) VALUES
  ('S101',     'Sala 101',                          'SALA',        40, 'A', true),
  ('S102',     'Sala 102',                          'SALA',        40, 'A', true),
  ('S103',     'Sala 103',                          'SALA',        30, 'A', true),
  ('S104',     'Sala 104',                          'SALA',        20, 'A', true),
  ('S105',     'Sala 105',                          'SALA',        30, 'B', true),
  ('S106',     'Sala 106',                          'SALA',        50, 'B', true),
  ('S107',     'Sala 107',                          'SALA',        25, 'B', true),
  ('S108',     'Sala 108',                          'SALA',        25, 'B', true),
  ('S109',     'Sala 109',                          'SALA',        60, 'B', true),
  ('S110',     'Sala 110 (em reforma)',             'SALA',        30, 'B', false),
  ('LAB-INF1', 'Laboratório de Informática 1',      'LABORATORIO', 30, 'C', true),
  ('LAB-INF2', 'Laboratório de Informática 2',      'LABORATORIO', 30, 'C', true),
  ('LAB-INF3', 'Laboratório de Informática 3',      'LABORATORIO', 25, 'C', true),
  ('LAB-RED',  'Laboratório de Redes',              'LABORATORIO', 24, 'C', true),
  ('LAB-FIS',  'Laboratório de Física',             'LABORATORIO', 20, 'D', true),
  ('LAB-QUI',  'Laboratório de Química',            'LABORATORIO', 20, 'D', true),
  ('LAB-BIO',  'Laboratório de Biologia',           'LABORATORIO', 20, 'D', true),
  ('LAB-ELE',  'Laboratório de Eletrônica',         'LABORATORIO', 16, 'D', true),
  ('LAB-ROB',  'Laboratório de Robótica',           'LABORATORIO', 15, 'D', true),
  ('AUD-01',   'Auditório Central',                 'AUDITORIO',  200, 'E', true);

-- Vínculos sala x recurso (por código da sala e nome do recurso).
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id, v.qtd
  FROM (VALUES
    ('S101','Projetor',1),('S101','Quadro branco',2),('S101','Ar-condicionado',2),
    ('S102','Projetor',1),('S102','Quadro branco',2),('S102','Ar-condicionado',2),
    ('S103','Projetor',1),('S103','Quadro branco',1),
    ('S104','Quadro branco',1),('S104','Ar-condicionado',1),
    ('S105','Projetor',1),('S105','Quadro branco',1),
    ('S106','Projetor',2),('S106','Quadro branco',2),('S106','Ar-condicionado',3),
    ('S107','Quadro branco',1),
    ('S108','Projetor',1),('S108','Quadro branco',1),
    ('S109','Projetor',2),('S109','Quadro branco',2),('S109','Ar-condicionado',3),
    ('LAB-INF1','Computador',30),('LAB-INF1','Projetor',1),('LAB-INF1','Ar-condicionado',2),
    ('LAB-INF2','Computador',30),('LAB-INF2','Projetor',1),('LAB-INF2','Ar-condicionado',2),
    ('LAB-INF3','Computador',25),('LAB-INF3','Ar-condicionado',2),
    ('LAB-RED','Computador',12),('LAB-RED','Projetor',1),
    ('LAB-FIS','Quadro branco',1),('LAB-FIS','Osciloscópio',4),
    ('LAB-QUI','Capela de exaustão',2),('LAB-QUI','Quadro branco',1),
    ('LAB-BIO','Quadro branco',1),('LAB-BIO','Projetor',1),
    ('LAB-ELE','Osciloscópio',8),('LAB-ELE','Computador',4),
    ('LAB-ROB','Kit de robótica',8),('LAB-ROB','Computador',4),
    ('AUD-01','Projetor',2),('AUD-01','Sistema de som',1),('AUD-01','Ar-condicionado',6)
  ) AS v(codigo, recurso, qtd)
  JOIN sala s    ON s.codigo = v.codigo
  JOIN recurso r ON r.nome   = v.recurso;

-- 60 usuários. O primeiro (id 1) é o aluno da demonstração.
INSERT INTO usuario (nome, email, perfil) VALUES
  ('Ana',                      'ana.souza@exemplo.edu.br',        'ALUNO'),
  ('Bruno',                    'bruno.lima@exemplo.edu.br',       'ALUNO'),
  ('Camila',                   'camila.alves@exemplo.edu.br',     'ALUNO'),
  ('Daniel',                   'daniel.costa@exemplo.edu.br',     'ALUNO'),
  ('Eduarda',                  'eduarda.rocha@exemplo.edu.br',    'ALUNO'),
  ('Felipe',                   'felipe.santos@exemplo.edu.br',    'ALUNO'),
  ('Gabriela',                 'gabriela.pinto@exemplo.edu.br',   'ALUNO'),
  ('Heitor',                   'heitor.dias@exemplo.edu.br',      'ALUNO'),
  ('Isabela',                  'isabela.mendes@exemplo.edu.br',   'ALUNO'),
  ('João',                     'joao.carvalho@exemplo.edu.br',    'ALUNO'),
  ('Karen',                    'karen.barbosa@exemplo.edu.br',    'ALUNO'),
  ('Lucas',                    'lucas.teixeira@exemplo.edu.br',   'ALUNO'),
  ('Mariana',                  'mariana.cardoso@exemplo.edu.br',  'ALUNO'),
  ('Nicolas',                  'nicolas.correia@exemplo.edu.br',  'ALUNO'),
  ('Olívia',                   'olivia.machado@exemplo.edu.br',   'ALUNO'),
  ('Paulo',                    'paulo.monteiro@exemplo.edu.br',   'ALUNO'),
  ('Rafaela',                  'rafaela.lopes@exemplo.edu.br',    'ALUNO'),
  ('Samuel',                   'samuel.azevedo@exemplo.edu.br',   'ALUNO'),
  ('Tatiane',                  'tatiane.melo@exemplo.edu.br',     'ALUNO'),
  ('Vinícius',                 'vinicius.ramos@exemplo.edu.br',   'ALUNO'),
  ('Yasmin',                   'yasmin.fontes@exemplo.edu.br',    'ALUNO'),
  ('Arthur',                   'arthur.bezerra@exemplo.edu.br',   'ALUNO'),
  ('Beatriz',                  'beatriz.leite@exemplo.edu.br',    'ALUNO'),
  ('Caio',                     'caio.viana@exemplo.edu.br',       'ALUNO'),
  ('Diana',                    'diana.maia@exemplo.edu.br',       'ALUNO'),
  ('Enzo',                     'enzo.barros@exemplo.edu.br',      'ALUNO'),
  ('Fernanda',                 'fernanda.coelho@exemplo.edu.br',  'ALUNO'),
  ('Gustavo',                  'gustavo.siqueira@exemplo.edu.br', 'ALUNO'),
  ('Helena',                   'helena.paiva@exemplo.edu.br',     'ALUNO'),
  ('Igor',                     'igor.nascimento@exemplo.edu.br',  'ALUNO'),
  ('Juliana',                  'juliana.farias@exemplo.edu.br',   'ALUNO'),
  ('Kauã',                     'kaua.reis@exemplo.edu.br',        'ALUNO'),
  ('Larissa',                  'larissa.cunha@exemplo.edu.br',    'ALUNO'),
  ('Mateus',                   'mateus.furtado@exemplo.edu.br',   'ALUNO'),
  ('Natália',                  'natalia.oliveira@exemplo.edu.br', 'ALUNO'),
  ('Otávio',                   'otavio.matos@exemplo.edu.br',     'ALUNO'),
  ('Priscila',                 'priscila.arruda@exemplo.edu.br',  'ALUNO'),
  ('Rodrigo',                  'rodrigo.esteves@exemplo.edu.br',  'ALUNO'),
  ('Sofia',                    'sofia.prado@exemplo.edu.br',      'ALUNO'),
  ('Thiago',                   'thiago.neto@exemplo.edu.br',      'ALUNO'),
  ('Valentina',                 'valentina.salgado@exemplo.edu.br','ALUNO'),
  ('Wesley',                   'wesley.braga@exemplo.edu.br',     'ALUNO'),
  ('Alice',                    'alice.guedes@exemplo.edu.br',     'ALUNO'),
  ('Bernardo',                 'bernardo.sales@exemplo.edu.br',   'ALUNO'),
  ('Clara',                    'clara.bandeira@exemplo.edu.br',   'ALUNO'),
  ('Davi',                     'davi.moura@exemplo.edu.br',       'ALUNO'),
  ('Elisa',                    'elisa.pinheiro@exemplo.edu.br',   'ALUNO'),
  ('Francisco',                'francisco.rangel@exemplo.edu.br', 'ALUNO'),
  ('Giovana',                  'giovana.veras@exemplo.edu.br',    'ALUNO'),
  ('Henrique',                 'henrique.cabral@exemplo.edu.br',  'ALUNO'),
  ('Ingrid',                   'ingrid.lima@exemplo.edu.br',      'ALUNO'),
  ('Marcos',                   'marcos.pires@exemplo.edu.br',     'PROFESSOR'),
  ('Luciana',                  'luciana.aragao@exemplo.edu.br',   'PROFESSOR'),
  ('Roberto',                  'roberto.fernandes@exemplo.edu.br','PROFESSOR'),
  ('Sandra',                   'sandra.teles@exemplo.edu.br',     'PROFESSOR'),
  ('Alexandre',                'alexandre.moreira@exemplo.edu.br','PROFESSOR'),
  ('Patrícia',                 'patricia.rufino@exemplo.edu.br',  'PROFESSOR'),
  ('Cláudio',                  'claudio.bastos@exemplo.edu.br',   'SERVIDOR'),
  ('Verônica',                 'veronica.cavalcanti@exemplo.edu.br','SERVIDOR'),
  ('José',                     'jose.alencar@exemplo.edu.br',     'SERVIDOR');

-- Reservas futuras (dias à frente, hora de início, duração em horas), contadas a partir de uma
-- data-base FIXA, 09/12/2026 (dia da apresentação): assim "1 dia à frente" é sempre 10/12/2026,
-- seja qual for o dia em que o reset rodar. (Depois dessa data elas ficariam no passado.)
-- Todas dentro de 08-22h, até 4h e dentro da capacidade; no máximo 3 por usuário.
-- O INSERT passa pelo trigger, então os dados também são validados pelas regras.
INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, finalidade)
SELECT s.id, u.id,
       tstzrange(timestamptz '2026-12-09 00:00 America/Fortaleza' + make_interval(days => v.dias, hours => v.hora),
                 timestamptz '2026-12-09 00:00 America/Fortaleza' + make_interval(days => v.dias, hours => v.hora + v.dur), '[)'),
       v.qtd, v.finalidade
  FROM (VALUES
    ('ana.souza',         'LAB-INF1',  1,  9, 2,  20, 'Estudo para a prova de Banco de Dados'),
    ('ana.souza',         'S103',      3, 14, 2,   8, 'Reunião do grupo de TCC'),
    ('bruno.lima',        'S101',      1,  8, 2,  30, 'Monitoria de Cálculo I'),
    ('camila.alves',      'AUD-01',    2, 19, 3, 150, 'Palestra de recepção dos calouros'),
    ('daniel.costa',      'LAB-FIS',   2, 14, 3,  15, 'Experimento de óptica'),
    ('eduarda.rocha',     'S104',      2, 16, 2,  12, 'Ensaio de apresentação'),
    ('felipe.santos',     'LAB-ROB',   6, 15, 4,  12, 'Montagem do robô para a competição'),
    ('gabriela.pinto',    'S105',      4, 18, 2,  25, 'Reunião do centro acadêmico'),
    ('heitor.dias',       'LAB-ELE',   3, 10, 2,  10, 'Prática de circuitos'),
    ('isabela.mendes',    'LAB-BIO',   5, 10, 2,  15, 'Observação de lâminas'),
    ('joao.carvalho',     'S107',      9, 14, 1,   5, 'Estudo em grupo'),
    ('marcos.pires',      'S102',      1, 10, 4,  35, 'Aula de reposição de Algoritmos'),
    ('marcos.pires',      'LAB-INF2',  4,  8, 4,  28, 'Prova prática de Programação'),
    ('luciana.aragao',    'LAB-QUI',   3,  9, 3,  18, 'Aula prática de Química Orgânica'),
    ('roberto.fernandes', 'LAB-RED',   5, 13, 3,  20, 'Aula prática de Redes de Computadores'),
    ('sandra.teles',      'S106',      7,  9, 4,  40, 'Aula de Cálculo II'),
    ('claudio.bastos',    'AUD-01',    8,  9, 4, 180, 'Semana de Tecnologia')
  ) AS v(email_prefixo, sala, dias, hora, dur, qtd, finalidade)
  JOIN usuario u ON u.email = v.email_prefixo || '@exemplo.edu.br'
  JOIN sala s    ON s.codigo = v.sala;
