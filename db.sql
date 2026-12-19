CREATE TABLE IF NOT EXISTS channels (
    channel_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    handle text NOT NULL UNIQUE,
    email text NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS videos (
    video_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title text NOT NULL,
    description text,
    duration_sec INT CHECK (duration_sec > 0),
    slug text NOT NULL UNIQUE CHECK (length(slug) BETWEEN 1 AND 50),
    created_at timestamptz NOT NULL DEFAULT NOW(),
    channel_id INT NOT NULL REFERENCES channels(channel_id) ON DELETE CASCADE
);

-- DROP TABLE IF EXISTS comments;
CREATE TABLE IF NOT EXISTS comments (
    comment_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    body text NOT NULL CHECK (length(body) BETWEEN 1 AND 500),
    video_id INT NOT NULL REFERENCES videos(video_id) ON DELETE CASCADE,
    channel_id INT REFERENCES channels(channel_id) ON DELETE SET NULL,
    reply_to INT REFERENCES comments(comment_id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT NOW(),
    UNIQUE (video_id, channel_id, created_at)
);
