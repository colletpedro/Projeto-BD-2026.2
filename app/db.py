"""Conexão com o banco: lê o .env da raiz e conecta como app_reservas."""
from pathlib import Path

import psycopg


def ler_env():
    env = {}
    for linha in (Path(__file__).resolve().parent.parent / ".env").read_text().splitlines():
        linha = linha.strip()
        if linha and not linha.startswith("#") and "=" in linha:
            chave, valor = linha.split("=", 1)
            env[chave.strip()] = valor.strip().strip("'\"")
    return env


def conectar():
    env = ler_env()
    # autocommit=True: cada SELECT reservas.funcao(...) é uma transação própria.
    # A function já roda inteira de forma atômica no banco; a app não abre transação.
    return psycopg.connect(
        host="localhost",
        port=env.get("DB_PORT", "5433"),
        dbname="reservas",
        user="app_reservas",
        password=env["APP_SENHA"],
        autocommit=True,
    )
