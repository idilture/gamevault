-- GameVault kurulumu buradan başlar.
-- Şemayı silip baştan oluşturur, bu yüzden içindeki tüm veri gider.

DROP SCHEMA IF EXISTS gamevault CASCADE;
CREATE SCHEMA gamevault;
COMMENT ON SCHEMA gamevault IS 'GameVault: Steam benzeri oyun mağazasının veri katmanı';

-- btree_gist, exclusion constraint içinde "product_id WITH =" yazabilmek için lazım.
-- İndirimlerin ve oyun oturumlarının çakışmasını bununla engelliyoruz.
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;

SET search_path = gamevault, public;

-- İş kurallarındaki sayıları koda gömmek yerine bu tabloda tutuyoruz.
-- Örneğin iade süresi değişirse sadece buradaki satırı güncellemek yeterli.
CREATE TABLE settings (
    key   text    PRIMARY KEY,
    value numeric NOT NULL
);
COMMENT ON TABLE settings IS 'İş kuralı sabitleri';

INSERT INTO settings (key, value) VALUES
    ('platform_cut_pct',        30),
    ('refund_max_days',         14),
    ('refund_max_playtime_min', 120),
    ('market_min_price',        0.03),
    ('topup_max',               1000);

-- Ayarı okur. Anahtar yanlış yazılırsa sessizce NULL dönmek yerine hata verir.
CREATE FUNCTION setting(p_key text) RETURNS numeric
LANGUAGE plpgsql STABLE AS $$
DECLARE v numeric;
BEGIN
    SELECT value INTO v FROM gamevault.settings WHERE key = p_key;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'unknown setting %', p_key;
    END IF;
    RETURN v;
END $$;

-- Bir para hareketine ait tüm wallet_tx satırları aynı transfer_id'yi alır.
CREATE SEQUENCE transfer_seq;
