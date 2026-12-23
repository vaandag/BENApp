"""Add V369 BEN Clan, event, mission and member schemas.

Revision ID: 0012_clans
Revises: 0011_account_deletion
"""
from alembic import op
import sqlalchemy as sa

revision = "0012_clans"
down_revision = "0011_account_deletion"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "clans",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("owner_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("name", sa.String(length=40), nullable=False),
        sa.Column("description", sa.String(length=300), nullable=False, server_default=""),
        sa.Column("category", sa.String(length=32), nullable=False, server_default="Genel"),
        sa.Column("join_policy", sa.String(length=16), nullable=False, server_default="open"),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="active"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("join_policy IN ('open','approval')", name="ck_clans_join_policy"),
        sa.CheckConstraint("status IN ('active','closed')", name="ck_clans_status"),
    )
    op.create_index("ix_clans_owner_status", "clans", ["owner_id", "status"])
    op.create_index("ix_clans_category_status", "clans", ["category", "status", "created_at"])

    op.create_table(
        "clan_members",
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("role", sa.String(length=12), nullable=False, server_default="member"),
        sa.Column("status", sa.String(length=12), nullable=False, server_default="active"),
        sa.Column("joined_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("role IN ('owner','admin','member')", name="ck_clan_members_role"),
        sa.CheckConstraint("status IN ('active','pending')", name="ck_clan_members_status"),
    )
    op.create_index("ix_clan_members_user_status", "clan_members", ["user_id", "status", "clan_id"])
    op.create_index("ix_clan_members_clan_status_role", "clan_members", ["clan_id", "status", "role"])

    op.create_table(
        "clan_messages",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("body", sa.String(length=1000), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
    )
    op.create_index("ix_clan_messages_clan_id", "clan_messages", ["clan_id", "id"])
    op.create_index("ix_clan_messages_user_id", "clan_messages", ["user_id"])

    op.create_table(
        "clan_events",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), nullable=False),
        sa.Column("created_by", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(length=70), nullable=False),
        sa.Column("description", sa.String(length=500), nullable=False, server_default=""),
        sa.Column("location_name", sa.String(length=140), nullable=False),
        sa.Column("latitude", sa.Float(), nullable=False),
        sa.Column("longitude", sa.Float(), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("capacity", sa.Integer(), nullable=True),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="active"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("latitude BETWEEN -90 AND 90", name="ck_clan_events_latitude"),
        sa.CheckConstraint("longitude BETWEEN -180 AND 180", name="ck_clan_events_longitude"),
        sa.CheckConstraint("capacity IS NULL OR capacity BETWEEN 2 AND 500", name="ck_clan_events_capacity"),
        sa.CheckConstraint("status IN ('active','cancelled')", name="ck_clan_events_status"),
        sa.CheckConstraint("ends_at > starts_at", name="ck_clan_events_dates"),
    )
    op.create_index("ix_clan_events_clan_status_start", "clan_events", ["clan_id", "status", "starts_at"])
    op.create_index("ix_clan_events_map_active_location", "clan_events", ["latitude", "longitude", "ends_at", "id"])

    op.create_table(
        "clan_event_attendees",
        sa.Column("event_id", sa.Integer(), sa.ForeignKey("clan_events.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("joined_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("status IN ('going','interested','attended')", name="ck_clan_event_attendees_status"),
    )
    op.create_index("ix_clan_event_attendees_clan_status", "clan_event_attendees", ["clan_id", "status", "event_id"])

    op.create_table(
        "clan_missions",
        sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), nullable=False),
        sa.Column("created_by", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(length=70), nullable=False),
        sa.Column("description", sa.String(length=500), nullable=False, server_default=""),
        sa.Column("target_count", sa.Integer(), nullable=False),
        sa.Column("location_name", sa.String(length=140), nullable=True),
        sa.Column("latitude", sa.Float(), nullable=True),
        sa.Column("longitude", sa.Float(), nullable=True),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False, server_default="active"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint("target_count BETWEEN 2 AND 500", name="ck_clan_missions_target_count"),
        sa.CheckConstraint("status IN ('active','completed','cancelled','expired')", name="ck_clan_missions_status"),
        sa.CheckConstraint("(latitude IS NULL AND longitude IS NULL) OR (latitude IS NOT NULL AND longitude IS NOT NULL)", name="ck_clan_missions_coordinates_pair"),
        sa.CheckConstraint("latitude IS NULL OR latitude BETWEEN -90 AND 90", name="ck_clan_missions_latitude"),
        sa.CheckConstraint("longitude IS NULL OR longitude BETWEEN -180 AND 180", name="ck_clan_missions_longitude"),
    )
    op.create_index("ix_clan_missions_clan_status_end", "clan_missions", ["clan_id", "status", "ends_at"])

    op.create_table(
        "clan_mission_contributions",
        sa.Column("mission_id", sa.Integer(), sa.ForeignKey("clan_missions.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("clan_id", sa.Integer(), sa.ForeignKey("clans.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint("mission_id", "user_id", name="uq_clan_mission_contribution_member"),
    )
    op.create_index("ix_clan_mission_contributions_clan", "clan_mission_contributions", ["clan_id", "user_id"])


def downgrade() -> None:
    op.drop_index("ix_clan_mission_contributions_clan", table_name="clan_mission_contributions")
    op.drop_table("clan_mission_contributions")
    op.drop_index("ix_clan_missions_clan_status_end", table_name="clan_missions")
    op.drop_table("clan_missions")
    op.drop_index("ix_clan_event_attendees_clan_status", table_name="clan_event_attendees")
    op.drop_table("clan_event_attendees")
    op.drop_index("ix_clan_events_map_active_location", table_name="clan_events")
    op.drop_index("ix_clan_events_clan_status_start", table_name="clan_events")
    op.drop_table("clan_events")
    op.drop_index("ix_clan_messages_user_id", table_name="clan_messages")
    op.drop_index("ix_clan_messages_clan_id", table_name="clan_messages")
    op.drop_table("clan_messages")
    op.drop_index("ix_clan_members_clan_status_role", table_name="clan_members")
    op.drop_index("ix_clan_members_user_status", table_name="clan_members")
    op.drop_table("clan_members")
    op.drop_index("ix_clans_category_status", table_name="clans")
    op.drop_index("ix_clans_owner_status", table_name="clans")
    op.drop_table("clans")
