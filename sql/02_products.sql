SET search_path = gamevault;

CREATE TABLE product (
    product_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title        text          NOT NULL,
    base_price   numeric(10,2) NOT NULL CHECK (base_price >= 0),
    release_date date,
    age_rating   smallint      NOT NULL DEFAULT 0 CHECK (age_rating IN (0,3,7,12,16,18)),
    product_type text          NOT NULL CHECK (product_type IN ('game','dlc','bundle')),
    publisher_id bigint        NOT NULL REFERENCES publisher,
    search_doc   tsvector GENERATED ALWAYS AS (to_tsvector('simple', title)) STORED,
    UNIQUE (product_id, product_type)
);

CREATE TABLE game (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'game' CHECK (product_type = 'game'),
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

CREATE TABLE dlc (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'dlc' CHECK (product_type = 'dlc'),
    base_game_id bigint NOT NULL REFERENCES game,
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

CREATE TABLE bundle (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'bundle' CHECK (product_type = 'bundle'),
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

CREATE TABLE bundle_item (
    bundle_id  bigint NOT NULL REFERENCES bundle ON DELETE CASCADE,
    product_id bigint NOT NULL,
    item_type  text   NOT NULL CHECK (item_type IN ('game','dlc')),
    PRIMARY KEY (bundle_id, product_id),
    FOREIGN KEY (product_id, item_type) REFERENCES product (product_id, product_type)
);

CREATE TABLE game_platform (
    product_id bigint NOT NULL REFERENCES game ON DELETE CASCADE,
    platform   text   NOT NULL CHECK (platform IN ('windows','macos','linux')),
    PRIMARY KEY (product_id, platform)
);

CREATE TABLE develops (
    company_id bigint NOT NULL REFERENCES developer,
    product_id bigint NOT NULL REFERENCES product ON DELETE CASCADE,
    PRIMARY KEY (company_id, product_id)
);

CREATE TABLE tag (
    tag_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name   text NOT NULL UNIQUE
);

CREATE TABLE tagged (
    product_id bigint NOT NULL REFERENCES game ON DELETE CASCADE,
    tag_id     bigint NOT NULL REFERENCES tag,
    PRIMARY KEY (product_id, tag_id)
);

CREATE TABLE discount (
    discount_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id  bigint       NOT NULL REFERENCES product ON DELETE CASCADE,
    percent     numeric(5,2) NOT NULL CHECK (percent > 0 AND percent < 100),
    starts_at   timestamptz  NOT NULL,
    ends_at     timestamptz  NOT NULL,
    CHECK (ends_at > starts_at),
    CONSTRAINT ex_discount_no_overlap
        EXCLUDE USING gist (product_id WITH =, tstzrange(starts_at, ends_at) WITH &&)
);
