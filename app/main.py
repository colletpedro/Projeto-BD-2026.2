"""Aplicação de terminal: só pede dados, chama o banco e mostra o resultado.
Toda regra (conflito, limite, capacidade, horário) é do banco."""
from datetime import date, datetime
from zoneinfo import ZoneInfo

import psycopg

from db import conectar

FUSO = ZoneInfo("America/Fortaleza")


# ---------- entrada: só conversão de formato ----------
def ler_data(texto, padrao=None):
    if not texto.strip() and padrao:
        return padrao
    return datetime.strptime(texto.strip(), "%d/%m/%Y").date()


def ler_hora(texto):
    return datetime.strptime(texto.strip(), "%H:%M").time()


def mostrar_tabela(cabecalho, linhas):
    linhas = [[str(c) for c in l] for l in linhas]
    larg = [max(len(x) for x in col) for col in zip(cabecalho, *linhas)]
    for l in [cabecalho] + linhas:
        print("  ".join(c.ljust(w) for c, w in zip(l, larg)))


def hhmm(ts):
    return ts.astimezone(FUSO).strftime("%H:%M")


def listar_salas(cur):
    cur.execute("SELECT codigo, nome, tipo, capacidade, bloco, recursos "
                "FROM reservas.v_salas ORDER BY codigo")
    mostrar_tabela(["Código", "Nome", "Tipo", "Cap.", "Bloco", "Recursos"],
                   [[*l[:5], l[5] or "-"] for l in cur.fetchall()])


def achar_sala(cur, codigo):
    cur.execute("SELECT sala_id FROM reservas.v_salas WHERE codigo = %s", (codigo.strip().upper(),))
    linha = cur.fetchone()
    if linha is None:
        raise ValueError(f"Sala '{codigo}' não encontrada")
    return linha[0]


# ---------- opções do menu ----------
def agenda(cur):
    listar_salas(cur)
    sala_id = achar_sala(cur, input("\nCódigo da sala: "))
    dia = ler_data(input("Data (dd/mm/aaaa, vazio = hoje): "), date.today())
    cur.execute("SELECT inicio, fim, usuario_nome, qtd_participantes, finalidade "
                "FROM reservas.v_agenda_dia WHERE sala_id = %s AND dia = %s ORDER BY inicio",
                (sala_id, dia))
    linhas = cur.fetchall()
    if not linhas:
        print("Nenhuma reserva nesse dia.")
        return
    mostrar_tabela(["Início", "Fim", "Usuário", "Pessoas", "Finalidade"],
                   [[hhmm(i), hhmm(f), u, q, fin or "-"] for i, f, u, q, fin in linhas])


def criar(cur):
    usuario_id = int(input("Id do usuário: "))
    sala_id = achar_sala(cur, input("Código da sala: "))
    dia = ler_data(input("Data (dd/mm/aaaa): "))
    inicio = datetime.combine(dia, ler_hora(input("Hora início (hh:mm): ")), FUSO)
    fim = datetime.combine(dia, ler_hora(input("Hora fim (hh:mm): ")), FUSO)
    qtd = int(input("Nº de participantes: "))
    finalidade = input("Finalidade: ").strip() or None
    cur.execute("SELECT reservas.criar_reserva(%s, %s, %s, %s, %s, %s)",
                (sala_id, usuario_id, inicio, fim, qtd, finalidade))
    print(f"Reserva criada com id {cur.fetchone()[0]}.")


def cancelar(cur):
    usuario_id = int(input("Id do usuário: "))
    cur.execute("SELECT reserva_id, sala_codigo, inicio, fim FROM reservas.v_reservas_usuario "
                "WHERE usuario_id = %s AND futura AND status = 'ATIVA' ORDER BY inicio",
                (usuario_id,))
    linhas = cur.fetchall()
    if not linhas:
        print("Nenhuma reserva futura ativa.")
        return
    mostrar_tabela(["Id", "Sala", "Data", "Início", "Fim"],
                   [[r, s, i.astimezone(FUSO).strftime("%d/%m/%Y"), hhmm(i), hhmm(f)]
                    for r, s, i, f in linhas])
    reserva_id = int(input("\nId da reserva a cancelar: "))
    motivo = input("Motivo: ").strip() or None
    cur.execute("SELECT reservas.cancelar_reserva(%s, %s, %s)", (reserva_id, usuario_id, motivo))
    print("Reserva cancelada.")


def relatorio(cur):
    texto = input("Mês (mm/aaaa, vazio = mês atual): ").strip()
    mes = date.today().replace(day=1) if not texto else datetime.strptime(texto, "%m/%Y").date()
    cur.execute("SELECT reservas.atualizar_ocupacao()")
    cur.execute("SELECT ranking_no_mes, sala_codigo, horas_reservadas, horas_disponiveis, taxa_ocupacao "
                "FROM reservas.mv_ocupacao_mensal WHERE mes = %s ORDER BY ranking_no_mes, sala_codigo",
                (mes,))
    linhas = cur.fetchall()
    if not linhas:
        print("Sem dados para esse mês.")
        return
    mostrar_tabela(["Rank", "Sala", "Horas reserv.", "Horas disp.", "Ocupação %"], linhas)


OPCOES = {"1": agenda, "2": criar, "3": cancelar, "4": relatorio}


def main():
    with conectar() as conn:
        while True:
            print("\n1) Agenda de uma sala\n2) Criar reserva\n3) Cancelar reserva\n"
                  "4) Relatório de ocupação\n0) Sair")
            try:
                op = input("Opção: ").strip()
            except EOFError:
                break
            if op == "0":
                break
            if op not in OPCOES:
                print("Opção inválida.")
                continue
            try:
                with conn.cursor() as cur:
                    OPCOES[op](cur)
            except psycopg.Error as e:
                print("Erro:", e.diag.message_primary)
                if e.diag.message_hint:
                    print("Dica:", e.diag.message_hint)
            except (ValueError, EOFError) as e:
                print("Entrada inválida:", e)


if __name__ == "__main__":
    main()
