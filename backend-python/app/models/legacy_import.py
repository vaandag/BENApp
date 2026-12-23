from datetime import datetime

from sqlalchemy import BigInteger, DateTime, String, func
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base


class LegacyImportRun(Base):
    """Idempotency and audit record for one offline legacy import snapshot."""

    __tablename__ = "legacy_import_runs"

    source_inventory_sha256: Mapped[str] = mapped_column(String(64), primary_key=True)
    source_schema_sha256: Mapped[str] = mapped_column(String(64), nullable=False)
    contract_sha256: Mapped[str] = mapped_column(String(64), nullable=False)
    source_total_rows: Mapped[int] = mapped_column(BigInteger, nullable=False)
    inserted_rows: Mapped[int] = mapped_column(BigInteger, nullable=False)
    skipped_rows: Mapped[int] = mapped_column(BigInteger, nullable=False)
    imported_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
