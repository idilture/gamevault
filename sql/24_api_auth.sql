SET search_path = gamevault;

CREATE FUNCTION hash_password(p_password text) RETURNS text
LANGUAGE plpgsql VOLATILE AS $$
BEGIN
    IF p_password IS NULL OR length(p_password) < 6 THEN
        RAISE EXCEPTION 'password must be at least 6 characters' USING ERRCODE = 'GV019';
    END IF;
    RETURN public.crypt(p_password, public.gen_salt('bf'));
END $$;

CREATE FUNCTION password_ok(p_hash text, p_password text) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT p_hash IS NOT NULL AND p_password IS NOT NULL AND public.crypt(p_password, p_hash) = p_hash
$$;

CREATE FUNCTION sign_up(p_username text, p_email text, p_birth_date date, p_country char(2), p_password text)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_hash text := hash_password(p_password); v_id bigint;
BEGIN
    v_id := register_user(p_username, p_email, p_birth_date, p_country);
    UPDATE app_user SET password_hash = v_hash WHERE user_id = v_id;
    RETURN v_id;
END $$;

CREATE FUNCTION login_user(p_username text, p_password text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE u record;
BEGIN
    SELECT user_id, status, password_hash INTO u FROM app_user WHERE lower(username) = lower(p_username);
    IF NOT FOUND OR NOT password_ok(u.password_hash, p_password) THEN
        RAISE EXCEPTION 'wrong username or password' USING ERRCODE = 'GV022';
    END IF;
    IF u.status = 'banned' THEN
        RAISE EXCEPTION 'user % is banned', p_username USING ERRCODE = 'GV001';
    END IF;
    RETURN u.user_id;
END $$;

CREATE FUNCTION login_admin(p_email text, p_password text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE a record;
BEGIN
    SELECT admin_id, password_hash INTO a FROM admin WHERE lower(email) = lower(p_email);
    IF NOT FOUND OR NOT password_ok(a.password_hash, p_password) THEN
        RAISE EXCEPTION 'wrong email or password' USING ERRCODE = 'GV022';
    END IF;
    RETURN a.admin_id;
END $$;

CREATE FUNCTION login_publisher(p_name text, p_password text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE p record;
BEGIN
    SELECT pub.company_id, pub.password_hash INTO p
      FROM publisher pub JOIN company c USING (company_id)
     WHERE lower(c.name) = lower(p_name);
    IF NOT FOUND OR NOT password_ok(p.password_hash, p_password) THEN
        RAISE EXCEPTION 'wrong publisher name or password' USING ERRCODE = 'GV022';
    END IF;
    RETURN p.company_id;
END $$;

CREATE FUNCTION change_password(p_user_id bigint, p_old text, p_new text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    IF NOT password_ok((SELECT password_hash FROM app_user WHERE user_id = p_user_id), p_old) THEN
        RAISE EXCEPTION 'wrong password' USING ERRCODE = 'GV022';
    END IF;
    UPDATE app_user SET password_hash = hash_password(p_new) WHERE user_id = p_user_id;
END $$;
