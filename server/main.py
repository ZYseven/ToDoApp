"""Single-user encrypted journal. Device names map to SHA-256 token hashes."""
import base64
import hashlib
import hmac
import json
import os
import secrets
import sqlite3
from contextlib import closing
from fastapi import Depends, FastAPI, Header, HTTPException, Query
from pydantic import BaseModel, Field

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
devices = json.loads(os.environ["DEVICES"])
path = os.getenv("DB", "/data/journal.sqlite")


def connect():
    db = sqlite3.connect(path, timeout=10)
    db.row_factory = sqlite3.Row
    return db


with closing(connect()) as db, db:
    db.executescript("""
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS keys(id INTEGER PRIMARY KEY,salt TEXT,kcv TEXT);
    CREATE TABLE IF NOT EXISTS head(seq INTEGER PRIMARY KEY AUTOINCREMENT,
        id TEXT UNIQUE,box TEXT,device TEXT);
    """)
    db.execute("INSERT OR IGNORE INTO keys VALUES(1,?,NULL)",
               (base64.b64encode(secrets.token_bytes(16)).decode(),))


def auth(authorization: str = Header("")):
    if authorization.startswith("Bearer "):
        digest = hashlib.sha256(authorization[7:].encode()).hexdigest()
        for name, expected in devices.items():
            if hmac.compare_digest(digest, expected):
                return name
    raise HTTPException(401)


@app.get("/health")
def health():
    return {"service": "astra", "version": 1}


@app.get("/v1/key")
def key(device=Depends(auth)):
    with closing(connect()) as db:
        return dict(db.execute("SELECT salt,kcv FROM keys").fetchone(), device=device)


class Proof(BaseModel):
    kcv: str = Field(pattern=r"^[A-Za-z0-9+/]{22}==$")


@app.post("/v1/key")
def enroll(body: Proof, device=Depends(auth)):
    with closing(connect()) as db, db:
        db.execute("UPDATE keys SET kcv=? WHERE kcv IS NULL", (body.kcv,))
        if db.execute("SELECT kcv FROM keys").fetchone()[0] != body.kcv:
            raise HTTPException(409)
    return {"ok": True}


@app.get("/v1/sync/pull")
def pull(after_seq: int = Query(ge=0), device=Depends(auth)):
    with closing(connect()) as db:
        rows = db.execute("SELECT * FROM head WHERE seq>? ORDER BY seq LIMIT 200",
                          (after_seq,))
        return {"records": [dict(r) for r in rows]}


class Record(BaseModel):
    id: str = Field(pattern=r"^[a-f0-9-]{36}$")
    base: int = Field(ge=0)
    box: str = Field(min_length=40, max_length=262144, pattern=r"^[a-zA-Z0-9+/]+=*$")


class Batch(Proof):
    records: list[Record] = Field(max_length=100)


@app.post("/v1/sync/push")
def push(batch: Batch, device=Depends(auth)):
    accepted, conflicts = {}, []
    with closing(connect()) as db, db:
        db.execute("BEGIN IMMEDIATE")
        if db.execute("SELECT kcv FROM keys").fetchone()[0] != batch.kcv:
            raise HTTPException(409)
        for item in batch.records:
            row = db.execute("SELECT seq FROM head WHERE id=?", (item.id,)).fetchone()
            if (row[0] if row else 0) != item.base:
                conflicts.append(item.id)
                continue
            cursor = db.execute("INSERT OR REPLACE INTO head(id,box,device) VALUES(?,?,?)",
                                (item.id, item.box, device))
            accepted[item.id] = cursor.lastrowid
    return {"accepted": accepted, "conflicts": conflicts}

