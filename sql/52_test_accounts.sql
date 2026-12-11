SET search_path = gamevault;

DO $$
DECLARE v_publisher bigint; v_admin bigint;
BEGIN
    PERFORM sign_up('test', 'test@mail.com', DATE '2000-01-01', 'TR', 'testtest');

    v_publisher := create_company('test', 'TR', false, NULL, true);
    UPDATE publisher SET password_hash = hash_password('testtest') WHERE company_id = v_publisher;

    v_admin := create_admin('test', 'test@mail.com');
    UPDATE admin SET password_hash = hash_password('testtest') WHERE admin_id = v_admin;
END $$;
