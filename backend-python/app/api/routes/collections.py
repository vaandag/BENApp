from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import _memory_select, _require_user, _serialize
from app.database import get_db
from app.models.collections import MemoryCollection, MemoryCollectionItem
from app.models.memory import Memory

router = APIRouter()


def _error(status: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"message": message, "code": code})


def _collection_json(row: MemoryCollection, item_count: int) -> dict[str, Any]:
    return {
        "id": row.id,
        "user_id": row.user_id,
        "name": row.name,
        "description": row.description,
        "is_favorite": bool(row.is_favorite),
        "legacy_id": row.legacy_id,
        "created_at": row.created_at.isoformat() if row.created_at else None,
        "updated_at": row.updated_at.isoformat() if row.updated_at else None,
        "item_count": int(item_count),
    }


async def _owned_collection(db: AsyncSession, user_id: int, collection_id: int) -> MemoryCollection:
    row = await db.scalar(
        select(MemoryCollection).where(
            MemoryCollection.id == collection_id,
            MemoryCollection.user_id == user_id,
        )
    )
    if row is None:
        raise _error(404, "Koleksiyon bulunamadı.", "COLLECTION_NOT_FOUND")
    return row


def _validated_fields(payload: dict[str, Any]) -> tuple[str, str | None, bool]:
    name = str(payload.get("name", "")).strip()
    raw_description = payload.get("description")
    description = str(raw_description).strip() if raw_description is not None else ""
    favorite = payload.get("is_favorite", False)
    if not name or len(name) > 80:
        raise _error(422, "Koleksiyon adı 1-80 karakter olmalı.", "INVALID_COLLECTION")
    if len(description) > 500:
        raise _error(422, "Koleksiyon açıklaması en fazla 500 karakter olabilir.", "INVALID_COLLECTION")
    if favorite not in (True, False, 0, 1, "0", "1"):
        raise _error(422, "Koleksiyon favori durumu geçersiz.", "INVALID_COLLECTION")
    return name, description or None, favorite in (True, 1, "1")


