"""请求与响应模型。字段名与客户端 `SyncApiClient` 严格对应。"""

from __future__ import annotations

from typing import Optional

from pydantic import BaseModel, Field


class AccountStatus(BaseModel):
    initialized: bool
    salt_b64: Optional[str] = None


class AccountInitRequest(BaseModel):
    salt_b64: str = Field(min_length=8, max_length=128)
    kcv_b64: str = Field(min_length=8, max_length=128)


class VerifyRequest(BaseModel):
    kcv_b64: str = Field(min_length=8, max_length=128)


class VerifyResponse(BaseModel):
    matched: bool


class PushRecord(BaseModel):
    record_id: str = Field(min_length=1, max_length=64)
    base_server_seq: int = Field(ge=0)
    schema_version: int = Field(ge=1)
    ciphertext_b64: str = Field(min_length=1)
    nonce_b64: str = Field(min_length=1)
    updated_at: int = Field(ge=0)
    device_id: str = Field(min_length=1, max_length=64)
    deleted: bool = False


class PushRequest(BaseModel):
    records: list[PushRecord]


class WireRecord(BaseModel):
    server_seq: int
    record_id: str
    schema_version: int
    ciphertext_b64: str
    nonce_b64: str
    updated_at: int
    device_id: str
    deleted: bool


class AcceptedRecord(BaseModel):
    record_id: str
    server_seq: int


class ConflictRecord(BaseModel):
    record_id: str
    server: WireRecord


class PushResponse(BaseModel):
    accepted: list[AcceptedRecord]
    conflicts: list[ConflictRecord]
    server_seq: int


class PullResponse(BaseModel):
    records: list[WireRecord]
    next_cursor: int
    has_more: bool
    server_seq: int
