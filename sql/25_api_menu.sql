SET search_path = gamevault;

CREATE FUNCTION input_problem(p_field text, p_value text, p_ctx bigint DEFAULT NULL) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v text := btrim(coalesce(p_value, '')); d date; n numeric;
BEGIN
    IF v = '' THEN
        IF p_field IN ('country', 'gift', 'my_item', 'my_order') THEN
            RETURN NULL;
        END IF;
        RETURN 'Bu alan boş bırakılamaz.';
    END IF;

    IF p_field IN ('product', 'my_game', 'pub_product', 'my_order', 'my_item', 'user', 'gift', 'count', 'days', 'line', 'age',
                   'refund', 'publisher', 'listing') THEN
        IF v !~ '^[0-9]{1,9}$' THEN
            RETURN 'Sadece sayı yaz.';
        END IF;
    ELSIF p_field IN ('price', 'amount', 'percent') THEN
        IF v !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$' THEN
            RETURN 'Geçerli bir sayı yaz (ör. 49.90).';
        END IF;
        n := v::numeric;
    END IF;

    CASE p_field
    WHEN 'username' THEN
        IF length(v) NOT BETWEEN 3 AND 32 THEN
            RETURN 'Kullanıcı adı 3 ile 32 karakter arasında olmalı.';
        ELSIF EXISTS (SELECT 1 FROM app_user WHERE lower(username) = lower(v)) THEN
            RETURN 'Bu kullanıcı adı alınmış, başka bir tane dene.';
        END IF;
    WHEN 'email' THEN
        IF v !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
            RETURN 'Geçerli bir e-posta yaz (ör. ad@mail.com).';
        ELSIF EXISTS (SELECT 1 FROM app_user WHERE lower(email) = lower(v)) THEN
            RETURN 'Bu e-posta ile açılmış bir hesap zaten var.';
        END IF;
    WHEN 'birth_date' THEN
        IF v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RETURN 'Tarihi YYYY-AA-GG biçiminde yaz (ör. 2005-08-30).';
        END IF;
        BEGIN
            d := v::date;
        EXCEPTION WHEN others THEN
            RETURN 'Böyle bir tarih yok.';
        END;
        IF d > current_date THEN
            RETURN 'Doğum tarihi gelecekte olamaz.';
        ELSIF d <= DATE '1900-01-01' THEN
            RETURN 'Doğum tarihi 1900''den sonra olmalı.';
        END IF;
    WHEN 'country' THEN
        IF v !~ '^[A-Za-z]{2}$' THEN
            RETURN 'İki harfli ülke kodu yaz (TR, US...) ya da boş bırak.';
        END IF;
    WHEN 'password' THEN
        IF length(v) < 6 THEN
            RETURN 'Şifre en az 6 karakter olmalı.';
        END IF;
    WHEN 'old_password' THEN
        IF NOT password_ok((SELECT password_hash FROM app_user WHERE user_id = p_ctx), p_value) THEN
            RETURN 'Şifre yanlış.';
        END IF;
    WHEN 'product' THEN
        IF NOT EXISTS (SELECT 1 FROM product WHERE product_id = v::bigint) THEN
            RETURN 'Böyle bir ürün yok.';
        END IF;
    WHEN 'my_game' THEN
        IF NOT EXISTS (SELECT 1 FROM product WHERE product_id = v::bigint) THEN
            RETURN 'Böyle bir ürün yok.';
        ELSIF NOT owns_product(p_ctx, v::bigint) THEN
            RETURN 'Bu ürün kütüphanende yok.';
        END IF;
    WHEN 'pub_product' THEN
        IF NOT EXISTS (SELECT 1 FROM product WHERE product_id = v::bigint AND publisher_id = p_ctx) THEN
            RETURN 'Bu ürün senin kataloğunda yok.';
        END IF;
    WHEN 'my_order' THEN
        IF NOT EXISTS (SELECT 1 FROM orders WHERE order_id = v::bigint AND user_id = p_ctx) THEN
            RETURN 'Böyle bir siparişin yok.';
        END IF;
    WHEN 'my_item' THEN
        IF NOT EXISTS (SELECT 1 FROM item WHERE item_id = v::bigint AND owner_id = p_ctx) THEN
            RETURN 'Bu eşya envanterinde yok.';
        END IF;
    WHEN 'user', 'gift' THEN
        IF NOT EXISTS (SELECT 1 FROM app_user WHERE user_id = v::bigint) THEN
            RETURN 'Böyle bir kullanıcı yok.';
        ELSIF v::bigint = p_ctx THEN
            RETURN 'Kendini seçemezsin.';
        END IF;
    WHEN 'refund' THEN
        IF NOT EXISTS (SELECT 1 FROM refund_req WHERE refund_id = v::bigint) THEN
            RETURN 'Böyle bir iade talebi yok.';
        ELSIF NOT EXISTS (SELECT 1 FROM refund_req WHERE refund_id = v::bigint AND status = 'pending') THEN
            RETURN 'Bu talep zaten sonuçlanmış.';
        END IF;
    WHEN 'publisher' THEN
        IF NOT EXISTS (SELECT 1 FROM publisher WHERE company_id = v::bigint) THEN
            RETURN 'Böyle bir yayıncı yok.';
        END IF;
    WHEN 'listing' THEN
        IF NOT EXISTS (SELECT 1 FROM listing WHERE listing_id = v::bigint) THEN
            RETURN 'Böyle bir ilan yok.';
        ELSIF NOT EXISTS (SELECT 1 FROM listing WHERE listing_id = v::bigint AND status = 'active') THEN
            RETURN 'Bu ilan artık satışta değil.';
        ELSIF EXISTS (SELECT 1 FROM listing WHERE listing_id = v::bigint AND seller_id = p_ctx) THEN
            RETURN 'Kendi ilanını satın alamazsın.';
        END IF;
    WHEN 'count', 'days', 'line' THEN
        IF v::int < 1 THEN
            RETURN 'En az 1 olmalı.';
        END IF;
    WHEN 'age' THEN
        IF v::int NOT IN (0, 3, 7, 12, 16, 18) THEN
            RETURN 'Yaş sınırı 0, 3, 7, 12, 16 ya da 18 olmalı.';
        END IF;
    WHEN 'percent' THEN
        IF n <= 0 OR n >= 100 THEN
            RETURN 'İndirim 0 ile 100 arasında olmalı.';
        END IF;
    WHEN 'amount' THEN
        IF n <= 0 OR n > setting('topup_max') THEN
            RETURN format('Tutar 0 ile %s TL arasında olmalı.', setting('topup_max')::int);
        END IF;
    WHEN 'yes_no' THEN
        IF lower(v) NOT IN ('e', 'h') THEN
            RETURN 'e ya da h yaz.';
        END IF;
    WHEN 'open_close' THEN
        IF lower(v) NOT IN ('a', 'k') THEN
            RETURN 'a ya da k yaz.';
        END IF;
    ELSE
        NULL;
    END CASE;
    RETURN NULL;