@router.get("/collections", tags=["collections"])
async def list_collections(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    rows = (await db.scalars(
        select(MemoryCollection)
        .where(MemoryCollection.user_id == user.id)
        .order_by(MemoryCollection.is_favorite.desc(), MemoryCollection.updated_at.desc(), MemoryCollection.id.desc())
    )).all()
    counts = dict((await db.execute(
        select(MemoryCollectionItem.collection_id, func.count())
        .join(MemoryCollection, MemoryCollection.id == MemoryCollectionItem.collection_id)
        .where(MemoryCollection.user_id == user.id)
        .group_by(MemoryCollectionItem.collection_id)
    )).all())
    return [_collection_json(row, counts.get(row.id, 0)) for row in rows]


@router.post("/collections", tags=["collections"])
async def create_collection(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    name, description, favorite = _validated_fields(payload)
    row = MemoryCollection(user_id=user.id, name=name, description=description, is_favorite=favorite)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"ok": True, "collection": _collection_json(row, 0)}


@router.post("/collections/import", tags=["collections"])
async def import_legacy_collections(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    items = payload.get("collections")
    if not isinstance(items, list) or len(items) > 100:
        raise _error(422, "Koleksiyon aktarım listesi geçersiz.", "INVALID_COLLECTION")

    created = 0
    memberships_added = 0
    now = datetime.now(UTC)
    try:
        for item in items:
            if not isinstance(item, dict):
                raise _error(422, "Koleksiyon aktarım kaydı geçersiz.", "INVALID_COLLECTION")
            legacy_id = str(item.get("legacy_id", "")).strip()
            if not legacy_id or len(legacy_id) > 64:
                raise _error(422, "Eski koleksiyon kimliği geçersiz.", "INVALID_COLLECTION")
            name, description, favorite = _validated_fields(item)
            row = await db.scalar(
                select(MemoryCollection).where(
                    MemoryCollection.user_id == user.id,
                    MemoryCollection.legacy_id == legacy_id,
                )
            )
            if row is None:
                row = MemoryCollection(
                    user_id=user.id,
                    name=name,
                    description=description,
                    is_favorite=favorite,
                    legacy_id=legacy_id,
                )
                db.add(row)
                await db.flush()
                created += 1

            # autoflush is disabled for API sessions: db.get() cannot see
            # pending links added earlier in this same legacy import. Load the
            # persisted membership IDs once, then keep the in-memory set in sync
            # so duplicate numeric/client IDs never schedule the same PK twice.
            existing_memory_ids = set(await db.scalars(
                select(MemoryCollectionItem.memory_id).where(
                    MemoryCollectionItem.collection_id == row.id
                )
            ))
            references = item.get("memory_ids", [])
            if not isinstance(references, list) or len(references) > 500:
                raise _error(422, "Koleksiyon anı listesi geçersiz.", "INVALID_COLLECTION")
            for reference in references:
                if not isinstance(reference, (str, int)):
                    continue
                ref = str(reference).strip()
                if not ref or len(ref) > 160:
                    continue
                condition = Memory.id == int(ref) if ref.isdigit() and int(ref) > 0 else Memory.client_id == ref
                memory = await db.scalar(
                    select(Memory).where(
                        Memory.user_id == user.id,
                        Memory.entry_format == "post",
                        (Memory.expires_at.is_(None) | (Memory.expires_at > now)),
                        condition,
                    ).limit(1)
                )
                if memory is None:
                    continue
                if memory.id in existing_memory_ids:
                    continue
                db.add(MemoryCollectionItem(collection_id=row.id, memory_id=memory.id))
                existing_memory_ids.add(memory.id)
                memberships_added += 1
        await db.commit()
    except Exception:
        await db.rollback()
        raise
    return {"ok": True, "collections_created": created, "memberships_added": memberships_added}


@router.post("/collections/{collection_id:int}", tags=["collections"])
async def update_collection(
    collection_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    row = await _owned_collection(db, user.id, collection_id)
    name, description, favorite = _validated_fields(payload)
    row.name, row.description, row.is_favorite = name, description, favorite
    row.updated_at = datetime.now(UTC)
    await db.commit()
    await db.refresh(row)
    count = int(await db.scalar(
        select(func.count()).select_from(MemoryCollectionItem)
        .where(MemoryCollectionItem.collection_id == row.id)
    ) or 0)
    return {"ok": True, "collection": _collection_json(row, count)}


@router.delete("/collections/{collection_id:int}", tags=["collections"])
async def delete_collection(
    collection_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    row = await _owned_collection(db, user.id, collection_id)
    await db.delete(row)
    await db.commit()
    return {"ok": True}


@router.post("/collections/{collection_id:int}/memories", tags=["collections"])
async def add_collection_memory(
    collection_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await _owned_collection(db, user.id, collection_id)
    reference = str(payload.get("memory_id", "")).strip()
    if not reference or len(reference) > 160:
        raise _error(422, "Anı kimliği gerekli.", "INVALID_COLLECTION")
    condition = Memory.id == int(reference) if reference.isdigit() and int(reference) > 0 else Memory.client_id == reference
    memory = await db.scalar(
        select(Memory).where(
            Memory.user_id == user.id,
            Memory.entry_format == "post",
            (Memory.expires_at.is_(None) | (Memory.expires_at > datetime.now(UTC))),
            condition,
        ).limit(1)
    )
    if memory is None:
        raise _error(404, "Bu anı koleksiyona ekleme yetkin yok veya anı artık erişilebilir değil.", "MEMORY_NOT_FOUND")
    link = await db.get(MemoryCollectionItem, {"collection_id": collection_id, "memory_id": memory.id})
    if link is None:
        db.add(MemoryCollectionItem(collection_id=collection_id, memory_id=memory.id))
    row = await _owned_collection(db, user.id, collection_id)
    row.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.delete("/collections/{collection_id:int}/memories/{memory_id:int}", tags=["collections"])
async def remove_collection_memory(
    collection_id: int,
    memory_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    row = await _owned_collection(db, user.id, collection_id)
    memory = await db.scalar(select(Memory.id).where(Memory.id == memory_id, Memory.user_id == user.id))
    if memory is not None:
        link = await db.get(MemoryCollectionItem, {"collection_id": collection_id, "memory_id": memory_id})
        if link is not None:
            await db.delete(link)
    row.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.get("/collections/{collection_id:int}/memories", tags=["collections"])
async def list_collection_memories(
    collection_id: int,
    limit: int = 50,
    before_id: int = 0,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await _owned_collection(db, user.id, collection_id)
    if not 1 <= limit <= 100 or before_id < 0:
        raise _error(422, "Koleksiyon anı sayfalaması geçersiz.", "INVALID_COLLECTION")
    statement = (
        _memory_select(user.id)
        .join(MemoryCollectionItem, MemoryCollectionItem.memory_id == Memory.id)
        .where(
            MemoryCollectionItem.collection_id == collection_id,
            Memory.user_id == user.id,
            Memory.entry_format == "post",
            (Memory.expires_at.is_(None) | (Memory.expires_at > datetime.now(UTC))),
        )
    )
    if before_id > 0:
        statement = statement.where(Memory.id < before_id)
    rows = (await db.execute(statement.order_by(Memory.id.desc()).limit(limit))).all()
    return [_serialize(row) for row in rows]
