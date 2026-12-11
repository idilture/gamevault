SET search_path = gamevault;

CREATE FUNCTION trg_wallet_tx_append_only() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'wallet_tx is append-only (% not allowed)', TG_OP USING ERRCODE = 'GV015';
END $$;

-- Trigger 1: ledger rows can never be updated or deleted
CREATE TRIGGER wallet_tx_no_update_delete
    BEFORE UPDATE OR DELETE ON wallet_tx
    FOR EACH ROW EXECUTE FUNCTION trg_wallet_tx_append_only();
-- Trigger 2: the ledger table can never be truncated
CREATE TRIGGER wallet_tx_no_truncate
    BEFORE TRUNCATE ON wallet_tx
    FOR EACH STATEMENT EXECUTE FUNCTION trg_wallet_tx_append_only();

CREATE FUNCTION trg_wallet_tx_apply() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('gamevault.ledger', 'on', true);
    UPDATE gamevault.wallet SET balance = balance + NEW.amount WHERE wallet_id = NEW.wallet_id;
    PERFORM set_config('gamevault.ledger', 'off', true);
    RETURN NULL;
END $$;

-- Trigger 3: each new ledger row is added to its wallet balance
CREATE TRIGGER wallet_tx_apply
    AFTER INSERT ON wallet_tx
    FOR EACH ROW EXECUTE FUNCTION trg_wallet_tx_apply();

CREATE FUNCTION trg_wallet_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.balance <> 0 THEN
            RAISE EXCEPTION 'a new wallet must start with balance 0' USING ERRCODE = 'GV015';
        END IF;
    ELSIF NEW.balance IS DISTINCT FROM OLD.balance
          AND coalesce(current_setting('gamevault.ledger', true), 'off') <> 'on' THEN
        RAISE EXCEPTION 'wallet.balance can only change through wallet_tx' USING ERRCODE = 'GV015';
    ELSIF NEW.owner_kind IS DISTINCT FROM OLD.owner_kind
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.company_id IS DISTINCT FROM OLD.company_id THEN
        RAISE EXCEPTION 'wallet owner cannot change' USING ERRCODE = 'GV015';
    END IF;
    RETURN NEW;
END $$;

-- Trigger 4: a balance cannot be changed directly, only through the ledger
CREATE TRIGGER wallet_guard
    BEFORE INSERT OR UPDATE ON wallet
    FOR EACH ROW EXECUTE FUNCTION trg_wallet_guard();

CREATE FUNCTION trg_wallet_tx_zero_sum() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_sum numeric; v_non_topup boolean;
BEGIN
    SELECT sum(amount), bool_or(tx_type <> 'topup') INTO v_sum, v_non_topup
      FROM gamevault.wallet_tx WHERE transfer_id = NEW.transfer_id;
    IF v_non_topup AND v_sum <> 0 THEN
        RAISE EXCEPTION 'transfer % does not sum to zero (sum = %)', NEW.transfer_id, v_sum
            USING ERRCODE = 'GV015';
    END IF;
    RETURN NULL;
END $$;

-- Trigger 5: at commit, the rows of each transfer must sum to zero (top-ups excepted)
CREATE CONSTRAINT TRIGGER wallet_tx_zero_sum
    AFTER INSERT ON wallet_tx
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_wallet_tx_zero_sum();

CREATE FUNCTION trg_open_user_wallet() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO gamevault.wallet (owner_kind, user_id) VALUES ('user', NEW.user_id);
    RETURN NULL;
END $$;
-- Trigger 6: a new user gets a wallet automatically
CREATE TRIGGER app_user_open_wallet
    AFTER INSERT ON app_user
    FOR EACH ROW EXECUTE FUNCTION trg_open_user_wallet();

CREATE FUNCTION trg_open_publisher_wallet() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO gamevault.wallet (owner_kind, company_id) VALUES ('publisher', NEW.company_id);
    RETURN NULL;
END $$;
-- Trigger 7: a new publisher gets a wallet automatically
CREATE TRIGGER publisher_open_wallet
    AFTER INSERT ON publisher
    FOR EACH ROW EXECUTE FUNCTION trg_open_publisher_wallet();

CREATE FUNCTION trg_product_total() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_id bigint; v_type text;
BEGIN
    IF TG_TABLE_NAME = 'product' THEN
        v_id := NEW.product_id; v_type := NEW.product_type;
    ELSE
        v_id := OLD.product_id; v_type := OLD.product_type;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM gamevault.product WHERE product_id = v_id) THEN
        RETURN NULL;
    END IF;
    IF NOT ((v_type = 'game' AND EXISTS (SELECT 1 FROM gamevault.game WHERE product_id = v_id)) OR
            (v_type = 'dlc' AND EXISTS (SELECT 1 FROM gamevault.dlc WHERE product_id = v_id)) OR
            (v_type = 'bundle' AND EXISTS (SELECT 1 FROM gamevault.bundle WHERE product_id = v_id))) THEN
        RAISE EXCEPTION 'product % (%) has no row in its subclass table (total specialization)', v_id, v_type
            USING ERRCODE = 'GV016';
    END IF;
    RETURN NULL;
