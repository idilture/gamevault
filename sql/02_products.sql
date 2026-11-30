-- Ürünler.
-- EER karşılıkları: PRODUCT -> {GAME, DLC, BUNDLE}, EXTENDS, INCLUDES,
-- DEVELOPS, TAG/TAGGED, DISCOUNT ve oyunların platform listesi
SET search_path = gamevault;

-- Üst sınıf. Her ürünün tipi product_type sütununda yazıyor.
-- search_doc mağaza araması için otomatik üretilen bir sütun, başlıktan hesaplanıyor.
-- UNIQUE (product_id, product_type) tek başına anlamsız görünüyor ama
-- alt sınıf tabloları bu ikiliye FK veriyor, disjoint kuralı buradan geliyor.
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
COMMENT ON COLUMN product.base_price IS 'Güncel fiyat. Eski siparişler order_line.unit_price kullanır';

-- Product -> {Game, DLC, Bundle} disjoint ve total.
-- Disjoint: her alt tabloda product_type sabit bir değere kilitli ve
-- (product_id, product_type) ile product'a bağlı. Yani tipi 'game' olan
-- bir ürün dlc tablosuna hiç giremez.
-- Total: her ürünün bir alt tabloda karşılığı olmalı. Bunu tabloyla
-- söyleyemiyoruz, trigger dosyasında commit anında kontrol edeceğiz.
CREATE TABLE game (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'game' CHECK (product_type = 'game'),
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

-- base_game_id NOT NULL: her DLC bir oyuna bağlı olmak zorunda (EXTENDS).
CREATE TABLE dlc (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'dlc' CHECK (product_type = 'dlc'),
    base_game_id bigint NOT NULL REFERENCES game,
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

-- Paketin fiyatı saklanmıyor, içindeki ürünlerden view ile hesaplanıyor.
CREATE TABLE bundle (
    product_id   bigint PRIMARY KEY,
    product_type text   NOT NULL DEFAULT 'bundle' CHECK (product_type = 'bundle'),
    FOREIGN KEY (product_id, product_type) REFERENCES product (product_id, product_type) ON DELETE CASCADE
);

-- Paketin içindekiler (INCLUDES, M:N).
-- item_type sadece game veya dlc olabildiği için paketin içine paket konamıyor.
-- "Paket en az 2 ürün içerir" kuralı trigger dosyasında.
CREATE TABLE bundle_item (
    bundle_id  bigint NOT NULL REFERENCES bundle ON DELETE CASCADE,
    product_id bigint NOT NULL,
    item_type  text   NOT NULL CHECK (item_type IN ('game','dlc')),
    PRIMARY KEY (bundle_id, product_id),
    FOREIGN KEY (product_id, item_type) REFERENCES product (product_id, product_type)
);

-- Platformlar çok değerli bir nitelik, o yüzden ayrı tabloda (1NF).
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

-- Etiketler sadece oyunlara veriliyor, FK de bu yüzden game'e gidiyor.
CREATE TABLE tagged (
    product_id bigint NOT NULL REFERENCES game ON DELETE CASCADE,
    tag_id     bigint NOT NULL REFERENCES tag,
    PRIMARY KEY (product_id, tag_id)
);

-- Aynı ürüne aynı anda iki indirim olamaz.
-- Exclusion constraint şunu diyor: product_id aynıysa (=) zaman aralıkları
-- kesişemez (&&). Normal UNIQUE bunu yapamıyor çünkü aralıkların
-- eşit değil, örtüşmemesi gerekiyor.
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