END $$;

CREATE FUNCTION error_text(p_code text, p_message text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE
        WHEN p_code = 'GV001' AND p_message LIKE '%banned%' THEN 'Bu hesap banlı.'
        WHEN p_code = 'GV001' THEN 'Kullanıcı bulunamadı ya da hesap aktif değil.'
        WHEN p_code = 'GV002' THEN 'Bakiye yetersiz.'
        WHEN p_code = 'GV003' THEN 'Sepetin boş.'
        WHEN p_code = 'GV004' THEN 'Bu ürüne zaten sahipsin.'
        WHEN p_code = 'GV005' THEN 'Yaş sınırı bu ürüne izin vermiyor.'
        WHEN p_code = 'GV006' THEN 'Hediye sadece arkadaşlara gönderilebilir.'
        WHEN p_code = 'GV007' THEN 'Anahtar geçersiz ya da daha önce kullanılmış.'
        WHEN p_code = 'GV008' AND p_message LIKE '%older than%' THEN 'İade yapılamaz: sipariş 14 günden eski.'
        WHEN p_code = 'GV008' AND p_message LIKE '%played%' THEN 'İade yapılamaz: oyun 120 dakikadan fazla oynanmış.'
        WHEN p_code = 'GV008' AND p_message LIKE '%gift%' THEN 'Hediyeler iade edilemez.'
        WHEN p_code = 'GV008' AND p_message LIKE '%already exists%' THEN 'Bu ürün için zaten bir iade talebi var.'
        WHEN p_code = 'GV008' AND p_message LIKE '%not pending%' THEN 'Bu talep artık beklemede değil.'
        WHEN p_code = 'GV008' THEN 'Bu sipariş iade kurallarına uymuyor.'
        WHEN p_code = 'GV009' THEN 'Bu yayıncıya ödenecek tutar yok.'
        WHEN p_code = 'GV010' THEN 'Bu ilan artık satışta değil.'
        WHEN p_code = 'GV011' AND p_message LIKE '%not marketable%' THEN 'Bu eşya pazarda satılamaz.'
        WHEN p_code = 'GV011' AND p_message LIKE '%not owned%' THEN 'Bu eşya senin değil.'
        WHEN p_code = 'GV011' AND p_message LIKE '%at least%' THEN 'Fiyat en az ' || setting('market_min_price')::text || ' TL olmalı.'
        WHEN p_code = 'GV011' AND p_message LIKE '%active listing%' THEN 'Bu eşya zaten ilanda.'
        WHEN p_code = 'GV011' AND p_message LIKE '%own listing%' THEN 'Kendi ilanını satın alamazsın.'
        WHEN p_code = 'GV011' THEN 'Bu işlem pazar kurallarına uymuyor.'
        WHEN p_code = 'GV012' THEN 'Bunun için oyunun aktif lisansı gerekiyor.'
        WHEN p_code = 'GV013' THEN 'Önce ana oyunu satın almalısın.'
        WHEN p_code = 'GV014' THEN 'Bu işlem için yetkin yok.'
        WHEN p_code = 'GV015' THEN 'Cüzdan kuralı ihlal edildi.'
        WHEN p_code = 'GV016' THEN 'Ürün kurallara uymuyor.'
        WHEN p_code = 'GV017' AND p_message LIKE '%already open%' THEN 'Bu oyunda zaten açık bir oturum var.'
        WHEN p_code = 'GV017' THEN 'Açık bir oturum yok.'
        WHEN p_code = 'GV018' AND p_message LIKE '%no pending%' THEN 'Bekleyen bir arkadaşlık isteği yok.'
        WHEN p_code = 'GV018' AND p_message LIKE '%already exists%' THEN 'Bu kişiyle zaten bir arkadaşlık kaydı var.'
        WHEN p_code = 'GV018' THEN 'Kendine arkadaşlık isteği gönderemezsin.'
        WHEN p_code = 'GV019' AND p_message LIKE '%password%' THEN 'Şifre en az 6 karakter olmalı.'
        WHEN p_code = 'GV019' AND p_message LIKE '%top-up%' THEN 'Yükleme tutarı kurala uymuyor.'
        WHEN p_code = 'GV019' AND p_message LIKE '%keys%' THEN 'Anahtar sadece oyun ve DLC için üretilebilir.'
        WHEN p_code = 'GV019' THEN 'Geçersiz değer.'
        WHEN p_code = 'GV020' THEN 'Bu satın alma yöntemi SERIALIZABLE transaction ister.'
        WHEN p_code = 'GV021' THEN 'Bu oyuna zaten inceleme yazdın.'
        WHEN p_code = 'GV022' AND p_message = 'wrong password' THEN 'Şifre yanlış.'
        WHEN p_code = 'GV022' THEN 'Giriş bilgileri yanlış.'
        WHEN p_code = '23505' THEN 'Bu kayıt zaten var.'
        WHEN p_code = '23514' THEN 'Girilen değer kurala uymuyor.'
        WHEN p_code = '23P01' THEN 'Aynı tarihlerde çakışan bir kayıt var.'
        WHEN p_code = '23502' THEN 'Zorunlu bir alan boş bırakıldı.'
        WHEN p_code = '23503' THEN 'İlgili kayıt bulunamadı.'
        WHEN p_code IN ('22P02', '22007', '22008', '22003') THEN 'Girilen değerin biçimi yanlış.'
        ELSE p_message
    END
$$;
