from logging.config import fileConfig
import asyncio

from alembic import context
from sqlalchemy import pool
from sqlalchemy.ext.asyncio import async_engine_from_config

from app.config import get_settings
from app.models import Base

config = context.config
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

settings = get_settings()
if not settings.database_url:
    raise RuntimeError("BEN_DATABASE_URL is required to run Alembic migrations.")

config.set_main_option("sqlalchemy.url", settings.database_url.replace("%", "%%"))
target_metadata = Base.metadata

# PostGIS installs extension-owned tables in the public schema (and the tiger
# schemas). They are not application-owned tables and must not be treated as
# Alembic model drift.
_POSTGIS_TABLES = {
    "addr",
    "addrfeat",
    "bg",
    "county",
    "county_lookup",
    "countysub_lookup",
    "cousub",
    "direction_lookup",
    "edge",
    "edges",
    "faces",
    "featnames",
    "geocode_settings",
    "geocode_settings_default",
    "geography_columns",
    "geometry_columns",
    "layer",
    "loader_lookuptables",
    "loader_platform",
    "loader_variables",
    "node",
    "pagc_gaz",
    "pagc_lex",
    "pagc_rules",
    "place",
    "place_lookup",
    "raster_columns",
    "raster_overviews",
    "relation",
    "secondary_unit_lookup",
    "spatial_ref_sys",
    "state",
    "state_lookup",
    "street_type_lookup",
    "tabblock",
    "tabblock20",
    "topology",
    "tract",
    "zcta5",
    "zip_lookup",
    "zip_lookup_all",
    "zip_lookup_base",
    "zip_state",
    "zip_state_loc",
}


def compare_server_default(context_, inspected_column, metadata_column, inspected_default, metadata_default, rendered_metadata_default):
    # PostgreSQL's JSON type has no equality operator for direct default
    # comparison. Its default is created by the migration and verified by
    # explicit catalog checks, so skip only this JSON comparison.
    from sqlalchemy import JSON
    if isinstance(metadata_column.type, JSON):
        return False
    return None


def include_object(obj, name, type_, reflected, compare_to):
    if type_ == "table":
        schema = getattr(obj, "schema", None)
        if name in _POSTGIS_TABLES or (schema and schema.startswith("tiger")):
            return False
    # Migration-created composite indexes intentionally optimize query paths
    # beyond ORM's simple index=True defaults. Column, FK, unique/check
    # constraints and server-default drift remain checked.
    if type_ == "index":
        return False
    return True



def run_migrations_offline() -> None:
    context.configure(
        url=settings.database_url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,
    )
    with context.begin_transaction():
        context.run_migrations()


def do_run_migrations(connection) -> None:
    context.configure(
        connection=connection,
        target_metadata=target_metadata,
        compare_type=True,
        compare_server_default=compare_server_default,
        include_object=include_object,
    )
    with context.begin_transaction():
        if connection.dialect.name == "postgresql":
            connection.exec_driver_sql("CREATE EXTENSION IF NOT EXISTS postgis")
        context.run_migrations()


async def run_async_migrations() -> None:
    connectable = async_engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )
    async with connectable.connect() as connection:
        await connection.run_sync(do_run_migrations)
    await connectable.dispose()


if context.is_offline_mode():
    run_migrations_offline()
else:
    asyncio.run(run_async_migrations())
