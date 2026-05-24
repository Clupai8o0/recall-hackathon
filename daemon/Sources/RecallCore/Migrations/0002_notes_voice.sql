-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Phase 3 voice-note columns. ALTER TABLE is safe here because SQLite
-- allows adding nullable columns without rebuilding the table.
ALTER TABLE notes ADD COLUMN whisper_model TEXT;
ALTER TABLE notes ADD COLUMN transcript_status TEXT;
