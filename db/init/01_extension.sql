
-- Query statistics
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

-- Geospatial functionality
CREATE EXTENSION IF NOT EXISTS postgis;

-- Fuzzy and similarity-based text search
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Case-insensitive text data type
CREATE EXTENSION IF NOT EXISTS citext;

-- GiST support for equality and range combinations
CREATE EXTENSION IF NOT EXISTS btree_gist;
