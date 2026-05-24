-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Long-term memory layer. Turns the stream of screen captures into an
-- evolving, consolidated model of the user and their workflow.
--
--   memory_episodes — time/app-bounded buckets of captures (the "episode
--                     subgraph" / ground truth fed to fact extraction).
--   memories        — consolidated durable facts about the user, deduped via
--                     an ADD/UPDATE/DELETE/NONE pass. `embedding` is a packed
--                     little-endian Float64 blob for similarity search.
--   memory_meta     — small key/value store: the user's hand-written profile
--                     context and the latest generated USER_PROFILE.md.

CREATE TABLE memory_episodes (
    id             TEXT PRIMARY KEY,          -- ULID-ish
    started_at     TEXT NOT NULL,             -- ISO-8601 (UTC)
    ended_at       TEXT NOT NULL,
    app_bundle     TEXT,                       -- dominant app in the window
    text           TEXT NOT NULL,              -- concatenated note titles/excerpts
    capture_count  INTEGER NOT NULL DEFAULT 0,
    processed_at   TEXT                        -- NULL = facts not yet extracted
);

CREATE INDEX idx_episodes_started ON memory_episodes(started_at DESC);
CREATE INDEX idx_episodes_pending ON memory_episodes(processed_at);

CREATE TABLE memories (
    id                 TEXT PRIMARY KEY,
    text               TEXT NOT NULL,          -- the durable fact, contextually rich
    category           TEXT NOT NULL DEFAULT 'misc',
    embedding          BLOB,                   -- packed Float64 vector (nullable)
    created_at         TEXT NOT NULL,
    updated_at         TEXT NOT NULL,
    last_seen_at       TEXT NOT NULL,          -- bumped each time the fact recurs
    hit_count          INTEGER NOT NULL DEFAULT 1,
    source_episode_ids TEXT                    -- comma-joined episode ids
);

CREATE INDEX idx_memories_category ON memories(category);
CREATE INDEX idx_memories_seen ON memories(last_seen_at DESC);

CREATE TABLE memory_meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
