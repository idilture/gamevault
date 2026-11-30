-- Oyun içi veriler: oturum, inceleme, başarım, eşya ve pazar ilanı.
SET search_path = gamevault;

-- Oyun oturumu zayıf varlık, sahibi lisans.
-- ended_at boşsa oturum hâlâ açık.
-- Aynı lisansın iki oturumu zamanda çakışamaz (exclusion constraint),
-- açık oturum da en fazla bir tane olabilir (partial unique index).
CREATE TABLE play_session (
    license_id bigint      NOT NULL REFERENCES license,
    started_at timestamptz NOT NULL,
    ended_at   timestamptz,
    PRIMARY KEY (license_id, started_at),
    CHECK (ended_at > started_at),
    CONSTRAINT ex_session_no_overlap
        EXCLUDE USING gist (license_id WITH =, tstzrange(started_at, ended_at) WITH &&)
);
CREATE UNIQUE INDEX ux_session_one_open ON play_session (license_id) WHERE ended_at IS NULL;

-- İnceleme lisansa bağlı, yani oyunu almayan inceleme yazamaz.
-- license_id UNIQUE: bir lisansa bir inceleme.
-- playtime_min yazıldığı andaki oynama süresi, trigger dolduruyor.
CREATE TABLE review (
    review_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    license_id   bigint      NOT NULL UNIQUE REFERENCES license,
    recommended  boolean     NOT NULL,
    body         text,
    playtime_min int         NOT NULL DEFAULT 0 CHECK (playtime_min >= 0),
    written_at   timestamptz NOT NULL DEFAULT now()
);

-- Başarım zayıf varlık, sahibi oyun. Her oyunun başarımları 1, 2, 3 diye numaralanıyor.
CREATE TABLE achievement (
    product_id bigint   NOT NULL REFERENCES game ON DELETE CASCADE,
    ach_no     smallint NOT NULL CHECK (ach_no > 0),
    name       text     NOT NULL,
    PRIMARY KEY (product_id, ach_no)
);

-- Hangi lisans hangi başarımı açtı (M:N).
CREATE TABLE unlock (
    license_id  bigint      NOT NULL REFERENCES license,
    product_id  bigint      NOT NULL,
    ach_no      smallint    NOT NULL,
    unlocked_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (license_id, product_id, ach_no),
    FOREIGN KEY (product_id, ach_no) REFERENCES achievement
);

-- Eşya tanımı (örneğin "Altın Kılıç") zayıf varlık, sahibi oyun.
-- marketable false ise pazarda satılamaz.
CREATE TABLE item_def (
    product_id bigint   NOT NULL REFERENCES game ON DELETE CASCADE,
    def_no     smallint NOT NULL CHECK (def_no > 0),
    name       text     NOT NULL,
    rarity     text     NOT NULL DEFAULT 'common' CHECK (rarity IN ('common','uncommon','rare','legendary')),
    marketable boolean  NOT NULL DEFAULT true,
    PRIMARY KEY (product_id, def_no)
);

-- Bir kullanıcının elindeki somut eşya. tradable_after'dan önce satılamaz.
CREATE TABLE item (
    item_id        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id       bigint      NOT NULL REFERENCES app_user,
    product_id     bigint      NOT NULL,
    def_no         smallint    NOT NULL,
    tradable_after timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (product_id, def_no) REFERENCES item_def
);

-- Pazar ilanı. Projenin eşzamanlılık testlerinin merkezi bu tablo.
-- Satıldıysa buyer_id ve sold_at dolu olmak zorunda, satılmadıysa ikisi de boş.
-- Kimse kendi ilanını alamaz.
-- "Bir eşyanın tek aktif ilanı olur" kuralı index dosyasında.
CREATE TABLE listing (
    listing_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_id    bigint        NOT NULL REFERENCES item,
    seller_id  bigint        NOT NULL REFERENCES app_user,
    buyer_id   bigint        REFERENCES app_user,
    ask_price  numeric(12,2) NOT NULL CHECK (ask_price > 0),
    listed_at  timestamptz   NOT NULL DEFAULT now(),
    status     text          NOT NULL DEFAULT 'active' CHECK (status IN ('active','sold','cancelled')),
    sold_at    timestamptz,
    CONSTRAINT ck_listing_sold_fields CHECK ((status = 'sold') = (buyer_id IS NOT NULL AND sold_at IS NOT NULL)),
    CONSTRAINT ck_listing_not_self    CHECK (buyer_id <> seller_id)
);

-- EER'de yok, sadece test için. T2'de 50 kişi aynı ilanı almaya çalışırken
-- her denemenin sonucu buraya yazılıyor, sonra kaç tanesi başardı diye sayıyoruz.
CREATE TABLE market_attempt (
    attempt_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint      NOT NULL,
    buyer_id   bigint      NOT NULL,
    method     text        NOT NULL CHECK (method IN ('lock','ssi')),
    result     text        NOT NULL,
    at         timestamptz NOT NULL DEFAULT clock_timestamp()
);
