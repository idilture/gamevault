SET search_path = gamevault;

CREATE TABLE app_user (
    user_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username   text        NOT NULL CHECK (length(username) BETWEEN 3 AND 32),
    email      text        NOT NULL CHECK (email LIKE '%_@_%'),
    birth_date date        NOT NULL CHECK (birth_date > DATE '1900-01-01'),
    country    char(2),
    joined_at  timestamptz NOT NULL DEFAULT now(),
    status     text        NOT NULL DEFAULT 'active' CHECK (status IN ('active','banned'))
);
CREATE UNIQUE INDEX ux_app_user_username ON app_user (lower(username));
CREATE UNIQUE INDEX ux_app_user_email    ON app_user (lower(email));

CREATE TABLE admin (
    admin_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        text     NOT NULL,
    email       text     UNIQUE,
    admin_level smallint NOT NULL DEFAULT 1 CHECK (admin_level BETWEEN 1 AND 3)
);

CREATE TABLE company (
    company_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       text NOT NULL UNIQUE,
    country    char(2)
);

CREATE TABLE developer (
    company_id  bigint PRIMARY KEY REFERENCES company ON DELETE CASCADE,
    studio_size int    NOT NULL CHECK (studio_size > 0)
);

CREATE TABLE publisher (
    company_id     bigint       PRIMARY KEY REFERENCES company ON DELETE CASCADE,
    market_fee_pct numeric(5,2) NOT NULL DEFAULT 10 CHECK (market_fee_pct BETWEEN 0 AND 30)
);

CREATE TABLE friend_of (
    user_id   bigint      NOT NULL REFERENCES app_user,
    friend_id bigint      NOT NULL REFERENCES app_user,
    status    text        NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','accepted','blocked')),
    since     timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, friend_id),
    CHECK (user_id <> friend_id)
);
CREATE UNIQUE INDEX ux_friend_pair ON friend_of (least(user_id, friend_id), greatest(user_id, friend_id));