END $$;

-- Trigger 8: at commit, every product must have a game, dlc or bundle row
CREATE CONSTRAINT TRIGGER product_total_spec
    AFTER INSERT ON product DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_product_total();
-- Trigger 9: same total check when a game row is deleted
CREATE CONSTRAINT TRIGGER game_total_spec
    AFTER DELETE ON game DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_product_total();
-- Trigger 10: same total check when a dlc row is deleted
CREATE CONSTRAINT TRIGGER dlc_total_spec
    AFTER DELETE ON dlc DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_product_total();
-- Trigger 11: same total check when a bundle row is deleted
CREATE CONSTRAINT TRIGGER bundle_total_spec
    AFTER DELETE ON bundle DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_product_total();

CREATE FUNCTION trg_bundle_min_items() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_bundle bigint; v_cnt int;
BEGIN
    IF TG_TABLE_NAME = 'bundle' THEN
        v_bundle := NEW.product_id;
    ELSE
        v_bundle := OLD.bundle_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM gamevault.bundle WHERE product_id = v_bundle) THEN
        RETURN NULL;
    END IF;
    SELECT count(*) INTO v_cnt FROM gamevault.bundle_item WHERE bundle_id = v_bundle;
    IF v_cnt < 2 THEN
        RAISE EXCEPTION 'bundle % must contain at least 2 products (has %)', v_bundle, v_cnt
            USING ERRCODE = 'GV016';
    END IF;
    RETURN NULL;
END $$;

-- Trigger 12: at commit, a bundle must contain at least 2 products
CREATE CONSTRAINT TRIGGER bundle_min_items
    AFTER INSERT ON bundle DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_bundle_min_items();
-- Trigger 13: same check when a product is removed from a bundle
CREATE CONSTRAINT TRIGGER bundle_item_min_items
    AFTER DELETE ON bundle_item DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_bundle_min_items();

CREATE FUNCTION trg_license_dlc_needs_base() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_base bigint;
BEGIN
    IF NEW.status = 'active' THEN
        SELECT base_game_id INTO v_base FROM gamevault.dlc WHERE product_id = NEW.product_id;
        IF FOUND AND NOT gamevault.owns_product(NEW.user_id, v_base) THEN
            RAISE EXCEPTION 'DLC % requires the base game % (user %)', NEW.product_id, v_base, NEW.user_id
                USING ERRCODE = 'GV013';
        END IF;
    END IF;
    RETURN NEW;
END $$;

-- Trigger 14: a DLC can be owned only by a user who owns its base game
CREATE TRIGGER license_dlc_needs_base
    BEFORE INSERT ON license
    FOR EACH ROW EXECUTE FUNCTION trg_license_dlc_needs_base();

CREATE FUNCTION trg_review_rules() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_status text; v_type text;
BEGIN
    SELECT l.status, p.product_type INTO v_status, v_type
      FROM gamevault.license l JOIN gamevault.product p USING (product_id)
     WHERE l.license_id = NEW.license_id;
    IF v_status IS DISTINCT FROM 'active' THEN
        RAISE EXCEPTION 'only the holder of an active license can review' USING ERRCODE = 'GV012';
    END IF;
    IF v_type <> 'game' THEN
        RAISE EXCEPTION 'only games can be reviewed (this is a %)', v_type USING ERRCODE = 'GV012';
    END IF;
    NEW.playtime_min := gamevault.license_playtime_min(NEW.license_id);
    RETURN NEW;
END $$;

-- Trigger 15: only a game with an active license can be reviewed; the playtime is copied into the review
CREATE TRIGGER review_rules
    BEFORE INSERT ON review
    FOR EACH ROW EXECUTE FUNCTION trg_review_rules();

CREATE FUNCTION trg_unlock_rules() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM gamevault.license
     WHERE license_id = NEW.license_id AND product_id = NEW.product_id AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'achievement %/% needs an active license of that game', NEW.product_id, NEW.ach_no
            USING ERRCODE = 'GV012';
    END IF;
    RETURN NEW;
END $$;

-- Trigger 16: an achievement can be unlocked only with an active license of its game
CREATE TRIGGER unlock_rules
    BEFORE INSERT ON unlock
    FOR EACH ROW EXECUTE FUNCTION trg_unlock_rules();

CREATE FUNCTION trg_session_rules() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM gamevault.license l JOIN gamevault.product p USING (product_id)
     WHERE l.license_id = NEW.license_id AND l.status = 'active' AND p.product_type = 'game';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'play sessions need an active game license' USING ERRCODE = 'GV012';
    END IF;
    RETURN NEW;
END $$;

-- Trigger 17: a play session needs an active license of a game
CREATE TRIGGER session_rules
    BEFORE INSERT ON play_session
    FOR EACH ROW EXECUTE FUNCTION trg_session_rules();
