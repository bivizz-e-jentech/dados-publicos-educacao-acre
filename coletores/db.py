import os
from functools import lru_cache

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine


@lru_cache(maxsize=None)
def engine(banco: str | None = None) -> Engine:
    """Conexao com o PostgreSQL do projeto (padrao: o banco PG_DB, dados publicos).

    Dentro do Docker usa o nome do servico (dados-postgres:5432);
    fora dele (ex.: rodando no notebook com tunel) usa localhost:PG_PORT.
    `banco` troca so o nome do banco, no mesmo servidor e com o mesmo usuario.
    """
    host = os.getenv("PG_HOST", "localhost")
    porta = os.getenv("PG_PORT_INTERNA") or os.getenv("PG_PORT", "5434")
    url = (
        f"postgresql+psycopg://{os.environ['PG_USER']}:{os.environ['PG_PASSWORD']}"
        f"@{host}:{porta}/{banco or os.environ['PG_DB']}"
    )
    return create_engine(url, pool_pre_ping=True)

